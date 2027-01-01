import Combine
import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import Network
import PDFKit
import UIKit
import Vision

// MARK: - A spot's menu, from its own website
//
// Free and on the phone, like the photos (SitePhotos): the site's home page, the pages it calls its menu, and the PDFs or
// pictures those lead to. MenuText turns them into dishes and prices. Nothing goes to our server.
//
// Manners: the same as for photos, with the same fetching. Only the spot's own site and what it links to as its menu, never a
// delivery app or a review site; robots.txt is respected on every host; eight fetches at most. We keep names and prices, never
// the file: a menu we can't read cleanly is opened from the restaurant's own address.

struct PlaceMenu: Codable, Hashable {
    /// `photo` is the person's own photo of the menu.
    enum Form: String, Codable { case page, pdf, picture, photo }
    struct Other: Codable, Hashable { var title: String; var url: URL }
    /// Empty: there is a menu, but it couldn't be read cleanly. Only the original is offered.
    var groups: [MenuGroup]
    /// The currency the menu itself says, as its code.
    var currency: String?
    /// The original, on the restaurant's own address.
    var source: URL?
    var form: Form
    /// When it last changed, if the site or the file says. For your own photo, the day it was taken.
    var changed: Date?
    var checked: Date
    /// There are several and nothing on their site says which is this spot's: yours to say.
    var asks: Bool { groups.isEmpty && title == nil && !others.isEmpty }
    /// Which branch's it is, when the site has several.
    var title: String?
    /// The other branches' menus.
    var others: [Other]
    var readable: Bool { !groups.isEmpty }
    var dishes: [MenuDish] { groups.flatMap(\.dishes) }
}

enum MenuReader {
    static let maxFetches = 8
    /// Off since 30 December 2026: on real sites it showed a bakery's shop, another branch's dishes and a calendar as menus.
    /// Off means the way to their menu and no dishes. Your own photo of a menu still works. Before it goes on again, count what it
    /// gets right on real sites it has never seen.
    static var readsSites: Bool { Switches.siteDishes.isOn }

    /// `unreachable`: the site didn't answer, which says nothing about its menu.
    enum Answer { case menu(PlaceMenu), none, unreachable }
    /// What the spot is called and where, to pick the right branch and the right money.
    struct Spot { var name, area, city, country: String }

    /// One thing fetched: a page, a PDF or a picture, and the menu read out of it, if any.
    private struct Part {
        var text: MenuText?
        var form: PlaceMenu.Form
        var url: URL
        var changed: Date?
        /// The page's own words, to look for more links in.
        var html: String?
        /// Another branch's, or it doesn't say whose: nothing on it is shown or followed.
        var wrong = false
    }

    /// One look at one site: how much of it is left, and what's been asked for already.
    private final class Look {
        let end: Date, local: String
        var fetches = 0
        var asked = Set<String>()
        private var robots: [String: Robots] = [:]
        /// How much may still be loaded in all: opening a spot shouldn't use up somebody's data.
        var left: Int
        /// Menus too big for that, or kept somewhere we don't read: there to open.
        var openOnly = Set<URL>()
        /// Whose site this is, once its front page is in.
        var site: MenuSite?
        /// The person said which branch: that isn't ours to doubt.
        var picked = false
        init(seconds: Double, local: String, bytes: Int) { end = Date().addingTimeInterval(seconds); self.local = local; left = bytes }
        var over: Bool { fetches >= MenuReader.maxFetches || Date() >= end || Task.isCancelled }
        func allows(_ u: URL) async -> Bool {
            let host = u.host()?.lowercased() ?? ""
            if let r = robots[host] { return r.allows(u) }
            let r = await Robots.load(for: u)
            robots[host] = r
            return r.allows(u)
        }
    }

    // MARK: Looking

    /// The menu on a spot's website. `chosen`: the branch somebody picked, read instead of looking.
    static func find(_ start: URL, for spot: Spot, chosen: PlaceMenu.Other? = nil, within seconds: Double = 30, bytes: Int = 16_000_000) async -> Answer {
        let a = await look(start, for: spot, chosen: chosen, within: seconds, bytes: bytes)
        guard !readsSites, case .menu(var m) = a else { return a }
        m.groups = []; m.others = []; m.title = nil; m.currency = nil
        return .menu(m)
    }

