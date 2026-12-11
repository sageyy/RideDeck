import CoreMotion
import CoreLocation

extension Notification.Name {
    static let leanCalibrationStatusChanged = Notification.Name("RideDeckLeanCalibrationStatusChanged")
}

/// CoreMotion runs on a single queue. Calibration callbacks and published angles run on main.
final class TelemetryService {
    static let shared = TelemetryService()
    private let motion = CMMotionManager()
    private let queue = OperationQueue()
    private let sampling = DispatchQueue(label: "RideDeck.telemetry", qos: .userInitiated)
    private var running = false
    private var leanEpoch: UInt64 = 0 // main
    private var samplingLeanEpoch: UInt64 = 0 // sampling

    private(set) var lean = 0.0
    private(set) var signedLean = 0.0
    private(set) var hasSignedLean = false
    private(set) var hasLeanReading = false
    /// 横向 G：正值向右；纵向 G：正值加速、负值制动。仅在已知车头方向时有效。
    private(set) var lateralG = 0.0
    private(set) var longitudinalG = 0.0
    private(set) var hasDirectionalG = false
    var onMotionUpdate: ((TimeInterval, RideGReading?, RideLeanReading?) -> Void)?

    // The request and its presentation live on main. The capture and the active
    // ride reference live on the same serial queue as CoreMotion.
    private struct CalibrationRequest {
        let id: UUID
        let onUpdate: (LeanCalibrationCapture.Update) -> Void
    }
    private var calibrationRequest: CalibrationRequest?
    private var calibrationDeadline: DispatchWorkItem?
    private(set) var calibrationStatus: LeanCalibrationStatus?

    private struct Capture {
        let id: UUID
        var engine = LeanCalibrationCapture()
        var lastStatus = LeanCalibrationCapture.initialStatus
    }
    private var capture: Capture?
    private var passiveCapture = StableLeanPose(duration: 1.2)
    private var leanBasis = RideLeanReferenceState()
    private var fallbackReference: LeanVector?
    private var lastStablePose: (gravity: LeanVector, time: TimeInterval)?
    private var lastMotionTime: TimeInterval = 0
    private var leanFilter = RideLeanFilter()
    private var rideG = RideGFilter()

    private init() {
        queue.maxConcurrentOperationCount = 1
        queue.underlyingQueue = sampling
    }

    func start() {
        guard !running else { return }
        running = true
        if motion.isDeviceMotionAvailable {
            motion.deviceMotionUpdateInterval = 1.0 / 30.0
            motion.startDeviceMotionUpdates(to: queue) { [weak self] motion, error in
                guard let self else { return }
                guard let motion else {
                    if error != nil { self.failCapture() }
                    return
                }
                let time = motion.timestamp
                let gravity = LeanVector(x: motion.gravity.x, y: motion.gravity.y, z: motion.gravity.z)
                let spin = LeanVector(x: motion.rotationRate.x, y: motion.rotationRate.y, z: motion.rotationRate.z)
                let acceleration = LeanVector(x: motion.userAcceleration.x, y: motion.userAcceleration.y,
                                              z: motion.userAcceleration.z)
                let g = self.rideG.sample(acceleration: acceleration, gravity: gravity, rotationRate: spin, at: time)
                let spinMagnitude = spin.length
                let accelerationMagnitude = acceleration.length
                self.handleCalibration(gravity, spin: spinMagnitude, acceleration: accelerationMagnitude, at: time)
                guard time.isFinite, (0.5...1.5).contains(gravity.length) else {
                    DispatchQueue.main.async { self.onMotionUpdate?(time, nil, nil) }
                    return
                }
                let still = spinMagnitude <= 0.18 && accelerationMagnitude < 0.15
                self.lastMotionTime = motion.timestamp
                let passive = self.passiveCapture.sample(gravity, still: still, at: motion.timestamp)
                if let pose = passive.pose {
                    self.lastStablePose = (pose, motion.timestamp)
                    if self.fallbackReference == nil { self.fallbackReference = pose }
                }
                let forward = self.leanBasis.forwardAxis
                let hasAxes = forward != nil
                let raw = hasAxes ? self.leanBasis.signedAngle(to: gravity)
                    : self.fallbackReference.map { $0.angle(to: gravity) }
                let reading = self.leanFilter.sample(raw, signed: hasAxes, at: time)
                let directional = self.directionalG(reading: g, gravity: gravity, forward: forward)
                let epoch = self.samplingLeanEpoch
                DispatchQueue.main.async {
                    // A pose measured before a ride/reference change must not seed
                    // the new ride's lean peaks. Total G keeps its original cadence.
                    guard epoch == self.leanEpoch else {
                        self.onMotionUpdate?(time, g, nil)
                        return
                    }
                    self.lean = reading?.magnitude ?? 0
                    self.signedLean = reading?.signed ?? 0
                    self.hasSignedLean = reading?.signed != nil
                    self.hasLeanReading = reading != nil
                    if let directional {
                        self.lateralG = directional.lateral
                        self.longitudinalG = directional.longitudinal
                        self.hasDirectionalG = true
                    } else if !hasAxes {
                        self.hasDirectionalG = false
                    }
                    self.onMotionUpdate?(time, g, reading)
                }
            }
        }
    }

