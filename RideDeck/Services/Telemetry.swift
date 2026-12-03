import CoreMotion
import CoreLocation

/// CoreMotion runs on a single queue. Calibration callbacks and published angles run on main.
final class TelemetryService {
    static let shared = TelemetryService()
    private let motion = CMMotionManager()
    private let altimeter = CMAltimeter()
    private let queue = OperationQueue()
    private var running = false

    private(set) var lean = 0.0
    private(set) var signedLean = 0.0
    private(set) var relativeAltitude: Double?
    private(set) var hasSignedLean = false
    private(set) var hasLeanReading = false
    var onMotionUpdate: ((TimeInterval, RideGReading?) -> Void)?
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
    private var filteredLean = 0.0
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
                    DispatchQueue.main.async { self.onMotionUpdate?(time, nil) }
                    return
                }
                let still = spin.length <= 0.18 && acceleration.length < 0.15
                self.lastMotionTime = motion.timestamp
                let passive = self.passiveCapture.sample(gravity, still: still, at: motion.timestamp)
                if let pose = passive.pose {
                    self.lastStablePose = (pose, motion.timestamp)
                    if self.fallbackReference == nil { self.fallbackReference = pose }
                }
                let hasSignedLean = self.reference != nil || self.mount != nil
                let available = hasSignedLean || self.fallbackReference != nil
                let signedValue = self.mount?.signedAngle(to: gravity) ?? self.reference?.signedAngle(to: gravity)
                let raw = hasSignedLean ? signedValue : self.fallbackReference.map { min(65, $0.angle(to: gravity)) }
                if let raw, raw.isFinite {
                    let limited = min(65, max(-65, raw))
                    self.filteredLean += (limited - self.filteredLean) * 0.22
                }
                let lean = abs(self.filteredLean), signed = hasSignedLean ? self.filteredLean : 0
                DispatchQueue.main.async {
                    self.lean = lean
                    self.signedLean = signed
                    self.hasSignedLean = hasSignedLean
                    self.hasLeanReading = available
                    self.onMotionUpdate?(time, g)
                }
            }
        }
        if CMAltimeter.isRelativeAltitudeAvailable() {
            altimeter.startRelativeAltitudeUpdates(to: queue) { [weak self] data, _ in
                guard let self, let data else { return }
                let meters = data.relativeAltitude.doubleValue
                DispatchQueue.main.async {
                    self.relativeAltitude = meters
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
            self.filteredLean = 0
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
            self.filteredLean = 0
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

    private func handleCalibration(_ gravity: LeanVector, spin: Double, acceleration: Double, at time: TimeInterval) {
        guard let id = captureID else { return }
        let previousPhase = capture.phase
        guard let update = capture.sample(gravity, spin: spin, acceleration: acceleration, at: time) else { return }
        if let reference = update.reference {
            self.reference = reference
            mount = nil
            filteredLean = 0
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