    private static func look(_ start: URL, for spot: Spot, chosen: PlaceMenu.Other?, within seconds: Double, bytes: Int) async -> Answer {
        let v = Look(seconds: seconds, local: Currency.code(forCountry: spot.country) ?? "", bytes: bytes)
        if let chosen {
            v.picked = true
            v.site = MenuSite(name: spot.name, area: spot.area, city: spot.city, country: spot.country, home: start, html: "")
            guard let p = await read(chosen.url, v) else {
                // On a shared drive, or somewhere that asks not to be read: theirs to open.
                return v.openOnly.contains(chosen.url) || !SitePhotos.isTheirs(chosen.url) ? .menu(made([], title: chosen.title, others: [], fallback: chosen.url)) : .unreachable
            }
            var parts = [p]
            if p.text == nil { parts += await deeper(p, spot, v).parts }
            return .menu(made(parts, title: chosen.title, others: [], fallback: chosen.url))
        }
        guard SitePhotos.isTheirs(start) else { return .none }
        guard let home = await read(start, v) else { return await v.allows(start) ? .unreachable : .none }
        // The place was given a shop's address: there to open, not to read.
        let own = MenuSite(name: spot.name, area: spot.area, city: spot.city, country: spot.country, home: home.url, html: home.html ?? "")
        v.site = own
        guard let html = home.html else { return .menu(made([home], title: nil, others: [], fallback: home.url)) }

        let links = MenuLinks.find(html, base: home.url).filter { opens($0.url) && !own.isShop($0.url, $0.words) }
        let named = links.contains { $0.score >= 8 }
        var parts: [Part] = [], others: [MenuLink] = [], title: String?, original: URL?
        if named {
            let c = toldApart(MenuLinks.choose(links, name: spot.name, area: spot.area, city: spot.city, country: spot.country))
            others = c.others
            if c.asks { return .menu(made([], title: nil, others: others, fallback: home.url)) }
            if !c.others.isEmpty { title = c.same.first.map(self.title) }
            for l in c.same {
                // Somewhere we don't read (a shared drive, a flip book): theirs to open, not ours to copy.
                guard SitePhotos.isTheirs(l.url) else { original = original ?? l.url; continue }
                if let p = await read(l.url, v, l.words) { if p.wrong { original = original ?? home.url; continue }; parts.append(p); original = original ?? p.url } else if v.openOnly.contains(l.url) { original = original ?? l.url } else if !(await v.allows(l.url)) { original = original ?? l.url }
            }
            // The menu page only points at the menu: "Food", "Drinks", a PDF, a photo of the card.
            if !parts.contains(where: { $0.text != nil }) {
                for p in parts {
                    let more = await deeper(p, spot, v)
                    if more.asks { return .menu(made([], title: nil, others: more.others, fallback: p.url)) }
                    parts += more.parts
                    if others.isEmpty { others = more.others; if !others.isEmpty { title = more.title } }
                    if let o = more.original { original = o }
                }
            }
            // Every one of them was another country's.
            if c.same.isEmpty { others = [] }
        }
        if !parts.contains(where: { $0.text != nil }) {
            // One page with everything on it.
            if home.text != nil, readsSites, own.fits(home.url, words: "", names: MenuHTML.names(html)) { return .menu(made([home], title: nil, others: [], fallback: nil)) }
            if !named {
                var tries = links.prefix(3).map(\.url)
                if let guess = URL(string: "/menu", relativeTo: home.url)?.absoluteURL { tries.insert(guess, at: 0) }
                for u in tries where !parts.contains(where: { $0.text != nil }) {
                    guard let p = await read(u, v), !p.wrong else { continue }
                    parts.append(p)
                    if p.text == nil {
                        let more = await deeper(p, spot, v)
                        if more.asks { return .menu(made([], title: nil, others: more.others, fallback: p.url)) }
                        parts += more.parts
                    }
                }
            }
        }
        if Task.isCancelled { return .unreachable }
        guard parts.contains(where: { $0.text != nil }) || original != nil else { return .none }
        return .menu(made(parts, title: title, others: others, fallback: original))
    }

