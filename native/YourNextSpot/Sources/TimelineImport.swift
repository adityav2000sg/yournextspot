import Foundation
import MapKit

// MARK: - Google Maps Timeline and Swarm: where you actually went, read on the phone.
//
// Google Maps exports Timeline as JSON (Settings in the Maps app, then Export Timeline data). Three shapes turn up:
//  - Android's on-device export: {"semanticSegments": [{startTime, startTimeTimezoneUtcOffsetMinutes, visit: {topCandidate:
//    {placeId, semanticType, placeLocation: {latLng: "1.2834°, 103.8607°"}}}}]}
//  - iPhone's on-device export: a bare array of {startTime, endTime, visit: {topCandidate: {placeID, semanticType,
//    placeLocation: "geo:1.2834,103.8607"}}}
//  - the older Takeout one: {"timelineObjects": [{placeVisit: {location: {latitudeE7, longitudeE7, placeId, name},
//    duration: {startTimestamp}}}]}
// Swarm's data download has checkins as JSON ({"items": [{createdAt, timeZoneOffset, venue: {name, location: {lat, lng}}}]})
// or as a CSV with venue, lat, lng and date columns.
//
// Each stop is grouped by place, one visit per day, and keeps only the day and the hour (which becomes the meal slot).
// Timeline has no names, so a stop is matched to the restaurants, cafés and bars around it on Apple Maps. Only one there:
// that's the place. Several: the review asks which, never the nearest. Anywhere else (home, work, the gym) just doesn't
// match and is left out.

/// One day at one place: the day as it was where you were, and the hour (for the meal slot).
struct ImportStamp: Codable, Hashable {
    var day: Date
    var hour: Int
}

/// A stop read from a Timeline or Swarm file, before it's matched.
struct TimelineStop {
    var key: String
    var name: String?
    var coordinate: CLLocationCoordinate2D
    /// The wall-clock time where you were, as a date in this phone's calendar.
    var local: Date
}

enum TimelineImport {
    /// Distinct places matched at most: each one is an Apple Maps search, and Apple asks us to go easy.
    static let maxPlaces = 300
    /// Stops shorter than this (when the file says how long) are walking past, not eating.
    static let minMinutes = 10.0
    /// How far from the stop a restaurant, café or bar can be and still count.
    static let radius: CLLocationDistance = 100
    static let food: [MKPointOfInterestCategory] = [.restaurant, .cafe, .bakery, .brewery, .winery, .distillery, .nightlife]

    enum Source { case timeline, swarm }

    // MARK: Reading

