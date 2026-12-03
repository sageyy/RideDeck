import Foundation

/// 按轨迹段绘制/导出；绝不跨暂停、无效点或 GPS 中断连线。
enum RideRoute {
    static let gapSeconds: TimeInterval = 20
    static let privacyRadius: Double = 500

    static func isValid(_ point: TrackPoint) -> Bool {
        (-90...90).contains(point.latitude) && (-180...180).contains(point.longitude)
    }

    static func breaks(after previous: TrackPoint, before point: TrackPoint) -> Bool {
        let elapsed = point.timestamp.timeIntervalSince(previous.timestamp)
        return point.segmentStart == true || elapsed < 0 || elapsed > gapSeconds
    }

    static func segments(_ track: [TrackPoint], maskingEnds: Bool = false) -> [[TrackPoint]] {
        let start = track.first(where: isValid)
        let end = track.last(where: isValid)
        if maskingEnds, start == nil || end == nil { return [] }
        var result: [[TrackPoint]] = []
        var segment: [TrackPoint] = []
        for point in track {
            let masked = maskingEnds && (start.map { distance($0, point) <= privacyRadius } == true ||
                                         end.map { distance($0, point) <= privacyRadius } == true)
            if masked || !isValid(point) || segment.last.map({ breaks(after: $0, before: point) }) == true {
                if !segment.isEmpty { result.append(segment) }
                segment.removeAll(keepingCapacity: true)
            }
            if !masked, isValid(point) { segment.append(point) }
        }
        if !segment.isEmpty { result.append(segment) }
        return result
    }

    static func longitudeDelta(_ longitude: Double, relativeTo reference: Double) -> Double {
        (longitude - reference + 540).truncatingRemainder(dividingBy: 360) - 180
    }

    static func distance(_ a: TrackPoint, _ b: TrackPoint) -> Double {
        let radians = Double.pi / 180
        let dy = (b.latitude - a.latitude) * radians / 2
        let dx = longitudeDelta(b.longitude, relativeTo: a.longitude) * radians / 2
        let h = pow(sin(dy), 2) + cos(a.latitude * radians) * cos(b.latitude * radians) * pow(sin(dx), 2)
        return 12_742_000 * asin(sqrt(min(1, max(0, h))))
    }

    /// 标准 WGS84 GPX 1.1；不包含车辆、标记、速度或采样时间等隐私数据。
    static func gpx(_ segments: [[TrackPoint]]) -> Data? {
        let route = segments.filter { $0.count >= 2 }
        guard !route.isEmpty else { return nil }
        let posix = Locale(identifier: "en_US_POSIX")
        var xml = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<gpx version=\"1.1\" creator=\"RideDeck\" xmlns=\"http://www.topografix.com/GPX/1/1\"><trk><name>RideDeck 骑行线路</name>"
        for segment in route {
            xml += "<trkseg>"
            for point in segment {
                xml += String(format: "<trkpt lat=\"%.7f\" lon=\"%.7f\">", locale: posix, point.latitude, point.longitude)
                if point.altitude.isFinite { xml += String(format: "<ele>%.1f</ele>", locale: posix, point.altitude) }
                xml += "</trkpt>"
            }
            xml += "</trkseg>"
        }
        xml += "</trk></gpx>\n"
        return Data(xml.utf8)
    }

    struct Stop {
        let point: TrackPoint
        let duration: TimeInterval
    }

    /// 只将有效轨迹中 60 秒以上的连续低速聚类视为停留，断信号不算停车。
    static func stops(in segments: [[TrackPoint]]) -> [Stop] {
        var stops: [Stop] = []
        for segment in segments {
            var start: TrackPoint?
            var last: TrackPoint?
            func commit() {
                guard let start, let last else { return }
                let duration = last.timestamp.timeIntervalSince(start.timestamp)
                if duration >= 60 { stops.append(Stop(point: start, duration: duration)) }
            }
            for point in segment {
                if point.speed >= 0, point.speed <= 3 {
                    if let anchor = start, distance(anchor, point) > 40 {
                        commit()
                        start = nil
                    }
                    if start == nil { start = point }
                    last = point
                } else {
                    commit()
                    start = nil
                    last = nil
                }
            }
            commit()
        }
        return stops
    }
}

struct RideDraftFile {
    let url: URL

    static var local: Self {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return Self(url: folder.appendingPathComponent("CurrentRide.json"))
    }

    func load() -> RideRecord? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(RideRecord.self, from: data)
    }

    func write(_ record: RideRecord) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        #if os(iOS)
        try JSONEncoder().encode(record).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try JSONEncoder().encode(record).write(to: url, options: .atomic)
        #endif
    }

    func remove() throws {
        if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
    }
}