    /// What a menu page leads to: its own menu links, then pictures of the menu on it.
    private static func deeper(_ p: Part, _ spot: Spot, _ v: Look) async -> (parts: [Part], others: [MenuLink], title: String?, original: URL?, asks: Bool) {
        guard let html = p.html else { return ([], [], nil, nil, false) }
        var out: [Part] = [], original: URL?
        // A page can link back to the pages we came from.
        let links = MenuLinks.find(html, base: p.url).filter { opens($0.url) && v.site?.isShop($0.url, $0.words) != true && $0.score >= 8 && !v.asked.contains(MenuLinks.plain($0.url)) }
        let c = links.isEmpty ? MenuLinks.Choice(same: [], others: []) : toldApart(MenuLinks.choose(links, name: spot.name, area: spot.area, city: spot.city, country: spot.country))
        if c.asks { return ([], c.others, nil, nil, true) }
        for l in c.same {
            guard SitePhotos.isTheirs(l.url) else { original = original ?? l.url; continue }
            if let q = await read(l.url, v, l.words, under: true) { if q.wrong { continue }; out.append(q); if q.form != .page { original = original ?? q.url } } else if v.openOnly.contains(l.url) { original = original ?? l.url }
        }
        if !out.contains(where: { $0.text != nil }) {
            let said = SitePhotos.pictures(in: html, base: p.url).filter { u in
                let f = (u.lastPathComponent.removingPercentEncoding ?? u.lastPathComponent).lowercased()
                return ["menu", "carta", "speisekarte", "メニュー", "菜单", "菜單", "메뉴"].contains { f.contains($0) }
            }
            for u in said.prefix(3) { if let q = await read(u, v, under: true), !q.wrong, q.text != nil { out.append(q) } }
        }
        return (out, c.others, c.others.isEmpty ? nil : c.same.first.map(title), original, false)
    }

    /// Several parts (food, drinks, each PDF) as one menu; with none readable, just where to open it.
    private static func made(_ parts: [Part], title: String?, others: [MenuLink], fallback: URL?) -> PlaceMenu {
        let good = parts.filter { $0.text != nil }, text = MenuReading.join(good.compactMap(\.text))
        let shown = good.first ?? parts.first { $0.url == fallback } ?? parts.first { $0.form != .page }
        // As old as its oldest part: nothing here is claimed to be newer than it is.
        let dates = (good.isEmpty ? [shown].compactMap { $0 } : good).compactMap(\.changed)
        var seen = Set<String>()
        return PlaceMenu(groups: text?.groups ?? [], currency: text?.currency, source: good.isEmpty ? fallback ?? shown?.url : shown?.url,
                         form: shown?.form ?? .page, changed: dates.min(), checked: .now, title: title.flatMap { $0.isEmpty ? nil : $0 },
                         others: others.map { PlaceMenu.Other(title: self.title($0), url: $0.url) }.filter { !$0.title.isEmpty && seen.insert($0.title.lowercased()).inserted }.prefix(12).map { $0 })
    }

