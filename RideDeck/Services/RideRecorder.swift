import Foundation
import CoreLocation

extension Notification.Name {
    static let rideMarkerAdded = Notification.Name("RideDeckRideMarkerAdded")
}

/// 骑行记录器：手机端独立运行，与 CarPlay 显示层无关。
/// 暂停期间停表、停止累计里程/爬升、不新增轨迹点；结束后汇总落库。
final class RideRecorder {
    static let shared = RideRecorder()

    private(set) var snapshot = RideSnapshot()
    private let snapshotLock = NSLock()
    private var publishedSnapshot = RideSnapshot()
    private var readoutCadence = RideReadoutCadence()

    private var vehicle: Vehicle?
    private var timer: Timer?
    private var lastTick: Date?
    private var rideID = UUID()
    private var startedAt = Date()
    private var markers: [RideMarker] = []
    private var lastCheckpoint: Date?
    private var needsNewSegment = true
    private let draftFile = RideDraftFile.local
    private(set) var pendingDraft: RideRecord?
    private var track: [TrackPoint] = []
    private var lastDistanceLocation: CLLocation?
    private var speedSeries: [Double] = []
    private var altitudeSeries: [Double] = []
    private var totalDistanceMeters = 0.0
    private var elevation = RideElevationTotals()
    private var elevationLossIsEstimated = false
    private var maxSpeed = 0.0
    private var leanPeaks = RideLeanPeaks()
    private var gPeak = RideGPeak()
    private var maxAltitude = 0.0
    private var lastSampleAt: Date?
    private var lastTrackAt: Date?
    private var trackLeanHistory = RideTrackLeanHistory()
    private var leanRecordThreshold = SettingsStore.shared.leanRecordThreshold

    /// 投屏/浏览器叠加层读取的线程安全快照，发布频率与 HUD 一致。
    var displaySnapshot: RideSnapshot {
        snapshotLock.lock()
        defer { snapshotLock.unlock() }
        return publishedSnapshot
    }

    /// 当前正在记录或等待恢复的草稿 ID；列表与详情据此禁止删除进行中的骑行。
    var currentRideID: UUID? {
        guard snapshot.isRecording || pendingDraft != nil else { return nil }
        return snapshot.isRecording ? rideID : pendingDraft?.id
    }

    /// 只有出现可测速度或位移才视为有效骑行，空按开始/结束不生成记录。
    var hasMeaningfulActivity: Bool {
        snapshot.distance >= 0.02 || maxSpeed >= 1
    }

    private init() {}

