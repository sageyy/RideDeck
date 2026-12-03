import Foundation
import CoreLocation

/// 骑行记录器：手机端独立运行，与 CarPlay 显示层无关。
/// 暂停期间停表、停止累计里程/爬升、不新增轨迹点；结束后汇总落库。
final class RideRecorder {
    static let shared = RideRecorder()

    private(set) var snapshot = RideSnapshot()

    private var vehicle: Vehicle?
    private var timer: Timer?
    private var lastTick: Date?
    private var samples: [RideSample] = []
    private var track: [TrackPoint] = []
    private var lastTrackPoint: TrackPoint?
    private var lastDistanceLocation: CLLocation?
    private var speedSeries: [Double] = []
    private var altitudeSeries: [Double] = []
    private var totalDistanceMeters = 0.0
    private var elevationGain = 0.0
    private var lastAltitude: Double?
    private var maxSpeed = 0.0
    private var maxLean = 0.0
    private var maxLeftLean = 0.0
    private var maxRightLean = 0.0
    private var gPeak = RideGPeak()
    private var maxAltitude = 0.0
    private var lastSampleAt: Date?
    private var lastTrackAt: Date?

    private init() {}

    /// App 启动时调用：传感器常驻，主页也能显示实时数据。
    func prepare() {
        LocationService.shared.requestAuthorization()
        LocationService.shared.onLocation = { [weak self] location in
            self?.accept(location: location)
        }
        LocationService.shared.onAuthorizationChanged = { [weak self] status in
            guard let self else { return }
            self.snapshot.locationDenied = status == .denied || status == .restricted
            self.publish()
        }
        TelemetryService.shared.onMotionUpdate = { [weak self] time, g in
            self?.acceptMotion(at: time, g: g)
        }
        LocationService.shared.start()
        TelemetryService.shared.start()
    }

    // MARK: 生命周期