    /// Links that all say "View menu" are told apart by their address, or a branch would vanish behind its twin.
    private static func toldApart(_ c: MenuLinks.Choice) -> MenuLinks.Choice {
        var c = c
        let all = c.same + c.others, said = Dictionary(all.map { (title($0).lowercased(), Set([$0.url])) }, uniquingKeysWith: { $0.union($1) })
        let short = Dictionary(all.map { (address($0.url).lowercased(), Set([$0.url])) }, uniquingKeysWith: { $0.union($1) })
        func fix(_ l: MenuLink) -> MenuLink {
            guard said[title(l).lowercased(), default: []].count > 1 else { return l }
            var l = l
            let a = address(l.url)
            l.words = short[a.lowercased(), default: []].count > 1 ? address(l.url.deletingLastPathComponent()) + ", " + a.lowercased() : a
            return l
        }
        c.same = c.same.map(fix); c.others = c.others.map(fix)
        return c
    }
    private static func address(_ u: URL) -> String {
        let f = u.deletingPathExtension().lastPathComponent.removingPercentEncoding ?? ""
        let s = f.replacingOccurrences(of: "[-_+]+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        return s.prefix(1).uppercased() + s.dropFirst()
    }

    /// A link's own words, or its address read as words: "/cafe-menu-uae" is "Cafe menu uae".
    private static func title(_ l: MenuLink) -> String {
        let w = MenuReading.clean(l.words)
        if w.count > 1 { return String(w.prefix(60)) }
        return String(address(l.url).prefix(60))
    }

    /// Places restaurants keep a menu we don't read but are happy to open.
    private static let shelves = ["drive.google.com", "docs.google.com", "dropbox.com", "canva.com", "issuu.com", "flipsnack.com", "onedrive.live.com"]
    private static func opens(_ u: URL) -> Bool {
        let h = u.host()?.lowercased() ?? ""
        return SitePhotos.isTheirs(u) || shelves.contains { h == $0 || h.hasSuffix("." + $0) }
    }

    // MARK: Reading one thing

    /// `words`: what the link to it said. `under`: it was found on a page that is this spot's.
    private static func read(_ url: URL, _ v: Look, _ words: String = "", under: Bool = false) async -> Part? {
        if let s = v.site, !s.reads(url, words) { if !s.isShop(url, words) { v.openOnly.insert(url) }; return nil }
        // Its address already says another branch: nothing to load.
        func fits(_ u: URL, _ names: String = "") -> Bool { v.picked || v.site?.fits(u, words: words, names: names, under: under) != false }
        guard !v.over, v.left > 100_000, SitePhotos.isTheirs(url), v.asked.insert(MenuLinks.plain(url)).inserted else { return nil }
        guard await v.allows(url) else { v.openOnly.insert(url); return nil }
        v.fetches += 1
        let r: (data: Data, url: URL, type: String, modified: String?)
        switch await SitePhotos.load(url, accept: "text/html,application/xhtml+xml,application/pdf,image/*;q=0.8,*/*;q=0.5", limit: v.left) {
        case .got(let d, let u, let t, let m): r = (d, u, t, m)
        case .tooBig: v.openOnly.insert(url); return nil
        case .failed: return nil
        }
        v.left -= r.data.count
        guard SitePhotos.isTheirs(r.url) else { if opens(r.url) { v.openOnly.insert(url) }; return nil }
        // Sent on to somewhere else: that page has rules of its own.
        if r.url.host() != url.host(), !(await v.allows(r.url)) { v.openOnly.insert(url); return nil }
        if let s = v.site, !s.reads(r.url, words) { return nil }
        let sent = r.modified.flatMap(MenuHTML.httpDate), uploaded = uploadDay(r.url)
        let form = MenuLinks.form(r.url)
        if form != .page || !(r.type.contains("html") || r.type.isEmpty), !fits(r.url) { return Part(text: nil, form: .page, url: r.url, wrong: true) }
        if r.data.prefix(1024).range(of: Data("%PDF".utf8)) != nil {
            let (pages, date) = pdf(r.data)
            return Part(text: MenuLayout.menu(pages: pages, local: v.local), form: .pdf, url: r.url, changed: sensible(date) ?? sensible(sent) ?? sensible(uploaded))
        }
        if r.type.hasPrefix("image/") {
            guard let img = picture(r.data) else { return nil }
            return Part(text: MenuLayout.menu(pages: [Self.words(in: img)], local: v.local), form: .picture, url: r.url, changed: sensible(sent) ?? sensible(uploaded))
        }
        guard r.type.isEmpty || r.type.contains("html") || r.type.hasPrefix("text/") else { return nil }
        let html = String(decoding: r.data.prefix(3_000_000), as: UTF8.self)
        // Many sites are put together as you ask, and say they changed this minute.
        let old = sent.flatMap { Date.now.timeIntervalSince($0) > 48 * 3600 ? $0 : nil }
        if v.site != nil, !fits(r.url, MenuHTML.names(html)) { return Part(text: nil, form: .page, url: r.url, wrong: true) }
        return Part(text: MenuHTML.menu(html, local: v.local), form: .page, url: r.url, changed: sensible(MenuHTML.modified(html)) ?? sensible(old), html: html)
    }

    /// "/uploads/2025/11/menu.pdf" was put there in November 2025.
    private static func uploadDay(_ u: URL) -> Date? {
        let path = u.path()
        guard let r = path.range(of: #"/20\d{2}/(?:0[1-9]|1[0-2])/"#, options: .regularExpression) else { return nil }
        let bits = path[r].split(separator: "/")
        return MenuHTML.day("\(bits[0])-\(bits[1])-01")
    }
    private static func sensible(_ d: Date?) -> Date? {
        guard let d, d <= Date.now.addingTimeInterval(86_400), d > Date(timeIntervalSince1970: 1_262_304_000) else { return nil }   // 2010
        return d
    }

    // MARK: PDFs and pictures

    /// Every page's words and where they sit. Drawn and read like a photo, because the text inside a PDF comes in no useful order.
    private static func pdf(_ data: Data) -> (pages: [[MenuPiece]], changed: Date?) {
        guard let doc = PDFDocument(data: data), !doc.isLocked else { return ([], nil) }
        let pages = (0..<min(8, doc.pageCount)).compactMap { i -> [MenuPiece]? in
            guard !Task.isCancelled, let page = doc.page(at: i) else { return nil }
            return autoreleasepool { () -> [MenuPiece]? in
                let b = page.bounds(for: .cropBox)
                guard b.width > 1, b.height > 1 else { return nil }
                let s = 2600 / max(b.width, b.height)
                // Turned pages come out the right way up here, so the longer side may be either.
                let turned = page.rotation % 180 != 0
                let size = CGSize(width: (turned ? b.height : b.width) * s, height: (turned ? b.width : b.height) * s)
                return page.thumbnail(of: size, for: .cropBox).cgImage.map { words(in: $0) }
            }
        }
        let a = doc.documentAttributes
        return (pages, a?[PDFDocumentAttribute.modificationDateAttribute] as? Date ?? a?[PDFDocumentAttribute.creationDateAttribute] as? Date)
    }

    private static func picture(_ data: Data) -> CGImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let img = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                                               kCGImageSourceThumbnailMaxPixelSize: 3000] as CFDictionary)
        // Too small to hold a menu anyone could read.
        guard let img, max(img.width, img.height) >= 600 else { return nil }
        return img
    }

    /// Apple's text recognition, on the phone.
    static func words(in img: CGImage, turned: CGImagePropertyOrientation = .up) -> [MenuPiece] {
        let req = VNRecognizeTextRequest()
        req.recognitionLevel = .accurate
        req.automaticallyDetectsLanguage = true
        req.usesLanguageCorrection = true
        req.minimumTextHeight = 0.004
        guard (try? VNImageRequestHandler(cgImage: img, orientation: turned).perform([req])) != nil else { return [] }
        let sideways = [.left, .right, .leftMirrored, .rightMirrored].contains(turned)
        let tall = sideways ? Double(img.width) / Double(img.height) : Double(img.height) / Double(img.width)
        func at(_ p: CGPoint) -> SIMD2<Double> { SIMD2(Double(p.x), Double(1 - p.y) * tall) }
        return MenuLayout.straight((req.results ?? []).compactMap { o in
            guard let t = o.topCandidates(1).first, t.confidence >= 0.3 else { return nil }
            return MenuBox(text: t.string, topLeft: at(o.topLeft), topRight: at(o.topRight), bottomRight: at(o.bottomRight), bottomLeft: at(o.bottomLeft))
        })
    }
}

