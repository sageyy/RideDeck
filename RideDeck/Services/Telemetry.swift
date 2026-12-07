import CoreMotion
import CoreLocation

/// CoreMotion runs on a single queue. Calibration callbacks and published angles run on main.
final class TelemetryService {
    static let shared = TelemetryService()
    private let motion = CMMotionManager()
    private let queue = OperationQueue()
    private var running = false

    private(set) var lean = 0.0
    private(set) var signedLean = 0.0
    private(set) var hasSignedLean = false
    private(set) var hasLeanReading = false
    /// 横向 G：正值向右；纵向 G：正值加速、负值制动。仅在已知车头方向时有效。
    private(set) var lateralG = 0.0
    private(set) var longitudinalG = 0.0
    private(set) var hasDirectionalG = false
    var onMotionUpdate: ((TimeInterval, RideGReading?, RideLeanReading?) -> Void)?
    var onCalibrationPhase: ((LeanCalibrationCapture.Update) -> Void)?
    var onCalibrationFailure: ((String) -> Void)?

    // UI generation is owned by the main thread; everything sampled below is worker-owned.
    private var calibrationID: UUID?
    private var captureID: UUID?
    private var capture = LeanCalibrationCapture()
    private var passiveCapture = StableLeanPose(duration: 1.2)
    private var reference: LeanReference?
    private var mount: LeanMountPreset?
    private var fallbackReference: LeanVector?
    private var lastStablePose: (gravity: LeanVector, time: TimeInterval)?
    private var lastMotionTime: TimeInterval = 0
    private var lastProgressAt: TimeInterval = 0
    private var leanFilter = RideLeanFilter()
    private var rideG = RideGFilter()

    private init() { queue.maxConcurrentOperationCount = 1 }

    func start() {
        guard !running else { return }
        running = true
        if motion.isDeviceMotionAvailable {
            motion.deviceMotionUpdateInterval = 1.0 / 30.0
            motion.startDeviceMotionUpdates(to: queue) { [weak self] motion, _ in
                guard let self, let motion else { return }
                let time = motion.timestamp
                let gravity = LeanVector(x: motion.gravity.x, y: motion.gravity.y, z: motion.gravity.z)
                let spin = LeanVector(x: motion.rotationRate.x, y: motion.rotationRate.y, z: motion.rotationRate.z)
                let acceleration = LeanVector(x: motion.userAcceleration.x, y: motion.userAcceleration.y,
                                              z: motion.userAcceleration.z)
                let g = self.rideG.sample(acceleration: acceleration, gravity: gravity, rotationRate: spin, at: time)
                self.handleCalibration(gravity, spin: spin.length, acceleration: acceleration.length, at: time)
                guard time.isFinite, (0.5...1.5).contains(gravity.length) else {
                    DispatchQueue.main.async { self.onMotionUpdate?(time, nil, nil) }
                    return
                }
                let still = spin.length <= 0.18 && acceleration.length < 0.15
                self.lastMotionTime = motion.timestamp
                let passive = self.passiveCapture.sample(gravity, still: still, at: motion.timestamp)
                if let pose = passive.pose {
                    self.lastStablePose = (pose, motion.timestamp)
                    if self.fallbackReference == nil { self.fallbackReference = pose }
                }
                let hasSignedReference = self.reference != nil || self.mount != nil
                let signedValue = self.mount?.signedAngle(to: gravity) ?? self.reference?.signedAngle(to: gravity)
                let raw = hasSignedReference ? signedValue : self.fallbackReference.map { $0.angle(to: gravity) }
                let reading = self.leanFilter.sample(raw, signed: hasSignedReference, at: time)
                let directional = self.directionalG(reading: g, gravity: gravity)
                let hasAxes = hasSignedReference
                DispatchQueue.main.async {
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

    /// On a skipped ride use a recent stationary pose if one exists. Never re-zero mid-ride.
    func captureFallbackReference() {
        queue.addOperation { [weak self] in
            guard let self, self.reference == nil, self.mount == nil, let stable = self.lastStablePose,
                  self.lastMotionTime - stable.time < 2 else { return }
            self.fallbackReference = stable.gravity
            self.leanFilter.reset()
        }
    }

    /// Standard mounts have an immediate signed reference; do not take a stationary sample.
    func applyLeanMount(_ mount: LeanMountPreset?, resetPassiveReference: Bool = true) {
        calibrationID = nil
        queue.addOperation { [weak self] in
            guard let self else { return }
            self.captureID = nil
            self.capture = LeanCalibrationCapture()
            self.mount = mount
            self.reference = nil
            self.leanFilter.reset()
            if resetPassiveReference {
                self.fallbackReference = nil
                self.lastStablePose = nil
                self.passiveCapture.reset()
            }
        }
    }

    func beginLeanCalibration() {
        guard motion.isDeviceMotionAvailable else {
            onCalibrationFailure?("这台设备无法读取姿态传感器，可以跳过倾角设置。")
            return
        }
        let id = UUID()
        calibrationID = id
        queue.addOperation { [weak self] in
            guard let self else { return }
            self.captureID = id
            self.capture = LeanCalibrationCapture()
            self.lastProgressAt = 0
        }
        onCalibrationPhase?(.init(phase: .position, progress: 0))
        start()
    }

    func confirmUpright() {
        guard let id = calibrationID else { return }
        queue.addOperation { [weak self] in
            guard let self, self.captureID == id, self.capture.confirmUpright() else { return }
            self.emit(.init(phase: .upright, progress: 0), id: id)
        }
    }

    func cancelLeanCalibration() {
        calibrationID = nil
        queue.addOperation { [weak self] in
            self?.captureID = nil
            self?.capture = LeanCalibrationCapture()
        }
    }

    /// 把过滤后的水平加速度投影到车头/横向轴上；没有姿态基准时返回 nil。
    private func directionalG(reading: RideGReading?, gravity: LeanVector) -> (lateral: Double, longitudinal: Double)? {
        guard let reading, let horizontal = reading.horizontal else { return nil }
        let forward: LeanVector
        if let reference {
            forward = reference.axis
        } else if let mount {
            forward = mount.forwardAxis
        } else {
            return nil
        }
        let right = gravity.normalized().cross(forward)
        guard right.length > 0.5 else { return nil }
        return (horizontal.dot(right.normalized()), horizontal.dot(forward))
    }

    private func handleCalibration(_ gravity: LeanVector, spin: Double, acceleration: Double, at time: TimeInterval) {
        guard let id = captureID else { return }
        let previousPhase = capture.phase
        guard let update = capture.sample(gravity, spin: spin, acceleration: acceleration, at: time) else { return }
        if let reference = update.reference {
            self.reference = reference
            mount = nil
            leanFilter.reset()
        }
        if previousPhase != update.phase || time - lastProgressAt >= 0.1 {
            lastProgressAt = time
            emit(update, id: id)
        }
    }

    private func emit(_ update: LeanCalibrationCapture.Update, id: UUID) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.calibrationID == id else { return }
            self.onCalibrationPhase?(update)
        }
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
