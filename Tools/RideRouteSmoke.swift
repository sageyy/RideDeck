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
        print("骑行草稿、海拔变化、停留、GPX 隐私与分车手账测试通过")
    }
}