// MARK: - Every spot's menu, kept on the phone

@MainActor
final class MenuStore: ObservableObject {
    static let shared = MenuStore()

    /// `none`: no menu online, or no website. `unreachable`: the site didn't answer this time.
    enum State: Equatable { case looking, found(PlaceMenu), none, unreachable }
    /// By place id.
    @Published private(set) var states: [String: State] = [:]

    /// What a site gave us, and when to ask it again.
    private struct Entry: Codable {
        var menu: PlaceMenu?
        var reached: Bool
        var site: URL?
        var again: Date
        /// The branch you picked: read from then on.
        var chosen: PlaceMenu.Other? = nil
        /// When you last looked, so the ones you never go back to make room.
        var seen: Date? = nil
    }
    /// Your own photos of a menu, and what they said.
    private struct Own: Codable { var files: [String]; var menu: PlaceMenu? }

    private var sites: [String: Entry]
    private var own: [String: Own]
    /// The look under way for each spot. A newer one takes over, and the older one's answer is dropped.
    private var looks: [String: UUID] = [:]

    /// On wifi a big PDF is fine; on mobile data a few pages are.
    private let path = NWPathMonitor()
    /// Files are written and removed in order, off the main thread.
    private static let disk = DispatchQueue(label: "chili.menus", qos: .utility)
    /// Goes up when somebody signs out, so nothing still being read lands on the next person's phone.
    private var people = 0
    private static let file = URL.cachesDirectory.appending(path: "place-menus-v1.json")
    private static let folder = URL.applicationSupportDirectory.appending(path: "menu-photos", directoryHint: .isDirectory)
    private static let ownFile = folder.appending(path: "menus.json")

