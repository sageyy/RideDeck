import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

@main
struct RideRouteSmoke {
    static func main() throws {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        func point(_ longitude: Double, _ time: TimeInterval, split: Bool? = nil, speed: Double = 20) -> TrackPoint {
            TrackPoint(latitude: 30, longitude: longitude, altitude: 850, speed: speed,
                       timestamp: now.addingTimeInterval(time), segmentStart: split)
        }
        let track = [point(120, 0), point(120.01, 2), point(120.02, 4), point(120.03, 8, split: true),
                     point(120.04, 10), point(120, 12), point(120.05, 50), point(120.06, 52), point(120.07, 54)]
        let full = RideRoute.segments(track)
        precondition(full.map(\.count) == [3, 3, 3])
        let masked = RideRoute.segments(track, maskingEnds: true)
        precondition(masked.map(\.count) == [2, 2, 2], "首尾和再次途经起点的数据都应隐藏")
        precondition(masked.flatMap { $0 }.allSatisfy { $0.longitude != 120 && $0.longitude != 120.07 })
        let xml = RideRoute.gpx(masked)!
        precondition(XMLParser(data: xml).parse(), "GPX 应是合法 XML")
        let text = String(decoding: xml, as: UTF8.self)
        precondition(text.components(separatedBy: "<trkseg>").count == 4 && !text.contains("<time>"))
        precondition(RideRoute.gpx(RideRoute.segments(Array(track.prefix(2)), maskingEnds: true)) == nil)
        precondition(RideRoute.distance(point(179.999, 0), point(-179.999, 0)) < 300)
        let sampledTrack = stride(from: 0, through: 10, by: 1).map { point(120 + 0.01 * Double($0), Double($0)) }
        let sampled = RideRoute.waypoints(from: sampledTrack, limit: 3)
        precondition(sampled.count == 3, "外部地图途经点应按上限采样")
        precondition(abs(sampled[0].longitude - 120.03) < 0.000001 &&
                     abs(sampled[1].longitude - 120.05) < 0.000001 &&
                     abs(sampled[2].longitude - 120.07) < 0.000001,
                     "途经点应按累计距离均匀分布且不含首尾")
        precondition(RideRoute.waypoints(from: Array(track.prefix(4)), limit: 8).count == 2)
        precondition(RideRoute.waypoints(from: [], limit: 3).isEmpty)
        let beijing = RideRoute.gcj02(latitude: 39.9042, longitude: 116.4074)
        precondition(abs(beijing.latitude - 39.9056) < 0.0005 && abs(beijing.longitude - 116.4136) < 0.0005,
                     "国内地图显示需要 WGS84 转 GCJ-02")
        let overseas = RideRoute.gcj02(latitude: 35.6895, longitude: 139.6917)
        precondition(overseas.latitude == 35.6895 && overseas.longitude == 139.6917,
                     "境外坐标不做纠偏")
        let stationary = stride(from: 0, through: 72, by: 2).map { point(120, Double($0), speed: 0) }
        let stops = RideRoute.stops(in: RideRoute.segments(stationary))
        precondition(stops.first?.duration == 72)
        precondition(RideRoute.stops(in: RideRoute.segments([point(120, 0, speed: 0), point(120, 120, speed: 0)])).isEmpty)

        var record = RideRecord(id: UUID(), date: now, vehicleID: UUID(), vehicleName: "车辆 A", distance: 12, duration: 100,
                                averageSpeed: 10, maxSpeed: 30, maxLean: 10, maxLeftLean: 5, maxRightLean: 10,
                                maxG: 0.4, maxAltitude: 850, elevationGain: 0, speeds: [], altitudes: [], track: track)
        let oldData = try JSONEncoder().encode(record)
        let old = try JSONDecoder().decode(RideRecord.self, from: oldData)
        precondition(old.markers == nil && old.track[0].segmentStart == nil)
        precondition(old.elevationLoss == nil && old.track[0].altitudeValid == nil)
        precondition(old.track.allSatisfy { $0.lean == nil }, "旧版不应被补填倾角")
        checkLeanMap()
        checkDelayedGPSLean()
        var totals = RideElevationTotals()
        totals.observe(120); totals.observe(140); totals.observe(130)
        totals.breakSegment()
        totals.observe(850); totals.observe(840)
        totals.observe(nil); totals.observe(800)
        precondition(totals.gain == 20 && totals.loss == 20, "累计爬升和下降不能跨段或使用无效海拔")
        var heights = track
        heights[0].altitude = 130
        heights[1].altitude = 120
        heights[2].altitude = 0
        heights[2].altitudeValid = false
        heights[3].altitude = 480
        heights[4].altitude = 470
        heights[5].altitude = 500
        heights[0].lean = TrackLean(degrees: -24)
        heights[1].lean = TrackLean(degrees: 10, referenceOnly: true)
        record.track = heights
        precondition(record.descent?.meters == 20 && record.descent?.estimated == true, "旧记录只能由有效的连续轨迹估算下降")
        record.elevationLoss = 45
        precondition(record.descent?.meters == 45 && record.descent?.estimated == false)
        record.elevationLossIsEstimated = true
        precondition(record.descent?.estimated == true, "从旧版草稿继续时不能丢失估算标记")
        record.elevationLossIsEstimated = nil
        record.markers = [RideMarker(point: track[2])]
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let draft = RideDraftFile(url: directory.appendingPathComponent("draft.json"))
        try draft.write(record)
        precondition(draft.load() == record)
        precondition(draft.load()?.track[0].lean?.mapLabel == "左 24°")
        precondition(draft.load()?.track[1].lean?.mapLabel == "参考 10°")
        record.distance = 13
        try draft.write(record)
        precondition(draft.load() == record, "草稿更新后必须沿用同一条记录 ID")
        try draft.remove()
        precondition(draft.load() == nil)

        let suite = "ridedeck.route-smoke.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let care = VehicleCareStore(defaults: defaults)
        let a = record.vehicleID, b = UUID()
        let log = VehicleCareLog(oilIntervalKm: 1000, entries: [
            VehicleCareEntry(kind: .fuel, odometer: 1400, amount: 7, fullTank: true),
            VehicleCareEntry(kind: .fuel, odometer: 1200, amount: 3),
            VehicleCareEntry(kind: .fuel, odometer: 1000, amount: 8, fullTank: true),
            VehicleCareEntry(kind: .oil, odometer: 1000, amount: nil)
        ])
        precondition(care.save(log, for: a))
        precondition(care.load(a).oilRemainingKm == 600)
        precondition(care.load(a).recentFuelConsumption == 2.5)
        precondition(care.load(b).latestOdometer == nil)
        print("骑行草稿、海拔变化、停留、GPX 隐私、途经点采样、显示坐标纠偏与分车手账测试通过")
    }

