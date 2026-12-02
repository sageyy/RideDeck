import CoreMotion
import CoreLocation

/// CoreMotion：压弯倾角（attitude roll）与用户加速度 G 值，附带 CMAltimeter 相对海拔。
final class TelemetryService {
    static let shared = TelemetryService()

    private let motion = CMMotionManager()
    private let altimeter = CMAltimeter()
    private let queue = OperationQueue()
    private var running = false

    private(set) var lean: Double = 0
    private(set) var signedLean: Double = 0
    private(set) var gForce: Double = 0
    private(set) var relativeAltitude: Double?

    /// 以骑行开始时的姿态为零点，避免手机倒放/不同安装角度导致倾角基准错误。
    private var referenceRoll: Double?
    private var lastRoll: Double = 0
    private var smoothedLean: Double = 0

    /// 回调参数：倾角（度，取绝对值）、G 值、气压相对海拔（nil 表示不可用）。
    var onUpdate: ((Double, Double, Double?) -> Void)?

    private init() { queue.maxConcurrentOperationCount = 1 }

    /// 骑行开始时标定零点；手机重新安装后应重新调用。
    func calibrate() {
        referenceRoll = lastRoll
        smoothedLean = 0
        signedLean = 0
        lean = 0
    }

    func start() {
        guard !running else { return }
        running = true
        if motion.isDeviceMotionAvailable {
            motion.deviceMotionUpdateInterval = 1.0 / 20.0
            motion.startDeviceMotionUpdates(to: queue) { [weak self] motion, _ in
                guard let self, let motion else { return }
                let roll = motion.attitude.roll
                self.lastRoll = roll
                if self.referenceRoll == nil { self.referenceRoll = roll }
                let delta = self.shortestAngle(roll - (self.referenceRoll ?? roll))
                // 低通滤波，压掉路面震动造成的抖动。
                self.smoothedLean = self.smoothedLean * 0.75 + delta * 0.25
                let degrees = self.smoothedLean * 180 / .pi
                let lean = min(90, max(0, abs(degrees)))
                let acceleration = motion.userAcceleration
                let g = sqrt(acceleration.x * acceleration.x +
                             acceleration.y * acceleration.y +
                             acceleration.z * acceleration.z)
                DispatchQueue.main.async {
                    self.lean = lean
                    self.signedLean = degrees
                    self.gForce = g
                    self.onUpdate?(lean, g, self.relativeAltitude)
                }
            }
        }
        if CMAltimeter.isRelativeAltitudeAvailable() {
            altimeter.startRelativeAltitudeUpdates(to: queue) { [weak self] data, _ in
                guard let self, let data else { return }
                let meters = data.relativeAltitude.doubleValue
                DispatchQueue.main.async {
                    self.relativeAltitude = meters
                    self.onUpdate?(self.lean, self.gForce, meters)
                }
            }
        }
    }

    private func shortestAngle(_ radians: Double) -> Double {
        atan2(sin(radians), cos(radians))
    }

    func stop() {
        running = false
        motion.stopDeviceMotionUpdates()
        altimeter.stopRelativeAltitudeUpdates()
    }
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

    /// iOS 14+：定位为「大致位置」时请求一次临时精确位置，读取 Wi-Fi 名称需要它。
    func requestTemporaryFullAccuracy(purposeKey: String) {
        manager.requestTemporaryFullAccuracyAuthorization(withPurposeKey: purposeKey)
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
        onAuthorizationChanged?(manager.authorizationStatus)
        if manager.authorizationStatus == .authorizedWhenInUse || manager.authorizationStatus == .authorizedAlways {
            manager.startUpdatingLocation()
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        lastLocation = location
        onLocation?(location)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        NSLog("RideDeck 定位失败: \(error.localizedDescription)")
    }
}
