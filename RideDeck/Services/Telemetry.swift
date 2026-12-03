import CoreMotion
import CoreLocation

enum LeanCalibrationPhase: Equatable {
    case position, upright, left, finished
}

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
    private(set) var isCalibrated = false
    private(set) var hasLeanReading = false
    var onMotionUpdate: ((TimeInterval, RideGReading?) -> Void)?
    var onCalibrationPhase: ((LeanCalibrationPhase, Double) -> Void)?
    var onCalibrationFailure: ((String) -> Void)?

    // UI generation is owned by the main thread; everything sampled below is worker-owned.
    private var calibrationID: UUID?
    private var captureID: UUID?
    private var phase: LeanCalibrationPhase?
    private var uprightPose: LeanVector?
    private var capture = StableLeanPose(duration: 2)
    private var passiveCapture = StableLeanPose(duration: 1.2)
    private var reference: LeanReference?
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
                self.handleCalibration(gravity, still: still, at: motion.timestamp)
                let calibrated = self.reference != nil
                let available = calibrated || self.fallbackReference != nil
                let signedValue = self.reference?.signedAngle(to: gravity)
                let raw = calibrated ? signedValue : self.fallbackReference.map { min(65, $0.angle(to: gravity)) }
                if let raw, raw.isFinite {
                    let limited = min(65, max(-65, raw))
                    self.filteredLean += (limited - self.filteredLean) * 0.22
                }
                let lean = abs(self.filteredLean), signed = calibrated ? self.filteredLean : 0
                DispatchQueue.main.async {
                    self.lean = lean
                    self.signedLean = signed
                    self.isCalibrated = calibrated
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
            guard let self, self.reference == nil, let stable = self.lastStablePose,
                  self.lastMotionTime - stable.time < 2 else { return }
            self.fallbackReference = stable.gravity
            self.filteredLean = 0
        }
    }

    func resetLeanReference() {
        cancelLeanCalibration()
        queue.addOperation { [weak self] in
            guard let self else { return }
            self.reference = nil
            self.fallbackReference = nil
            self.lastStablePose = nil
            self.passiveCapture.reset()
            self.filteredLean = 0
        }
    }

    func beginLeanCalibration() {
        guard motion.isDeviceMotionAvailable else {
            onCalibrationFailure?("这台设备无法读取姿态传感器，可以跳过校准。")
            return
        }
        let id = UUID()
        calibrationID = id
        queue.addOperation { [weak self] in
            guard let self else { return }
            self.captureID = id
            self.phase = .position
            self.uprightPose = nil
            self.capture = StableLeanPose(duration: 2)
            self.lastProgressAt = 0
        }
        onCalibrationPhase?(.position, 0)
        start()
    }

    func confirmUpright() {
        guard let id = calibrationID else { return }
        queue.addOperation { [weak self] in
            guard let self, self.captureID == id, self.phase == .position else { return }
            self.phase = .upright
            self.capture.reset()
            self.emit(.upright, 0, id: id)
        }
    }

    func cancelLeanCalibration() {
        calibrationID = nil
        queue.addOperation { [weak self] in
            self?.captureID = nil
            self?.phase = nil
            self?.capture.reset()
        }
    }

    private func handleCalibration(_ gravity: LeanVector, still: Bool, at time: TimeInterval) {
        guard let phase, let id = captureID, phase == .upright || phase == .left else { return }
        var eligible = still
        if phase == .left, let uprightPose {
            eligible = eligible && LeanReference.leftRange.contains(uprightPose.angle(to: gravity))
        }
        let measurement = capture.sample(gravity, still: eligible, at: time)
        if time - lastProgressAt >= 0.1 {
            lastProgressAt = time
            emit(phase, measurement.progress, id: id)
        }
        guard let pose = measurement.pose else { return }
        if phase == .upright {
            uprightPose = pose
            self.phase = .left
            capture = StableLeanPose(duration: 2.5)
            emit(.left, 0, id: id)
        } else if let uprightPose, let reference = LeanReference(upright: uprightPose, left: pose) {
            self.reference = reference
            self.phase = .finished
            filteredLean = 0
            emit(.finished, 1, id: id)
        }
    }

    private func emit(_ phase: LeanCalibrationPhase, _ progress: Double, id: UUID) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.calibrationID == id else { return }
            self.onCalibrationPhase?(phase, progress)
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