    private init() {
        path.start(queue: Self.disk)
        sites = (try? Data(contentsOf: Self.file)).flatMap { try? JSONDecoder().decode([String: Entry].self, from: $0) } ?? [:]
        own = (try? Data(contentsOf: Self.ownFile)).flatMap { try? JSONDecoder().decode([String: Own].self, from: $0) } ?? [:]
    }

    /// Your own photo of the menu wins while it's fresh: you took it because you were there. Then the site's, an older photo's,
    /// the original to open, and what looking found out.
    private func state(_ id: String) -> State? {
        let site = sites[id], mine = own[id]?.menu
        if let mine, mine.readable, (mine.changed ?? mine.checked) > .now.addingTimeInterval(-182 * 86_400) { return .found(mine) }
        if let m = site?.menu, m.readable { return .found(m) }
        if let mine, mine.readable { return .found(mine) }
        if let m = site?.menu { return .found(m) }
        return site.map { $0.reached ? State.none : State.unreachable }
    }

    func menu(_ p: Place) -> PlaceMenu? {
        if AppConfig.demo, own[p.id] == nil { return Self.demo(p) }
        if case .found(let m)? = state(p.id) { return m }
        return nil
    }

    /// Shows what we have at once, and asks the site again when that's older than three days.
    /// `sure`: whether no site means it has none, or only that we couldn't find out (offline).
    func look(_ p: Place, site: URL?, sure: Bool = true) async {
        if AppConfig.demo {
            states[p.id] = menu(p).map { .found($0) } ?? State.none
            return
        }
        let had = sites[p.id]
        // No address for a site (this time): what we know stands, and nothing is written down.
        guard let site else { states[p.id] = state(p.id) ?? (sure ? State.none : .unreachable); return }
        if let had, had.again > .now, had.site?.host() == site.host() { sites[p.id]?.seen = .now; states[p.id] = state(p.id); return }
        await read(p, site: site, chosen: had?.site?.host() == site.host() ? had?.chosen : nil)
    }

    /// Another branch's menu, for this spot from now on.
    func choose(_ o: PlaceMenu.Other, for p: Place) async {
        guard !AppConfig.demo, let site = sites[p.id]?.site else { return }
        await read(p, site: site, chosen: o, picked: true)
    }

