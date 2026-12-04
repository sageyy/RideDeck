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

    /// CoreLocation 记录的是 WGS84；国内地图底图使用 GCJ-02，显示前必须转换。
    /// 存储、GPX 导出仍保留原始 WGS84，避免改变骑行记录。
    static func gcj02(latitude: Double, longitude: Double) -> (latitude: Double, longitude: Double) {
        guard (1...54).contains(latitude), (73...135).contains(longitude) else { return (latitude, longitude) }
        let x = longitude - 105.0, y = latitude - 35.0
        let a = 6_378_245.0, ee = 0.00669342162296594323
        let radians = latitude / 180.0 * Double.pi
        var magic = sin(radians)
        magic = 1 - ee * magic * magic
        let sqrtMagic = sqrt(magic)
        let dLat = transformedLatitude(x, y) * 180.0 / ((a * (1 - ee)) / (magic * sqrtMagic) * Double.pi)
        let dLon = transformedLongitude(x, y) * 180.0 / (a / sqrtMagic * cos(radians) * Double.pi)
        return (latitude + dLat, longitude + dLon)
    }

    private static func transformedLatitude(_ x: Double, _ y: Double) -> Double {
        var value = -100 + 2 * x + 3 * y + 0.2 * y * y + 0.1 * x * y + 0.2 * sqrt(abs(x))
        value += (20 * sin(6 * x * Double.pi) + 20 * sin(2 * x * Double.pi)) * 2 / 3
        value += (20 * sin(y * Double.pi) + 40 * sin(y / 3 * Double.pi)) * 2 / 3
        value += (160 * sin(y / 12 * Double.pi) + 320 * sin(y * Double.pi / 30)) * 2 / 3
        return value
    }

    private static func transformedLongitude(_ x: Double, _ y: Double) -> Double {
        var value = 300 + x + 2 * y + 0.1 * x * x + 0.1 * x * y + 0.1 * sqrt(abs(x))
        value += (20 * sin(6 * x * Double.pi) + 20 * sin(2 * x * Double.pi)) * 2 / 3
        value += (20 * sin(x * Double.pi) + 40 * sin(x / 3 * Double.pi)) * 2 / 3
        value += (150 * sin(x / 12 * Double.pi) + 300 * sin(x / 30 * Double.pi)) * 2 / 3
        return value
    }

    /// 为外部地图的途经点参数采样：按累计距离均匀取点，不跨无效点或记录首尾。
    static func waypoints(from track: [TrackPoint], limit: Int) -> [TrackPoint] {
        guard limit > 0 else { return [] }
        let valid = track.filter(isValid)
        guard valid.count > 2 else { return [] }
        let interior = Array(valid.dropFirst().dropLast())
        guard !interior.isEmpty else { return [] }
        if interior.count <= limit { return interior }

        var cumulative = [0.0]
        var total = 0.0
        for index in 1..<interior.count {
            total += distance(interior[index - 1], interior[index])
            cumulative.append(total)
        }
        guard total > 0 else { return Array(interior.prefix(limit)) }

        var result: [TrackPoint] = []
        var lastIndex = -1
        for step in 1...limit {
            let target = total * Double(step) / Double(limit + 1)
            var low = 0, high = interior.count - 1
            while low < high {
                let middle = (low + high) / 2
                if cumulative[middle] < target { low = middle + 1 } else { high = middle }
            }
            let index = max(lastIndex + 1, low)
            guard index < interior.count else { break }
            result.append(interior[index])
            lastIndex = index
        }
        return result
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
                if point.altitudeValid != false, point.altitude.isFinite { xml += String(format: "<ele>%.1f</ele>", locale: posix, point.altitude) }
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

/// GPS can arrive several seconds after measuring the location. Keep at most
/// 64 motion readings (~13 seconds at 5 Hz) in the same monotonic time base.
struct RideTrackLeanHistory {
    private struct Reading {
        let uptime: TimeInterval
        let lean: TrackLean
    }

    private let capacity = 64
    private var history: [Reading] = []
    private var next = 0

    mutating func record(magnitude: Double, signed: Double?, at uptime: TimeInterval) {
        guard uptime.isFinite else { return }
        if !history.isEmpty {
            let previous = history[(next + history.count - 1) % history.count].uptime
            if uptime < previous { return }
            if uptime - previous < 0.2 { return }
        }
        guard let lean = TrackLean.fromMotion(magnitude: magnitude, signed: signed, secondsApart: 0) else { return }
        let reading = Reading(uptime: uptime, lean: lean)
        if history.count < capacity { history.append(reading) }
        else { history[next] = reading }
        next = (next + 1) % capacity
    }

    func nearest(at locationUptime: TimeInterval) -> TrackLean? {
        guard locationUptime.isFinite, !history.isEmpty else { return nil }
        var distance = TimeInterval.infinity
        var lean: TrackLean?
        for offset in 1...history.count {
            let reading = history[(next + history.count - offset) % history.count]
            let elapsed = locationUptime - reading.uptime
            if elapsed > 1 { break }
            if elapsed < -0.5 { continue }
            if abs(elapsed) >= distance { break }
            distance = abs(elapsed)
            lean = reading.lean
        }
        return lean
    }

    mutating func reset() {
        history.removeAll(keepingCapacity: true)
        next = 0
    }
}

/// Bounded display-only grid. Keep the most pronounced lean per visible cell.
/// Does not thin or mutate the saved track.
struct RideLeanMapGrid {
    private struct Entry {
        let index: Int
        let lean: TrackLean
    }

    private let columns: Int
    private let rows: Int
    private var cells: [Int: Entry] = [:]

    init(width: Double, height: Double) {
        columns = Int(min(6, max(1, width / 104)))
        rows = Int(min(6, max(1, height / 80)))
    }

    mutating func add(index: Int, lean: TrackLean, x: Double, y: Double) {
        guard (0...1).contains(x), (0...1).contains(y) else { return }
        let key = min(rows - 1, Int(y * Double(rows))) * columns + min(columns - 1, Int(x * Double(columns)))
        if let previous = cells[key] {
            if previous.lean.degrees.magnitude > lean.degrees.magnitude { return }
            if previous.lean.degrees.magnitude == lean.degrees.magnitude,
               previous.lean.referenceOnly != true || lean.referenceOnly == true { return }
        }
        cells[key] = Entry(index: index, lean: lean)
    }

    var indices: [Int] { cells.values.map(\.index).sorted() }
}

/// 只累计同一段连续有效的海拔变化；不要把暂停、中断和丢失的海拔当成爬升或下降。
struct RideElevationTotals {
    private(set) var gain: Double
    private(set) var loss: Double?
    private var previous: Double?

    init(gain: Double = 0, loss: Double? = nil) {
        self.gain = gain
        self.loss = loss
    }

    mutating func observe(_ altitude: Double?) {
        guard let altitude, altitude.isFinite else { breakSegment(); return }
        if let previous {
            let change = altitude - previous
            if change.isFinite {
                gain += max(0, change)
                loss = (loss ?? 0) + max(0, -change)
            }
        }
        previous = altitude
    }

    mutating func breakSegment() { previous = nil }
}

extension RideRecord {
    /// 旧版没保存累计下降。可用连续的 GPS 轨迹海拔估算，不能用起终点海拔差代替。
    var descent: (meters: Double, estimated: Bool)? {
        if let elevationLoss, elevationLoss.isFinite, elevationLoss >= 0 {
            return (elevationLoss, elevationLossIsEstimated == true)
        }
        guard track.contains(where: { $0.altitudeValid == nil }) else { return nil }
        var totals = RideElevationTotals()
        for segment in RideRoute.segments(track) {
            totals.breakSegment()
            for point in segment { totals.observe(point.altitudeValid == false ? nil : point.altitude) }
        }
        guard let loss = totals.loss else { return nil }
        return (loss, true)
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