    func start(vehicle: Vehicle) {
        reset()
        self.vehicle = vehicle
        TelemetryService.shared.captureFallbackReference()
        snapshot.isRecording = true
        snapshot.isPaused = false
        lastTick = Date()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.tick()
        }
        NotificationCenter.default.post(name: .rideStateChanged, object: nil)
        publish()
    }

    func pause() {
        guard snapshot.isRecording, !snapshot.isPaused else { return }
        snapshot.isPaused = true
        gPeak.endSegment()
        NotificationCenter.default.post(name: .rideStateChanged, object: nil)
        publish()
    }

    func resume() {
        guard snapshot.isRecording, snapshot.isPaused else { return }
        snapshot.isPaused = false
        lastTick = Date()
        NotificationCenter.default.post(name: .rideStateChanged, object: nil)
        publish()
    }

    /// 结束并保存；无有效轨迹也可保存（速度为 0 的短途记录）。
    @discardableResult
    func finish() -> RideRecord? {
        guard snapshot.isRecording else { return nil }
        stopTimer()
        let record = buildRecord()
        RideStore.shared.add(record: record)
        reset()
        NotificationCenter.default.post(name: .rideStateChanged, object: nil)
        publish()
        return record
    }

    func discard() {
        stopTimer()
        reset()
        NotificationCenter.default.post(name: .rideStateChanged, object: nil)
        publish()
    }

    var currentTrack: [TrackPoint] { track }

    // MARK: 采样

    private func acceptMotion(at time: TimeInterval, g: RideGReading?) {
        snapshot.lean = TelemetryService.shared.lean
        snapshot.gForce = g?.value ?? 0
        if snapshot.isRecording, !snapshot.isPaused, time.isFinite {
            // Do not turn stale GPS, standing still or positioning the phone into a ride peak.
            let moving = LocationService.shared.lastLocation.map {
                RideGPeak.isMoving(speed: $0.speed, speedAccuracy: $0.speedAccuracy,
                                   horizontalAccuracy: $0.horizontalAccuracy,
                                   locationAge: -$0.timestamp.timeIntervalSinceNow)
            } ?? false
            gPeak.observe(g, at: time, moving: moving)
        }
        publish()
    }

    private func accept(location: CLLocation) {
        guard location.horizontalAccuracy >= 0, CLLocationCoordinate2DIsValid(location.coordinate) else { return }
        let speed = max(0, location.speed * 3.6)
        snapshot.speed = speed
        // GPS 海拔是绝对值；气压计只做相对高度参考，不能覆盖成 0m。
        if location.verticalAccuracy >= 0 {
            snapshot.altitude = location.altitude
        }
        snapshot.lean = TelemetryService.shared.lean
        guard snapshot.isRecording, !snapshot.isPaused else { publish(); return }

        if let previous = lastDistanceLocation {
            totalDistanceMeters += max(0, location.distance(from: previous))
        }
        lastDistanceLocation = location
        if let lastAltitude, location.altitude > lastAltitude {
            elevationGain += location.altitude - lastAltitude
        }
        lastAltitude = location.altitude
        maxAltitude = max(maxAltitude, location.altitude)
        maxSpeed = max(maxSpeed, speed)
        snapshot.distance = totalDistanceMeters / 1000

        let now = Date()
        let enoughTime = lastTrackAt.map { now.timeIntervalSince($0) >= 2 } ?? true
        if enoughTime {
            let point = TrackPoint(latitude: location.coordinate.latitude,
                                   longitude: location.coordinate.longitude,
                                   altitude: location.altitude,
                                   speed: speed,
                                   timestamp: now)
            track.append(point)
            lastTrackPoint = point
            lastTrackAt = now
            NotificationCenter.default.post(name: .rideTrackPointAdded, object: point)
        }
        publish()
    }

    private func tick() {
        guard snapshot.isRecording, !snapshot.isPaused else { return }
        if let lastTick { snapshot.elapsed += Date().timeIntervalSince(lastTick) }
        lastTick = Date()

        let sample = RideSample(timestamp: Date(),
                                speed: snapshot.speed,
                                lean: snapshot.lean,
                                gForce: snapshot.gForce,
                                altitude: snapshot.altitude,
                                coordinate: lastTrackPoint)
        samples.append(sample)
        maxLean = max(maxLean, snapshot.lean)
        // 只有车辆在移动时才累计倾角统计，停车/推车不计入。
        if snapshot.speed >= 5, TelemetryService.shared.hasSignedLean {
            let signed = TelemetryService.shared.signedLean
            if signed >= 0 { maxRightLean = max(maxRightLean, signed) }
            else { maxLeftLean = max(maxLeftLean, abs(signed)) }
        }
        let now = Date()
        if lastSampleAt.map({ now.timeIntervalSince($0) >= 2 }) ?? true {
            speedSeries.append(snapshot.speed)
            altitudeSeries.append(snapshot.altitude)
            lastSampleAt = now
        }
        publish()
    }

    private func publish() {
        NotificationCenter.default.post(name: .rideSnapshotDidUpdate, object: snapshot)
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func reset() {
        vehicle = nil
        stopTimer()
        samples.removeAll()
        track.removeAll()
        speedSeries.removeAll()
        altitudeSeries.removeAll()
        lastTrackPoint = nil
        lastDistanceLocation = nil
        lastSampleAt = nil
        lastTrackAt = nil
        lastTick = nil
        lastAltitude = nil
        totalDistanceMeters = 0
        elevationGain = 0
        maxSpeed = 0
        maxLean = 0
        maxLeftLean = 0
        maxRightLean = 0
        gPeak = RideGPeak()
        maxAltitude = 0
        snapshot = RideSnapshot(speed: snapshot.speed,
                                lean: snapshot.lean,
                                gForce: snapshot.gForce,
                                altitude: snapshot.altitude,
                                distance: 0,
                                elapsed: 0,
                                isRecording: false,
                                isPaused: false,
                                locationDenied: snapshot.locationDenied)
    }

    private func buildRecord() -> RideRecord {
        let elapsed = max(1, snapshot.elapsed)
        return RideRecord(id: UUID(),
                          date: Date(),
                          vehicleID: vehicle?.id ?? UUID(),
                          vehicleName: vehicle?.name ?? "未指定车辆",
                          distance: snapshot.distance,
                          duration: elapsed,
                          averageSpeed: elapsed > 0 ? snapshot.distance / (elapsed / 3600) : 0,
                          maxSpeed: maxSpeed,
                          maxLean: maxLean,
                          maxLeftLean: maxLeftLean,
                          maxRightLean: maxRightLean,
                          maxG: gPeak.maximum,
                          maxAltitude: maxAltitude,
                          elevationGain: elevationGain,
                          speeds: speedSeries.isEmpty ? [snapshot.speed] : speedSeries,
                          altitudes: altitudeSeries.isEmpty ? [snapshot.altitude] : altitudeSeries,
                          track: track)
    }
}
