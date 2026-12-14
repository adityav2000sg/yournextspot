import Foundation
import MetricKit
import UIKit

/// Crash, hang, slow-launch, disk and CPU reports from MetricKit, sent to Chili's server so we can fix what people hit.
/// MetricKit hands over yesterday's reports (or right away on newer iOS) on a background queue; each one goes up
/// as its own small POST. Nothing here runs at launch beyond adding the subscriber, and nothing waits on the answer.
final class Diagnostics: NSObject, MXMetricManagerSubscriber, @unchecked Sendable {
    static let shared = Diagnostics()

    /// Called once from launch. Cheap: MetricKit only keeps a reference.
    static func start() {
        #if !APPCLIP
        guard !AppConfig.demo else { return }
        MXMetricManager.shared.add(shared)
        #endif
    }

    /// The fields the server wants alongside each report.
    private struct Body: Encodable {
        let kind: String, appVersion: String, build: String, os: String, device: String, signature: String
        let payload: AnyJSON
    }

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        var bodies: [Body] = []
        for p in payloads {
            for d in p.crashDiagnostics ?? [] { bodies.append(body("crash", d, signature: Self.crashSignature(d))) }
            for d in p.hangDiagnostics ?? [] { bodies.append(body("hang", d, signature: "hang " + Self.topFrame(d.callStackTree))) }
            for d in p.appLaunchDiagnostics ?? [] { bodies.append(body("launch", d, signature: "launch " + Self.topFrame(d.callStackTree))) }
            for d in p.diskWriteExceptionDiagnostics ?? [] { bodies.append(body("disk", d, signature: "disk " + Self.topFrame(d.callStackTree))) }
            for d in p.cpuExceptionDiagnostics ?? [] { bodies.append(body("cpu", d, signature: "cpu " + Self.topFrame(d.callStackTree))) }
        }
        // The server keeps 50 a day per person: the first ones are the ones worth having.
        let batch = Array(bodies.prefix(20))
        guard !batch.isEmpty else { return }
        Task.detached(priority: .background) { for b in batch { await Self.send(b) } }
    }

    private func body(_ kind: String, _ d: MXDiagnostic, signature: String) -> Body {
        let meta = d.metaData
        return Body(kind: kind,
                    appVersion: String(Self.version.prefix(20)),
                    build: String(meta.applicationBuildVersion.prefix(20)).nonEmpty ?? Self.build,
                    os: String(meta.osVersion.prefix(40)).nonEmpty ?? "iOS",
                    device: String(meta.deviceType.prefix(40)).nonEmpty ?? "iPhone",
                    signature: String(signature.prefix(300)),
                    payload: AnyJSON(d.jsonRepresentation()))
    }

    private static var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0" }
    private static var build: String { Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "0" }

    /// One line that groups the same crash together: the exception or signal, then our own top frame.
    private static func crashSignature(_ d: MXCrashDiagnostic) -> String {
        var parts: [String] = []
        if let e = d.exceptionReason?.className, !e.isEmpty { parts.append(e) }
        if let t = d.exceptionType { parts.append("exc \(t)") }
        if let s = d.signal { parts.append("sig \(s)") }
        parts.append(topFrame(d.callStackTree))
        return "crash " + parts.joined(separator: " ")
    }

    /// The first frame from our own binary, as "binary +offset", or the very first frame if none is ours.
    static func topFrame(_ tree: MXCallStackTree) -> String {
        guard let root = try? JSONSerialization.jsonObject(with: tree.jsonRepresentation()) as? [String: Any],
              let stacks = root["callStacks"] as? [[String: Any]] else { return "unknown" }
        let ours = Bundle.main.executableURL?.lastPathComponent ?? "YourNextSpot"
        var first: String?
        // The crashed thread's stack (or the first one) holds the frames worth naming.
        let stack = stacks.first { ($0["threadAttributed"] as? Bool) == true } ?? stacks.first
        var frames = (stack?["callStackRootFrames"] as? [[String: Any]]) ?? []
        while let f = frames.first {
            let name = f["binaryName"] as? String ?? "?"
            let line = "\(name) +\(f["offsetIntoBinaryTextSegment"] as? Int ?? 0)"
            if first == nil { first = line }
            if name == ours { return line }
            frames = (f["subFrames"] as? [[String: Any]]) ?? []
        }
        return first ?? "unknown"
    }

    private static func send(_ b: Body) async {
        var req = URLRequest(url: AppConfig.apiBase.appendingPathComponent("api/native/diagnostics"), timeoutInterval: 30)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let t = API.token { req.setValue("Bearer \(t)", forHTTPHeaderField: "Authorization") }
        guard let data = try? JSONEncoder().encode(b) else { return }
        req.httpBody = data
        _ = try? await URLSession.shared.data(for: req)
    }
}

/// MetricKit's JSON passed through as it is, trimmed when it's very large (the server keeps 32 KB of it anyway).
private struct AnyJSON: Encodable {
    let data: Data
    init(_ data: Data) { self.data = data }
    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        if data.count <= 30_000, let obj = try? JSONSerialization.jsonObject(with: data), let any = JSONValue(obj) {
            try c.encode(any)
        } else {
            try c.encode(["truncated": JSONValue.bool(true), "head": .string(String(decoding: data.prefix(30_000), as: UTF8.self))])
        }
    }
}

private enum JSONValue: Encodable {
    case string(String), number(Double), bool(Bool), array([JSONValue]), object([String: JSONValue]), null
    init?(_ v: Any) {
        switch v {
        case let n as NSNumber where CFGetTypeID(n) == CFBooleanGetTypeID(): self = .bool(n.boolValue)
        case let n as NSNumber: self = .number(n.doubleValue)
        case let s as String: self = .string(s)
        case let a as [Any]: self = .array(a.compactMap(JSONValue.init))
        case let o as [String: Any]: self = .object(o.compactMapValues(JSONValue.init))
        case is NSNull: self = .null
        default: return nil
        }
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .string(let s): try c.encode(s)
        case .number(let n): try c.encode(n)
        case .bool(let b): try c.encode(b)
        case .array(let a): try c.encode(a)
        case .object(let o): try c.encode(o)
        case .null: try c.encodeNil()
        }
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}
