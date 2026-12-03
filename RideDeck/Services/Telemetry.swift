import CoreMotion
import CoreLocation

/// 三维向量（重力方向，单位 g）。
private struct LeanVector {
    var x: Double
    var y: Double
    var z: Double

    static func gravity(_ value: CMAcceleration) -> LeanVector {
        LeanVector(x: value.x, y: value.y, z: value.z)
    }

    var length: Double { (x * x + y * y + z * z).squareRoot() }

    func normalized() -> LeanVector {
        let length = self.length
        guard length > 0.0001 else { return self }
        return LeanVector(x: x / length, y: y / length, z: z / length)
    }

    func dot(_ other: LeanVector) -> Double { x * other.x + y * other.y + z * other.z }

    func cross(_ other: LeanVector) -> LeanVector {
        LeanVector(x: y * other.z - z * other.y,
                   y: z * other.x - x * other.z,
                   z: x * other.y - y * other.x)
    }

    static func average(_ values: [LeanVector]) -> LeanVector {
        guard !values.isEmpty else { return LeanVector(x: 0, y: 0, z: 0) }
        let sum = values.reduce(LeanVector(x: 0, y: 0, z: 0)) { partial, value in
            LeanVector(x: partial.x + value.x, y: partial.y + value.y, z: partial.z + value.z)
        }
        let count = Double(values.count)
        return LeanVector(x: sum.x / count, y: sum.y / count, z: sum.z / count).normalized()
    }
}

/// 起骑倾角校准阶段：直立 → 向左 → 向右。
enum LeanCalibrationPhase: Equatable {
    case upright, left, right, finished
}

enum LeanCalibrationOutcome {
    case success
    case failed(String)
}

/// CoreMotion：压弯倾角（绕车身纵轴的重力旋转角）与平滑后的 G 值，附带 CMAltimeter 相对海拔。
///
/// 倾角不再直接用 `attitude.roll` 的差值：那个角度会随装机方向变化，并在 ±90° 附近跳变，
/// 实测会得到 170~180° 的假值。这里用起骑向导采集「直立 / 左倾 / 右倾」三个重力向量，
/// 求出车身纵轴，再计算当前重力绕该轴的旋转角；俯仰（加速、刹车）不会混进倾角。
final class TelemetryService {
    static let shared = TelemetryService()

    private let motion = CMMotionManager()
    private let altimeter = CMAltimeter()
    private let queue = OperationQueue()
    private var running = false

    private(set) var lean: Double = 0          // 绝对值 0...65
    private(set) var signedLean: Double = 0    // + 右倾，- 左倾
    private(set) var gForce: Double = 0
    private(set) var relativeAltitude: Double?
    private(set) var isCalibrated = false

    /// 回调参数：倾角（度，取绝对值）、G 值、气压相对海拔（nil 表示不可用）。
    var onUpdate: ((Double, Double, Double?) -> Void)?
    /// 校准阶段与进度（0...1），主线程回调。
    var onCalibrationPhase: ((LeanCalibrationPhase, Double) -> Void)?
    /// 校准结果，主线程回调。
    var onCalibrationOutcome: ((LeanCalibrationOutcome) -> Void)?

    // 校准状态
    private(set) var calibrationPhase: LeanCalibrationPhase?
    private var uprightGravity: LeanVector?
    private var leanAxis: LeanVector?
    /// 手机装机方向可能让角度正负颠倒，用校准时的左右样本把符号归一化。
    private var leanSign: Double = 1
    private var uprightSamples: [LeanVector] = []
    private var tiltSamples: [LeanVector] = []
    private var phaseStarted = Date()
    private var holdStarted: Date?
    /// 用户跳过向导时，用起骑瞬间的重力做近似参考（只给无方向的近似倾角）。
    private var fallbackReference: LeanVector?

    private var filteredLean = 0.0
    private var filteredG = 0.0
    private var lastGravity: LeanVector?

    private let uprightDuration: TimeInterval = 1.0
    private let tiltThreshold = 12.0
    private let holdDuration: TimeInterval = 0.6
    private let maxLean = 65.0
    private let maxG = 3.0

    private init() {
        queue.maxConcurrentOperationCount = 1
    }

    // MARK: - 生命周期