    private static func checkDelayedGPSLean() {
        var history = RideTrackLeanHistory()
        history.record(magnitude: 24, signed: -24, at: 100)
        history.record(magnitude: 30, signed: 30, at: 100.4)
        history.record(magnitude: 10, signed: nil, at: 104)
        precondition(history.nearest(at: 100.05)?.mapLabel == "左 24°", "延迟回调应匹配旧定位时刻，而非最新倾角")
        precondition(history.nearest(at: 100.38)?.mapLabel == "右 30°")
        precondition(history.nearest(at: 103.8)?.mapLabel == "参考 10°")
        precondition(history.nearest(at: 102) == nil && history.nearest(at: 106) == nil)
        history.reset()
        precondition(history.nearest(at: 104) == nil, "暂停或新骑行不得使用之前的倾角")
        for i in 0..<120 { history.record(magnitude: Double(i % 60), signed: nil, at: Double(i) * 0.25) }
        precondition(history.nearest(at: 2) == nil, "历史有容量上限")
        precondition(history.nearest(at: 28)?.degrees == 52, "环形缓冲区覆盖后仍能找到准确时刻")
        precondition(history.nearest(at: 29.75)?.degrees == 59)
    }

    private static func checkLeanMap() {
        let left = TrackLean.fromMotion(magnitude: 32, signed: -32.2, secondsApart: -0.1)
        let right = TrackLean.fromMotion(magnitude: 15, signed: 15.4, secondsApart: 0)
        let reference = TrackLean.fromMotion(magnitude: 15, signed: nil, secondsApart: 0)
        precondition(left?.mapLabel == "左 32°" && right?.mapLabel == "右 15°" && reference?.mapLabel == "参考 15°")
        precondition(TrackLean.fromMotion(magnitude: 12, signed: nil, secondsApart: 2) == nil)
        precondition(TrackLean.fromMotion(magnitude: 12, signed: nil, secondsApart: -2) == nil)
        precondition(TrackLean.fromMotion(magnitude: .nan, signed: nil, secondsApart: 0) == nil)
        precondition(TrackLean.fromMotion(magnitude: 0, signed: 0, secondsApart: 0)?.mapLabel == "0°")
        var grid = RideLeanMapGrid(width: 416, height: 320)
        grid.add(index: 1, lean: reference!, x: 0.1, y: 0.1)
        grid.add(index: 2, lean: right!, x: 0.1, y: 0.1)
        grid.add(index: 3, lean: left!, x: 0.92, y: 0.99)
        grid.add(index: 4, lean: left!, x: 0.1, y: 1.01)
        precondition(grid.indices == [2, 3], "去除屏外和同格较弱标签；同值优先显示已校准读数")
        for i in 0...1000 {
            grid.add(index: i + 5, lean: left!, x: Double(i % 37) / 36, y: Double(i % 23) / 22)
        }
        precondition(grid.indices.count <= 16, "长路线只显示固定数量的标签")
    }

}