    /// App 启动时调用：传感器常驻，主页也能显示实时数据。
    func prepare() {
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(settingsChanged),
                                               name: .rideDeckSettingsChanged,
                                               object: nil)
        leanRecordThreshold = SettingsStore.shared.leanRecordThreshold
        if let draft = draftFile.load() {
            if RideStore.shared.containsRecord(draft.id) { removeCommittedDraft() }
            else { pendingDraft = draft }
        }
        LocationService.shared.requestAuthorization()
        LocationService.shared.onLocation = { [weak self] location in
            self?.accept(location: location)
        }
        LocationService.shared.onAuthorizationChanged = { [weak self] status in
            guard let self else { return }
            self.snapshot.locationDenied = status == .denied || status == .restricted
            self.publish(immediately: true)
        }
        TelemetryService.shared.onMotionUpdate = { [weak self] time, g, lean in
            self?.acceptMotion(at: time, g: g, lean: lean)
        }
        LocationService.shared.start()
        TelemetryService.shared.start()
    }

    @objc private func settingsChanged() {
        leanRecordThreshold = SettingsStore.shared.leanRecordThreshold
    }

    // MARK: 生命周期

    @discardableResult
    func start(vehicle: Vehicle, leanChoice: RideLeanChoice) -> Bool {
        guard pendingDraft == nil, !snapshot.isRecording else { return false }
        reset()
        self.vehicle = vehicle
        rideID = UUID()
        startedAt = Date()
        TelemetryService.shared.beginRide(using: leanChoice)
        beginRecording()
        return true
    }

    private func beginRecording() {
        snapshot.isRecording = true
        snapshot.isPaused = false
        lastTick = Date()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        checkpoint()
        publishState()
    }

    func pause() {
        guard snapshot.isRecording, !snapshot.isPaused else { return }
        advanceClock(Date())
        snapshot.isPaused = true
        trackLeanHistory.reset()
        gPeak.endSegment()
        breakTrack()
        checkpoint()
        publishState()
    }

    func resume() {
        guard snapshot.isRecording, snapshot.isPaused else { return }
        snapshot.isPaused = false
        lastTick = Date()
        breakTrack()
        checkpoint()
        publishState()
    }

    /// 保存成功才删除草稿。失败时保留正在记录的数据和定期备份。
    @discardableResult
    func finish() -> RideRecord? {
        guard snapshot.isRecording else { return nil }
        if !snapshot.isPaused { advanceClock(Date()) }
        let record = buildRecord()
        guard RideStore.shared.save(record: record) else { checkpoint(); return nil }
        removeCommittedDraft()
        endLeanSession()
        reset()
        publishState()
        return record
    }

    @discardableResult
    func discard() -> Bool {
        do { try draftFile.remove() } catch { return false }
        pendingDraft = nil
        if snapshot.isRecording { endLeanSession() }
        reset()
        publishState()
        return true
    }

    func resumeDraft() -> Bool {
        guard !snapshot.isRecording, let draft = pendingDraft else { return false }
        reset()
        rideID = draft.id
        startedAt = draft.date
        if let profile = VehicleStore.shared.vehicles.first(where: { $0.id == draft.vehicleID }) {
            VehicleStore.shared.select(profile)
            vehicle = profile
            vehicle?.name = draft.vehicleName
        } else {
            vehicle = Vehicle(id: draft.vehicleID, name: draft.vehicleName, category: .sport)
        }
        track = draft.track
        markers = draft.markers ?? []
        totalDistanceMeters = draft.distance * 1000
        snapshot.distance = draft.distance
        snapshot.elapsed = draft.duration
        speedSeries = draft.speeds
        altitudeSeries = draft.altitudes
        let descent = draft.descent
        elevation = RideElevationTotals(gain: draft.elevationGain, loss: descent?.meters)
        elevationLossIsEstimated = descent?.estimated == true
        maxSpeed = draft.maxSpeed
        leanPeaks = RideLeanPeaks(maximum: draft.maxLean, left: draft.maxLeftLean, right: draft.maxRightLean)
        gPeak = RideGPeak(maximum: draft.maxG)
        maxAltitude = draft.maxAltitude
        // Learned transforms intentionally do not survive a process restart.
        let preset = LeanMountPreferences().mount(for: draft.vehicleID)
        TelemetryService.shared.beginRide(using: .preset(preset), useRecentFallback: false)
        pendingDraft = nil
        beginRecording()
        return true
    }

    private func endLeanSession() {
        let preset = LeanMountPreferences().mount(for: VehicleStore.shared.selectedVehicle.id)
        TelemetryService.shared.endRide(restoring: preset)
    }

    func saveDraft() -> Bool {
        guard !snapshot.isRecording, let draft = pendingDraft, RideStore.shared.save(record: draft) else { return false }
        pendingDraft = nil
        removeCommittedDraft()
        return true
    }

    func checkpoint(at now: Date = Date()) {
        guard snapshot.isRecording else { return }
        if !snapshot.isPaused { advanceClock(now) }
        lastCheckpoint = now
        do { try draftFile.write(buildRecord()) }
        catch { NSLog("RideDeck 骑行草稿写入失败: \(error)") }
    }

    private func removeCommittedDraft() {
        do { try draftFile.remove() }
        catch { NSLog("RideDeck 骑行草稿清理失败: \(error)") }
    }

    @discardableResult
    func markLocation(now: Date = Date()) -> Bool {
        guard snapshot.isRecording else { return false }
        guard let location = LocationService.shared.lastLocation,
              (-1...12).contains(now.timeIntervalSince(location.timestamp)),
              (0...60).contains(location.horizontalAccuracy),
              CLLocationCoordinate2DIsValid(location.coordinate) else {
            NotificationCenter.default.post(name: .rideMarkerAdded, object: false)
            return false
        }
        let point = TrackPoint(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude,
                               altitude: location.altitude.isFinite ? location.altitude : 0,
                               speed: max(0, location.speed * 3.6), timestamp: now)
        markers.append(RideMarker(point: point))
        checkpoint(at: now)
        NotificationCenter.default.post(name: .rideMarkerAdded, object: true)
        return true
    }

    var currentTrack: [TrackPoint] { track }

    // MARK: 采样

    private func acceptMotion(at time: TimeInterval, g: RideGReading?, lean: RideLeanReading?) {
        snapshot.lean = TelemetryService.shared.lean
        snapshot.signedLean = TelemetryService.shared.signedLean
        snapshot.hasSignedLean = TelemetryService.shared.hasSignedLean
        snapshot.gForce = g?.value ?? 0
        snapshot.lateralG = TelemetryService.shared.lateralG
        snapshot.longitudinalG = TelemetryService.shared.longitudinalG
        snapshot.hasDirectionalG = TelemetryService.shared.hasDirectionalG
        if snapshot.isRecording, !snapshot.isPaused, time.isFinite {
            let recordsLean = lean.map {
                RideLeanRecordingPolicy.includes(magnitude: $0.magnitude, threshold: leanRecordThreshold)
            } ?? false
            if let lean, recordsLean {
                trackLeanHistory.record(magnitude: lean.magnitude, signed: lean.signed, at: time)
            }
            // Do not turn stale GPS, standing still or positioning the phone into a ride peak.
            let location = LocationService.shared.lastLocation
            let age = location.map { -$0.timestamp.timeIntervalSinceNow } ?? .infinity
            let gMoving = location.map {
                RideGPeak.isMoving(speed: $0.speed, speedAccuracy: $0.speedAccuracy,
                                   horizontalAccuracy: $0.horizontalAccuracy, locationAge: age)
            } ?? false
            gPeak.observe(g, at: time, moving: gMoving)
            // 每个有效传感器样本都参与峰值统计，避免一秒计时器错过单侧的短弯。
            let leanMoving = location.map {
                RideLeanPeaks.isMoving(speed: $0.speed, accuracy: $0.horizontalAccuracy, age: age)
            } ?? false
            if recordsLean { leanPeaks.observe(lean, moving: leanMoving) }
        }
        publish()
    }

    private func accept(location: CLLocation) {
        guard location.horizontalAccuracy >= 0, CLLocationCoordinate2DIsValid(location.coordinate) else { return }
        let speed = max(0, location.speed * 3.6)
        snapshot.speed = speed
        // 海拔、爬升和下降仍使用原有的有效 GPS 高度。
        let altitudeValid = location.verticalAccuracy >= 0 && location.altitude.isFinite
        if altitudeValid { snapshot.altitude = location.altitude }
        snapshot.lean = TelemetryService.shared.lean
        snapshot.signedLean = TelemetryService.shared.signedLean
        snapshot.hasSignedLean = TelemetryService.shared.hasSignedLean
        guard snapshot.isRecording, !snapshot.isPaused else { publish(); return }

        let now = Date()
        guard CLLocationCoordinate2DIsValid(location.coordinate), (0...65).contains(location.horizontalAccuracy),
              (-1...12).contains(now.timeIntervalSince(location.timestamp)) else { publish(); return }
        if let previous = lastDistanceLocation {
            let gap = location.timestamp.timeIntervalSince(previous.timestamp)
            guard gap > 0 else { publish(); return }
            if gap > RideRoute.gapSeconds { breakTrack() }
            else { totalDistanceMeters += max(0, location.distance(from: previous)) }
        }
        lastDistanceLocation = location
        elevation.observe(altitudeValid ? location.altitude : nil)
        if altitudeValid { maxAltitude = max(maxAltitude, location.altitude) }
        maxSpeed = max(maxSpeed, speed)
        snapshot.distance = totalDistanceMeters / 1000

        let enoughTime = lastTrackAt.map { location.timestamp.timeIntervalSince($0) >= 2 } ?? true
        if enoughTime {
            // CLLocation uses wall-clock time; Core Motion timestamps use device uptime.
            let locationUptime = ProcessInfo.processInfo.systemUptime - now.timeIntervalSince(location.timestamp)
            let lean = trackLeanHistory.nearest(at: locationUptime)
            let point = TrackPoint(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude,
                                   altitude: altitudeValid ? location.altitude : 0, speed: speed, timestamp: location.timestamp,
                                   segmentStart: needsNewSegment ? true : nil, altitudeValid: altitudeValid, lean: lean)
            track.append(point)
            needsNewSegment = false
            lastTrackAt = location.timestamp
            NotificationCenter.default.post(name: .rideTrackPointAdded, object: point)
        }
        publish()
    }

    private func tick() {
        guard snapshot.isRecording, !snapshot.isPaused else { return }
        let now = Date()
        advanceClock(now)
        if lastSampleAt.map({ now.timeIntervalSince($0) >= 2 }) ?? true {
            speedSeries.append(snapshot.speed)
            altitudeSeries.append(snapshot.altitude)
            lastSampleAt = now
        }
        if lastCheckpoint.map({ now.timeIntervalSince($0) >= 10 }) ?? true { checkpoint(at: now) }
        publish()
    }

    private func advanceClock(_ now: Date) {
        if let lastTick { snapshot.elapsed += max(0, now.timeIntervalSince(lastTick)) }
        lastTick = now
    }

    private func breakTrack() {
        lastTrackAt = nil
        lastDistanceLocation = nil
        elevation.breakSegment()
        needsNewSegment = true
    }

    private func publishState() {
        NotificationCenter.default.post(name: .rideStateChanged, object: nil)
        publish(immediately: true)
    }

    private func publish(immediately: Bool = false) {
        guard readoutCadence.shouldPublish(at: ProcessInfo.processInfo.systemUptime, immediately: immediately) else { return }
        // 只用于仪表展示：未记录行程时最高车速不会累计，避免面板始终显示 0。
        snapshot.maxSpeed = max(maxSpeed, snapshot.speed)
        snapshotLock.lock()
        publishedSnapshot = snapshot
        snapshotLock.unlock()
        NotificationCenter.default.post(name: .rideSnapshotDidUpdate, object: snapshot)
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func reset() {
        vehicle = nil
        stopTimer()
        markers.removeAll()
        lastCheckpoint = nil
        track.removeAll()
        speedSeries.removeAll()
        altitudeSeries.removeAll()
        breakTrack()
        lastSampleAt = nil
        lastTick = nil
        totalDistanceMeters = 0
        elevation = RideElevationTotals()
        elevationLossIsEstimated = false
        maxSpeed = 0
        leanPeaks = RideLeanPeaks()
        trackLeanHistory.reset()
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
        let elapsed = max(0, snapshot.elapsed)
        return RideRecord(id: rideID,
                          date: startedAt,
                          vehicleID: vehicle?.id ?? UUID(),
                          vehicleName: vehicle?.name ?? "未指定车辆",
                          distance: snapshot.distance,
                          duration: elapsed,
                          averageSpeed: elapsed > 0 ? snapshot.distance / (elapsed / 3600) : 0,
                          maxSpeed: maxSpeed,
                          maxLean: leanPeaks.maximum,
                          maxLeftLean: leanPeaks.left,
                          maxRightLean: leanPeaks.right,
                          maxG: gPeak.maximum,
                          maxAltitude: maxAltitude,
                          elevationGain: elevation.gain,
                          speeds: speedSeries.isEmpty ? [snapshot.speed] : speedSeries,
                          altitudes: altitudeSeries.isEmpty ? [snapshot.altitude] : altitudeSeries,
                          track: track,
                          markers: markers.isEmpty ? nil : markers,
                          elevationLoss: elevation.loss,
                          elevationLossIsEstimated: elevationLossIsEstimated ? true : nil)
    }
}