    /// Standard mounts have an immediate signed reference; do not take a stationary sample.
    func applyLeanMount(_ mount: LeanMountPreset?) {
        cancelLeanCalibration()
        changeLeanBasis { service in
            service.leanBasis.updatePreset(mount)
            service.fallbackReference = nil
            service.lastStablePose = nil
            service.passiveCapture.reset()
        }
    }

    /// Invoked by the recorder only after it accepts a new session. Sampling a
    /// smart reference in the setup dialog alone cannot change live telemetry.
    func beginRide(using choice: RideLeanChoice, useRecentFallback: Bool = true) {
        cancelLeanCalibration()
        changeLeanBasis { service in
            service.leanBasis.beginRide(using: choice)
            if useRecentFallback, service.leanBasis.forwardAxis == nil, let stable = service.lastStablePose,
               service.lastMotionTime - stable.time < 2 {
                service.fallbackReference = stable.gravity
            }
        }
    }

    func endRide(restoring mount: LeanMountPreset?) {
        changeLeanBasis { $0.leanBasis.endRide(restoring: mount) }
    }

    private func changeLeanBasis(_ update: @escaping @Sendable (TelemetryService) -> Void) {
        leanEpoch &+= 1
        let epoch = leanEpoch
        lean = 0; signedLean = 0; hasSignedLean = false; hasLeanReading = false
        lateralG = 0; longitudinalG = 0; hasDirectionalG = false
        sampling.async { [weak self] in
            guard let self else { return }
            update(self)
            self.leanFilter.reset()
            self.samplingLeanEpoch = epoch
        }
    }

    func beginLeanCalibration(id: UUID, onUpdate: @escaping (LeanCalibrationCapture.Update) -> Void) {
        guard !RideRecorder.shared.snapshot.isRecording else { return }
        cancelLeanCalibration()
        calibrationRequest = CalibrationRequest(id: id, onUpdate: onUpdate)
        guard motion.isDeviceMotionAvailable else {
            deliver(.init(status: .init(phase: .failed)), id: id)
            return
        }
        sampling.async { [weak self] in self?.capture = Capture(id: id) }
        // A single watchdog also covers a motion source that stops delivering entirely.
        let deadline = DispatchWorkItem { [weak self] in
            guard let self, self.calibrationRequest?.id == id else { return }
            self.sampling.async { [weak self] in
                if self?.capture?.id == id { self?.failCapture() }
            }
        }
        calibrationDeadline = deadline
        DispatchQueue.main.asyncAfter(deadline: .now() + LeanCalibrationCapture.deadline, execute: deadline)
        deliver(.init(status: LeanCalibrationCapture.initialStatus), id: id)
        start()
    }