    /// The file's stops, or nil when it isn't a Timeline or Swarm export.
    static func stops(json data: Data) -> (Source, [TimelineStop])? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) else { return nil }
        if let d = obj as? [String: Any] {
            if let segs = d["semanticSegments"] as? [[String: Any]] { return (.timeline, segments(segs)) }
            if let objs = d["timelineObjects"] as? [[String: Any]] { return (.timeline, takeout(objs)) }
            // Swarm: {"items": [...]}, sometimes under "response" or "checkins".
            for c in [d["items"], (d["checkins"] as? [String: Any])?["items"], d["checkins"],
                      ((d["response"] as? [String: Any])?["checkins"] as? [String: Any])?["items"]] {
                if let items = c as? [[String: Any]], items.contains(where: { $0["venue"] != nil }) { return (.swarm, checkins(items)) }
            }
            return nil
        }
        if let arr = obj as? [[String: Any]] {
            if arr.contains(where: { $0["visit"] != nil || $0["timelinePath"] != nil || $0["activity"] != nil }) { return (.timeline, segments(arr)) }
            if arr.contains(where: { $0["venue"] != nil }) { return (.swarm, checkins(arr)) }
        }
        return nil
    }

    /// Swarm's checkins as a CSV: a venue name, a latitude and longitude, and a date. Nil when the columns aren't there.
    static func stops(csv rows: [[String]]) -> [TimelineStop]? {
        guard let head = rows.first?.map({ $0.lowercased().trimmingCharacters(in: .whitespaces) }) else { return nil }
        func col(_ names: [String]) -> Int? { head.firstIndex { names.contains($0) } }
        guard let lat = col(["lat", "latitude", "venue_lat", "venue lat", "venuelat"]),
              let lng = col(["lng", "lon", "long", "longitude", "venue_lng", "venue lng", "venuelng"]),
              let when = col(["createdat", "created_at", "created at", "date", "checkin_date", "time", "timestamp"]) else { return nil }
        let name = col(["venue", "venue_name", "venue name", "venuename", "name", "place"])
        let tz = col(["timezoneoffset", "timezone_offset", "time_zone_offset"])
        let vid = col(["venue_id", "venueid", "venue id"])
        var out: [TimelineStop] = []
        for r in rows.dropFirst() {
            func cell(_ i: Int?) -> String? { i.flatMap { r.indices.contains($0) ? r[$0].trimmingCharacters(in: .whitespaces) : nil } }
            guard let la = cell(lat).flatMap(Double.init), let lo = cell(lng).flatMap(Double.init), valid(la, lo),
                  let t = cell(when), let date = parse(t) else { continue }
            let offset = cell(tz).flatMap(Int.init)
            let n = cell(name)?.isEmpty == false ? cell(name) : nil
            out.append(TimelineStop(key: cell(vid).flatMap { $0.isEmpty ? nil : $0 } ?? n?.lowercased() ?? coordKey(la, lo),
                                    name: n, coordinate: .init(latitude: la, longitude: lo),
                                    local: wallClock(date.date, offsetMinutes: offset ?? date.offset)))
        }
        return out.isEmpty ? nil : out
    }

    /// Semantic types that are never a meal out.
    private static let notOut: Set<String> = ["inferred_home", "inferred_work", "home", "work", "searched_address"]

    private static func segments(_ segs: [[String: Any]]) -> [TimelineStop] {
        var out: [TimelineStop] = []
        for s in segs {
            guard let visit = s["visit"] as? [String: Any], let top = visit["topCandidate"] as? [String: Any] else { continue }
            if let t = top["semanticType"] as? String, notOut.contains(t.lowercased()) { continue }
            guard let c = coordinate(top["placeLocation"]), let st = (s["startTime"] as? String).flatMap(parse) else { continue }
            if let et = (s["endTime"] as? String).flatMap(parse), et.date.timeIntervalSince(st.date) < minMinutes * 60 { continue }
            let offset = (s["startTimeTimezoneUtcOffsetMinutes"] as? NSNumber)?.intValue ?? st.offset
            let pid = (top["placeId"] as? String) ?? (top["placeID"] as? String)
            out.append(TimelineStop(key: pid ?? coordKey(c.latitude, c.longitude), name: nil, coordinate: c,
                                    local: wallClock(st.date, offsetMinutes: offset)))
        }
        return out
    }

    private static func takeout(_ objs: [[String: Any]]) -> [TimelineStop] {
        var out: [TimelineStop] = []
        for o in objs {
            guard let v = o["placeVisit"] as? [String: Any], let loc = v["location"] as? [String: Any] else { continue }
            if let t = loc["semanticType"] as? String, t.lowercased().contains("home") || t.lowercased().contains("work") { continue }
            guard let la = (loc["latitudeE7"] as? NSNumber)?.doubleValue, let lo = (loc["longitudeE7"] as? NSNumber)?.doubleValue,
                  valid(la / 1e7, lo / 1e7) else { continue }
            let dur = v["duration"] as? [String: Any] ?? [:]
            guard let st = time(dur["startTimestamp"] ?? dur["startTimestampMs"]) else { continue }
            if let et = time(dur["endTimestamp"] ?? dur["endTimestampMs"]), et.date.timeIntervalSince(st.date) < minMinutes * 60 { continue }
            let name = (loc["name"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            out.append(TimelineStop(key: (loc["placeId"] as? String) ?? coordKey(la / 1e7, lo / 1e7), name: name,
                                    coordinate: .init(latitude: la / 1e7, longitude: lo / 1e7), local: wallClock(st.date, offsetMinutes: st.offset)))
        }
        return out
    }

    private static func checkins(_ items: [[String: Any]]) -> [TimelineStop] {
        var out: [TimelineStop] = []
        for i in items {
            let venue = i["venue"] as? [String: Any] ?? [:]
            let loc = venue["location"] as? [String: Any] ?? [:]
            func num(_ keys: [String]) -> Double? {
                for d in [loc, venue, i] { for k in keys { if let n = (d[k] as? NSNumber)?.doubleValue ?? (d[k] as? String).flatMap(Double.init) { return n } } }
                return nil
            }
            guard let la = num(["lat", "latitude"]), let lo = num(["lng", "lon", "longitude"]), valid(la, lo),
                  let at = time(i["createdAt"] ?? i["created_at"] ?? i["date"]) else { continue }
            let offset = (i["timeZoneOffset"] as? NSNumber)?.intValue ?? at.offset
            let name = (venue["name"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            out.append(TimelineStop(key: (venue["id"] as? String) ?? name?.lowercased() ?? coordKey(la, lo), name: name,
                                    coordinate: .init(latitude: la, longitude: lo), local: wallClock(at.date, offsetMinutes: offset)))
        }
        return out
    }

    // MARK: Grouping

    /// One candidate per place (most recent first), each with its days. A place seen twice in a day counts once.
    static func candidates(_ stops: [TimelineStop]) -> [ImportCandidate] {
        let cal = Calendar.current
        var byKey: [String: (stop: TimelineStop, stamps: [Date: Int])] = [:]
        for s in stops {
            let day = cal.startOfDay(for: s.local), hour = cal.component(.hour, from: s.local)
            var g = byKey[s.key] ?? (s, [:])
            // The first meal of the day there is the one that counts.
            if let h = g.stamps[day] { g.stamps[day] = min(h, hour) } else { g.stamps[day] = hour }
            if g.stop.name == nil, s.name != nil { g.stop.name = s.name }
            byKey[s.key] = g
        }
        return byKey.values
            .map { g in (g.stop, g.stamps.map { ImportStamp(day: $0.key, hour: $0.value) }.sorted { $0.day > $1.day }) }
            .sorted { ($0.1.first?.day ?? .distantPast) > ($1.1.first?.day ?? .distantPast) }
            .prefix(maxPlaces)
            .map { stop, stamps in
                var c = ImportCandidate(query: stop.name ?? "", near: stop.coordinate)
                c.been = true
                c.stamps = stamps
                c.foodOnly = true
                return c
            }
    }

    /// Same place, more than one source key (Timeline's ID changes now and then): the days together, a day once.
    static func merge(_ a: [ImportStamp], _ b: [ImportStamp]) -> [ImportStamp] {
        var by: [Date: Int] = [:]
        for s in a + b { by[s.day] = min(by[s.day] ?? 24, s.hour) }
        return by.map { ImportStamp(day: $0.key, hour: $0.value) }.sorted { $0.day > $1.day }
    }

    // MARK: Matching

    /// The restaurants, cafés and bars around a stop, nearest first. A named stop (Swarm, older Timeline) also searches by
    /// its name and puts the closest name match first.
    static func match(_ c: ImportCandidate) async -> [MKMapItem] {
        guard let near = c.near else { return [] }
        let here = CLLocation(latitude: near.latitude, longitude: near.longitude)
        func dist(_ i: MKMapItem) -> CLLocationDistance { i.placemark.location?.distance(from: here) ?? .infinity }
        let req = MKLocalPointsOfInterestRequest(center: near, radius: radius)
        req.pointOfInterestFilter = MKPointOfInterestFilter(including: food)
        var items = await run(MKLocalSearch(request: req)).filter { dist($0) <= radius }.sorted { dist($0) < dist($1) }
        if !c.query.isEmpty {
            let named = await HistoryImport.match(c, around: nil).filter { i in
                dist(i) <= 400 && i.pointOfInterestCategory.map { food.contains($0) || $0 == .foodMarket } == true
            }
            let sure = named.filter { HistoryImport.similarity(c.query, $0.name ?? "") >= 0.5 }
            let nearSure = items.filter { HistoryImport.similarity(c.query, $0.name ?? "") >= 0.5 }
            // The venue as Swarm named it, or nothing: a gym next to a café isn't the café.
            let first = sure.isEmpty ? nearSure : sure
            guard !first.isEmpty else { return [] }
            items = first + items.filter { i in !first.contains { $0.name == i.name && dist($0) == dist(i) } }
        }
        return Array(items.prefix(5))
    }

    /// How far the best match is from where you were.
    static func distance(_ c: ImportCandidate, _ item: MKMapItem) -> CLLocationDistance {
        guard let n = c.near, let l = item.placemark.location else { return .infinity }
        return l.distance(from: CLLocation(latitude: n.latitude, longitude: n.longitude))
    }

    /// Whether a stop with no name can only have been one place: it's at the door, and nothing else to eat or drink is around.
    /// The nearest of several isn't enough: in a mall, an airport or a stacked street it's usually wrong.
    static func onlyOne(_ c: ImportCandidate, _ items: [MKMapItem]) -> Bool {
        onlyOne(items.map { distance(c, $0) })
    }

    /// The same question for any spot, from how far each place around it is.
    static func onlyOne(_ metres: [CLLocationDistance]) -> Bool {
        let around = metres.filter { $0 <= radius }
        return around.count == 1 && around[0] <= door
    }
    /// At the door: about as far out as a phone's location usually is.
    static let door: CLLocationDistance = 40

    private static func run(_ search: MKLocalSearch) async -> [MKMapItem] {
        for attempt in 0..<4 {
            do { return try await search.start().mapItems }
            catch let e as MKError where e.code == .loadingThrottled { try? await Task.sleep(for: .seconds(3 * (attempt + 1))) }
            catch { return [] }
        }
        return []
    }

    // MARK: Times and places

    /// "1.2834°, 103.8607°", "geo:1.2834,103.8607" or {"latLng": "..."}.
    static func coordinate(_ any: Any?) -> CLLocationCoordinate2D? {
        let s: String? = (any as? String) ?? ((any as? [String: Any])?["latLng"] as? String)
        guard let s else { return nil }
        let nums = s.matches(of: /-?\d+(?:\.\d+)?/).compactMap { Double($0.output) }
        guard nums.count >= 2, valid(nums[0], nums[1]) else { return nil }
        return .init(latitude: nums[0], longitude: nums[1])
    }

    private static func valid(_ la: Double, _ lo: Double) -> Bool { abs(la) <= 90 && abs(lo) <= 180 && (la != 0 || lo != 0) }
    private static func coordKey(_ la: Double, _ lo: Double) -> String { String(format: "%.4f,%.4f", la, lo) }

    /// A timestamp as a string (ISO 8601, with or without an offset, or Swarm's "2019-05-08 11:23:42.000000"), or seconds or
    /// milliseconds since 1970. The offset comes back when the string carried one.
    static func time(_ any: Any?) -> (date: Date, offset: Int?)? {
        if let n = any as? NSNumber { let v = n.doubleValue; return (Date(timeIntervalSince1970: v > 1e11 ? v / 1000 : v), nil) }
        guard let s = any as? String else { return nil }
        if let v = Double(s) { return (Date(timeIntervalSince1970: v > 1e11 ? v / 1000 : v), nil) }
        return parse(s)
    }

    static func parse(_ raw: String) -> (date: Date, offset: Int?)? {
        let s = raw.trimmingCharacters(in: .whitespaces)
        if let v = Double(s) { return (Date(timeIntervalSince1970: v > 1e11 ? v / 1000 : v), nil) }
        // The offset as written ("+08:00", "-0500", "Z"), so the hour is the one where you were.
        var offset: Int?
        if let m = s.firstMatch(of: /([+-])(\d{2}):?(\d{2})$/) {
            let mins = (Int(m.output.2) ?? 0) * 60 + (Int(m.output.3) ?? 0)
            offset = m.output.1 == "-" ? -mins : mins
        } else if s.hasSuffix("Z") { offset = 0 }
        let iso = ISO8601DateFormatter()
        for opts: ISO8601DateFormatter.Options in [[.withInternetDateTime, .withFractionalSeconds], [.withInternetDateTime]] {
            iso.formatOptions = opts
            if let d = iso.date(from: s) { return (d, offset == 0 && s.hasSuffix("Z") ? nil : offset) }
        }
        // Swarm: "2019-05-08 11:23:42.000000" in UTC, its offset in another column.
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        for fmt in ["yyyy-MM-dd HH:mm:ss.SSSSSS", "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd'T'HH:mm:ss", "EEE MMM dd HH:mm:ss Z yyyy", "yyyy-MM-dd"] {
            f.dateFormat = fmt
            if let d = f.date(from: s) { return (d, nil) }
        }
        return nil
    }

    /// The same wall-clock time it was where you were, as a date in this phone's calendar: a dinner at 8 pm in Tokyo stays
    /// 8 pm on that day, whatever time zone the phone is in now. No offset known: this phone's own zone.
    static func wallClock(_ date: Date, offsetMinutes: Int?) -> Date {
        guard let offsetMinutes, let tz = TimeZone(secondsFromGMT: offsetMinutes * 60) else { return date }
        var there = Calendar(identifier: .gregorian)
        there.timeZone = tz
        let parts = there.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        return Calendar.current.date(from: parts) ?? date
    }
}

extension ImportStamp {
    /// "3 visits, last Sat 14 Mar at dinner" or "Sat 14 Mar at dinner".
    static func summary(_ days: [ImportStamp], last: ImportStamp, kind: Experience) -> String {
        let when = Calendar.current.isDate(last.day, equalTo: .now, toGranularity: .year)
            ? last.day.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
            : last.day.formatted(.dateTime.day().month(.abbreviated).year())
        let slot = loc(kind.moment(hour: last.hour)).lowercased()
        return days.count == 1 ? "\(when), \(slot)" : String(localized: "\(days.count) visits, last \(when), \(slot)")
    }
}