    private func read(_ p: Place, site: URL, chosen: PlaceMenu.Other?, picked: Bool = false) async {
        let had = sites[p.id], look = UUID()
        looks[p.id] = look
        // Something to read stays up while we check. A branch just picked replaces it, so that waits.
        if !picked, case .found(let m)? = state(p.id) { states[p.id] = .found(m) } else { states[p.id] = .looking }
        let answer = await MenuReader.find(site, for: .init(name: p.name, area: p.area, city: p.city, country: p.country), chosen: chosen,
                                           bytes: path.currentPath.isExpensive || path.currentPath.isConstrained || path.currentPath.status != .satisfied ? 4_000_000 : 16_000_000)
        guard looks[p.id] == look else { return }
        looks[p.id] = nil
        // You left the page: it didn't fail, it never finished.
        guard !Task.isCancelled else { states[p.id] = state(p.id); return }

        func from(_ days: Double) -> Date { Date.now.addingTimeInterval(days * 86_400) }
        let hour = 1.0 / 24
        switch answer {
        case .menu(var m):
            if let chosen, let old = had?.menu {
                // The one shown until now joins the choices, and the one picked leaves them.
                var all = old.others
                if let t = old.title, let s = old.source, t != chosen.title { all.insert(.init(title: t, url: s), at: 0) }
                m.others = all.filter { $0.title != chosen.title }
            }
            // It could be read last time and can't now: more likely today's hiccup than a new menu.
            if !picked, !m.readable, let old = had?.menu, old.readable, Date.now.timeIntervalSince(old.checked) < 30 * 86_400 {
                sites[p.id] = Entry(menu: old, reached: true, site: site, again: from(1), chosen: chosen)
            } else { sites[p.id] = Entry(menu: m, reached: true, site: site, again: from(m.readable || m.asks ? 3 : 1), chosen: chosen) }
        case .none:
            if let old = had?.menu, old.readable, Date.now.timeIntervalSince(old.checked) < 30 * 86_400 {
                sites[p.id] = Entry(menu: old, reached: true, site: site, again: from(1), chosen: had?.chosen)
            } else { sites[p.id] = Entry(menu: nil, reached: true, site: site, again: from(14)) }
        case .unreachable:
            // The old one is still the best we have, and it says when it was checked.
            sites[p.id] = Entry(menu: had?.menu, reached: had?.menu != nil, site: site, again: from(hour), chosen: had?.chosen)
        }
        sites[p.id]?.seen = .now
        states[p.id] = state(p.id)
        // The last hundred spots you looked at.
        if sites.count > 100 {
            for (id, _) in sites.sorted(by: { ($0.value.seen ?? .distantPast) < ($1.value.seen ?? .distantPast) }).prefix(sites.count - 100) { sites[id] = nil }
        }
        let all = sites
        Self.disk.async { if let d = try? JSONEncoder().encode(all) { try? d.write(to: Self.file, options: .atomic) } }
    }

    // MARK: Your own photos of it