    func cancelLeanCalibration(id: UUID? = nil) {
        guard let current = calibrationRequest?.id, id == nil || id == current else { return }
        calibrationRequest = nil
        calibrationDeadline?.cancel()
        calibrationDeadline = nil
        sampling.async { [weak self] in
            if self?.capture?.id == current { self?.capture = nil }
        }
        publishCalibration(nil)
    }

    /// Project filtered acceleration onto the trained axes, without altering total G.
    private func directionalG(reading: RideGReading?, gravity: LeanVector,
                              forward: LeanVector?) -> (lateral: Double, longitudinal: Double)? {
        guard let reading, let horizontal = reading.horizontal, let forward else { return nil }
        let right = gravity.normalized().cross(forward)
        guard right.length > 0.5 else { return nil }
        return (horizontal.dot(right.normalized()), horizontal.dot(forward))
    }

    private func handleCalibration(_ gravity: LeanVector, spin: Double, acceleration: Double, at time: TimeInterval) {
        guard let id = capture?.id,
              let update = capture?.engine.sample(gravity, spin: spin, acceleration: acceleration, at: time),
              update.status != capture?.lastStatus else { return }
        if update.status.phase.isTerminal { capture = nil }
        else { capture?.lastStatus = update.status }
        emit(update, id: id)
    }

    private func failCapture() {
        guard let id = capture?.id else { return }
        capture = nil
        emit(.init(status: .init(phase: .failed)), id: id)
    }

    private func emit(_ update: LeanCalibrationCapture.Update, id: UUID) {
        DispatchQueue.main.async { [weak self] in self?.deliver(update, id: id) }
    }

    private func deliver(_ update: LeanCalibrationCapture.Update, id: UUID) {
        guard let request = calibrationRequest, request.id == id else { return }
        if update.status.phase.isTerminal {
            calibrationDeadline?.cancel()
            calibrationDeadline = nil
        }
        publishCalibration(update.status)
        request.onUpdate(update)
    }

    private func publishCalibration(_ status: LeanCalibrationStatus?) {
        guard calibrationStatus != status else { return }
        calibrationStatus = status
        NotificationCenter.default.post(name: .leanCalibrationStatusChanged, object: status)
    }
}

extension Notification.Name {
    static let rideLocationChanged = Notification.Name("RideDeckRideLocationChanged")
}

/// CoreLocation：速度、里程、海拔、航向与轨迹点。
final class LocationService: NSObject, CLLocationManagerDelegate {
    static let shared = LocationService()

    private let manager = CLLocationManager()
    private(set) var lastLocation: CLLocation?
    var onLocation: ((CLLocation) -> Void)?
    var onAuthorizationChanged: ((CLAuthorizationStatus) -> Void)?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.distanceFilter = 3
        manager.allowsBackgroundLocationUpdates = true
        manager.pausesLocationUpdatesAutomatically = false
    }

    var isDenied: Bool {
        let status = manager.authorizationStatus
        return status == .denied || status == .restricted
    }

    /// 天气可以用系统最近一次定位，不必等新的骑行定位回调；不会用于计算轨迹或速度。
    var weatherLocation: CLLocation? {
        guard manager.authorizationStatus == .authorizedWhenInUse || manager.authorizationStatus == .authorizedAlways else { return nil }
        return lastLocation ?? manager.location
    }

    func requestAuthorization() {
        manager.requestWhenInUseAuthorization()
    }

    func setBackgroundRecordingEnabled(_ enabled: Bool) {
        manager.allowsBackgroundLocationUpdates = enabled
    }

    func start() {
        guard !isDenied else { return }
        manager.startUpdatingLocation()
    }

    func stop() { manager.stopUpdatingLocation() }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if isDenied { lastLocation = nil }
        onAuthorizationChanged?(manager.authorizationStatus)
        NotificationCenter.default.post(name: .rideLocationChanged, object: self)
        if manager.authorizationStatus == .authorizedWhenInUse || manager.authorizationStatus == .authorizedAlways {
            manager.startUpdatingLocation()
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        lastLocation = location
        onLocation?(location)
        NotificationCenter.default.post(name: .rideLocationChanged, object: self)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        NSLog("RideDeck 定位失败: \(error.localizedDescription)")
    }
}