    func start() {
        guard !running else { return }
        running = true
        if motion.isDeviceMotionAvailable {
            motion.deviceMotionUpdateInterval = 1.0 / 30.0
            motion.startDeviceMotionUpdates(to: queue) { [weak self] motion, _ in
                guard let self, let motion else { return }
                let gravity = LeanVector.gravity(motion.gravity)
                guard gravity.length > 0.5 else { return }
                self.lastGravity = gravity
                self.handleCalibration(gravity)
                let angles = self.computeLean(gravity)
                let g = self.computeG(motion.userAcceleration)
                DispatchQueue.main.async {
                    self.lean = angles.lean
                    self.signedLean = angles.signed
                    self.gForce = g
                    self.onUpdate?(angles.lean, g, self.relativeAltitude)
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

    func stop() {
        running = false
        motion.stopDeviceMotionUpdates()
        altimeter.stopRelativeAltitudeUpdates()
    }

    /// 未做向导时，用起骑瞬间的重力做近似参考（方向不可靠，仅保证数值不跳成 180°）。
    func captureFallbackReference() {
        queue.addOperation { [weak self] in
            guard let self, !self.isCalibrated, self.fallbackReference == nil else { return }
            if let gravity = self.lastGravity {
                self.fallbackReference = gravity
            }
        }
    }

    /// 兼容旧调用：等同于在没有校准时补一个参考值。
    func calibrate() { captureFallbackReference() }

    // MARK: - 校准向导

    func beginLeanCalibration() {
        queue.addOperation { [weak self] in
            guard let self else { return }
            self.isCalibrated = false
            self.calibrationPhase = .upright
            self.uprightGravity = nil
            self.leanAxis = nil
            self.uprightSamples.removeAll()
            self.tiltSamples.removeAll()
            self.pendingLeftGravity = nil
            self.holdStarted = nil
            self.phaseStarted = Date()
            self.filteredLean = 0
            self.fallbackReference = nil
            DispatchQueue.main.async {
                self.signedLean = 0
                self.lean = 0
                self.onCalibrationPhase?(.upright, 0)
            }
        }
        if !running { start() }
    }

    func cancelLeanCalibration() {
        queue.addOperation { [weak self] in
            guard let self else { return }
            self.calibrationPhase = nil
            self.uprightSamples.removeAll()
            self.tiltSamples.removeAll()
            self.pendingLeftGravity = nil
            self.holdStarted = nil
            if !self.isCalibrated, let gravity = self.lastGravity {
                self.fallbackReference = gravity
            }
        }
    }

    private func handleCalibration(_ gravity: LeanVector) {
        guard let phase = calibrationPhase else { return }
        switch phase {
        case .upright:
            uprightSamples.append(gravity)
            let progress = min(1, Date().timeIntervalSince(phaseStarted) / uprightDuration)
            emit(.upright, progress)
            guard progress >= 1 else { return }
            uprightGravity = LeanVector.average(uprightSamples)
            uprightSamples.removeAll()
            phaseStarted = Date()
            holdStarted = nil
            calibrationPhase = .left
            emit(.left, 0)
        case .left, .right:
            guard let upright = uprightGravity else { return }
            let tilt = angleDegrees(between: upright, and: gravity)
            let progress = min(1, tilt / tiltThreshold)
            emit(phase, progress)
            guard tilt >= tiltThreshold else {
                holdStarted = nil
                tiltSamples.removeAll()
                return
            }
            if holdStarted == nil {
                holdStarted = Date()
                tiltSamples.removeAll()
            }
            tiltSamples.append(gravity)
            guard Date().timeIntervalSince(holdStarted!) >= holdDuration else { return }
            let captured = LeanVector.average(tiltSamples)
            tiltSamples.removeAll()
            holdStarted = nil
            if phase == .left {
                finishLeftTilt(captured)
            } else {
                finishRightTilt(captured)
            }
        case .finished:
            break
        }
    }

    private func finishLeftTilt(_ gravity: LeanVector) {
        // 左倾只用于校验：右倾样本才是车身纵轴的参照。
        pendingLeftGravity = gravity
        phaseStarted = Date()
        calibrationPhase = .right
        emit(.right, 0)
    }

    private var pendingLeftGravity: LeanVector?

    private func finishRightTilt(_ gravity: LeanVector) {
        guard let upright = uprightGravity, let left = pendingLeftGravity else {
            failCalibration("没有记录到向左倾斜，请重试")
            return
        }
        // 车身纵轴 = 直立重力 × 右倾重力；叉积长度就是倾角的正弦值，用来挡掉“几乎没倾斜”的样本。
        let axisRaw = upright.cross(gravity)
        guard axisRaw.length > 0.2 else {
            failCalibration("倾斜角度太小，请把车身倾斜到 15° 以上")
            return
        }
        let axis = axisRaw.normalized()
        let leftAngle = signedAngle(from: upright, to: left, axis: axis)
        let rightAngle = signedAngle(from: upright, to: gravity, axis: axis)
        // 左右必须朝相反方向，且都真的倾斜过；手机装机方向不同只会翻转正负号，
        // 这里直接以「左倾」为负、「右倾」为正重新定义符号，避免倒装手机必然失败。
        guard abs(leftAngle) >= 8, abs(rightAngle) >= 8, leftAngle * rightAngle < 0 else {
            failCalibration("左右倾斜方向不一致，请按提示重新校准")
            return
        }
        leanSign = leftAngle < 0 ? 1 : -1
        leanAxis = axis
        pendingLeftGravity = nil
        calibrationPhase = .finished
        isCalibrated = true
        fallbackReference = nil
        filteredLean = 0
        signedLean = 0
        lean = 0
        DispatchQueue.main.async {
            self.onCalibrationPhase?(.finished, 1)
            self.onCalibrationOutcome?(.success)
        }
        NSLog("RideDeck 倾角校准完成：左 %.1f°，右 %.1f°", leftAngle, rightAngle)
    }

    private func failCalibration(_ message: String) {
        calibrationPhase = nil
        pendingLeftGravity = nil
        isCalibrated = false
        DispatchQueue.main.async { self.onCalibrationOutcome?(.failed(message)) }
    }

    // MARK: - 实时计算

    private func computeLean(_ gravity: LeanVector) -> (lean: Double, signed: Double) {
        guard isCalibrated, let upright = uprightGravity, let axis = leanAxis else {
            return fallbackLean(gravity)
        }
        let degrees = signedAngle(from: upright, to: gravity, axis: axis) * leanSign
        // 一阶低通：压掉路面震动，又不会让压弯过程明显滞后。
        filteredLean += (degrees - filteredLean) * 0.2
        let signed = min(maxLean, max(-maxLean, filteredLean))
        return (abs(signed), signed)
    }

    /// 跳过向导时的近似值：只取与起骑姿态的夹角、不分方向，并限制在 60° 内。
    private func fallbackLean(_ gravity: LeanVector) -> (lean: Double, signed: Double) {
        guard let reference = fallbackReference else { return (0, 0) }
        let degrees = min(60, angleDegrees(between: reference, and: gravity))
        filteredLean += (degrees - filteredLean) * 0.2
        return (abs(filteredLean), 0)
    }

    private func computeG(_ acceleration: CMAcceleration) -> Double {
        let raw = (acceleration.x * acceleration.x
                   + acceleration.y * acceleration.y
                   + acceleration.z * acceleration.z).squareRoot()
        // 瞬时加速度里混着单手操作、路面接缝的尖峰；平滑后再给“最大 G 值”使用。
        filteredG += (min(raw, maxG) - filteredG) * 0.15
        return max(0, filteredG)
    }

    // MARK: - 角度

    private func angleDegrees(between a: LeanVector, and b: LeanVector) -> Double {
        let cosine = min(1, max(-1, a.normalized().dot(b.normalized())))
        return acos(cosine) * 180 / .pi
    }

    /// 以 axis 为转轴的有符号夹角：正值表示绕轴正向旋转（校准时定义为右倾）。
    private func signedAngle(from reference: LeanVector, to current: LeanVector, axis: LeanVector) -> Double {
        let sinPart = reference.normalized().cross(current.normalized()).dot(axis)
        let cosPart = reference.normalized().dot(current.normalized())
        return atan2(sinPart, cosPart) * 180 / .pi
    }

    private func emit(_ phase: LeanCalibrationPhase, _ progress: Double) {
        DispatchQueue.main.async { self.onCalibrationPhase?(phase, progress) }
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