    /// Reads your photos of the menu, page by page in the order you took them. The photos are kept even when no dish could be.
    func read(photos: [UIImage], taken: Date? = nil, for p: Place) async -> Bool {
        guard !photos.isEmpty else { return false }
        let who = people
        let local = Currency.code(forCountry: p.country) ?? ""
        let got = await Task.detached(priority: .userInitiated) { () -> (jpegs: [Data], text: MenuText?) in
            var jpegs: [Data] = [], pages: [[MenuPiece]] = []
            for img in photos.prefix(Self.mostPhotos) {
                autoreleasepool {
                    let small = Self.sized(img)
                    if let d = small.jpegData(compressionQuality: 0.82) { jpegs.append(d) }
                    if let cg = small.cgImage { pages.append(MenuReader.words(in: cg, turned: CGImagePropertyOrientation(small.imageOrientation))) }
                }
            }
            return (jpegs, MenuLayout.menu(pages: pages, local: local))
        }.value
        guard who == people else { return false }

        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        let files = got.jpegs.compactMap { d -> String? in
            let f = Self.name(p.id) + "-" + UUID().uuidString + ".jpg"
            return (try? d.write(to: Self.folder.appending(path: f), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) == nil ? nil : f
        }
        var mine = own[p.id] ?? Own(files: [], menu: nil)
        // More pages of the menu in your hand, or a new menu months later, which takes the old one's place.
        let sameMenu = mine.menu.map { Date.now.timeIntervalSince($0.checked) < 3600 } ?? true
        if !sameMenu, got.text != nil { remove(mine.files); mine = Own(files: [], menu: nil) }
        mine.files += files
        if let text = got.text {
            let all = MenuReading.join([mine.menu.map { MenuText(groups: $0.groups, currency: $0.currency) }, text].compactMap { $0 }) ?? text
            mine.menu = PlaceMenu(groups: all.groups, currency: all.currency, source: nil, form: .photo, changed: [taken, sameMenu ? mine.menu?.changed : nil].compactMap { $0 }.min(), checked: .now, title: nil, others: [])
        }
        own[p.id] = mine
        saveOwn()
        states[p.id] = state(p.id) ?? State.none
        return got.text != nil
    }

    nonisolated static let mostPhotos = 12

    func photos(_ p: Place) -> [URL] {
        (own[p.id]?.files ?? []).map { Self.folder.appending(path: $0) }.filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    func removePhotos(_ p: Place) {
        guard let mine = own.removeValue(forKey: p.id) else { return }
        remove(mine.files)
        saveOwn()
        states[p.id] = AppConfig.demo ? Self.demo(p).map { .found($0) } ?? State.none : state(p.id) ?? State.none
    }

    /// Signed out: your photos go, what they said, and which places' menus you looked at.
    func reset() {
        people += 1
        own = [:]; sites = [:]; looks = [:]
        Self.disk.async { try? FileManager.default.removeItem(at: Self.file) }
        try? FileManager.default.removeItem(at: Self.folder)
        states = [:]
    }

    private func remove(_ files: [String]) { for f in files { try? FileManager.default.removeItem(at: Self.folder.appending(path: f)) } }
    private func saveOwn() {
        guard let d = try? JSONEncoder().encode(own) else { return }
        try? d.write(to: Self.ownFile, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
    private static func name(_ id: String) -> String { SHA256.hash(data: Data(id.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined() }

    /// Big enough to read small print, and no bigger.
    private nonisolated static func sized(_ img: UIImage) -> UIImage {
        let side = max(img.size.width, img.size.height) * img.scale, most: CGFloat = 3000
        guard side > most else { return img }
        let size = CGSize(width: img.size.width * img.scale * most / side, height: img.size.height * img.scale * most / side)
        let f = UIGraphicsImageRendererFormat(); f.scale = 1
        return UIGraphicsImageRenderer(size: size, format: f).image { _ in img.draw(in: CGRect(origin: .zero, size: size)) }
    }

    // MARK: Demo

    /// Demo mode has no internet: one spot with a menu, the rest without. `-noMenu` takes it away, `-menuPicture` makes it one
    /// that can only be opened.
    private static func demo(_ p: Place) -> PlaceMenu? {
        guard p.id == "cicheti", !Launch.has("-noMenu") else { return nil }
        var c = DateComponents(); c.year = 2026; c.month = 9; c.day = 23; c.hour = 12
        let changed = Calendar(identifier: .gregorian).date(from: c), code = Currency.code(forCountry: p.country)
        let source = URL(string: "https://example.com/menu")
        if Launch.has("-menuBranches") {
            return PlaceMenu(groups: [], currency: nil, source: source, form: .page, changed: nil, checked: .now, title: nil,
                             others: ["Orchard menu", "Marina menu"].compactMap { t in source.map { PlaceMenu.Other(title: t, url: $0) } })
        }
        if Launch.has("-menuPicture") {
            return PlaceMenu(groups: [], currency: nil, source: source, form: .picture, changed: nil, checked: .now, title: nil, others: [])
        }
        func group(_ title: String, _ dishes: [(String, Double)]) -> MenuGroup { MenuGroup(title: title, dishes: dishes.map { MenuDish(name: $0.0, price: $0.1) }) }
        var drinks = group("Drinks", [("Negroni", 24), ("Aperol Spritz", 22), ("Limoncello", 14)])
        drinks.dishes.append(MenuDish(name: "House Red", price: 18, more: true))
        return PlaceMenu(groups: [group("To start", [("Burrata", 26), ("Focaccia", 9), ("Beef Carpaccio", 28), ("Fried Zucchini Flowers", 19), ("Marinated Olives", 8)]),
                                  group("Pasta", [(DemoSpots.mainDish, 38), ("Pappardelle al Ragù", 34), ("Ricotta Gnocchi", 30), ("Tagliatelle with Mushrooms", 32), ("Lasagne", 33)]),
                                  drinks,
                                  group("Sweet", [("Tiramisu", 16), ("Affogato", 12), ("Panna Cotta", 14), ("Lemon Tart", 15)])],
                         currency: code, source: source, form: .page, changed: changed, checked: .now, title: nil, others: [])
    }
}
