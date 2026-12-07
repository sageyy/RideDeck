import Foundation

struct LeanVector {
    let x: Double
    let y: Double
    let z: Double

    var length: Double { (x * x + y * y + z * z).squareRoot() }

    func normalized() -> Self {
        let magnitude = length
        return magnitude > 0.0001 ? Self(x: x / magnitude, y: y / magnitude, z: z / magnitude) : self
    }

    func dot(_ other: Self) -> Double { x * other.x + y * other.y + z * other.z }

    func cross(_ other: Self) -> Self {
        Self(x: y * other.z - z * other.y, y: z * other.x - x * other.z, z: x * other.y - y * other.x)
    }

    static func + (lhs: Self, rhs: Self) -> Self {
        Self(x: lhs.x + rhs.x, y: lhs.y + rhs.y, z: lhs.z + rhs.z)
    }

    static func - (lhs: Self, rhs: Self) -> Self {
        Self(x: lhs.x - rhs.x, y: lhs.y - rhs.y, z: lhs.z - rhs.z)
    }

    static func * (lhs: Self, rhs: Double) -> Self {
        Self(x: lhs.x * rhs, y: lhs.y * rhs, z: lhs.z * rhs)
    }

    func angle(to other: Self) -> Double {
        atan2(cross(other).length, dot(other)) * 180 / .pi
    }
}

/// One stationary pose window. Any motion, dropout or drift restarts the hold.
struct StableLeanPose {
    let duration: TimeInterval
    let driftTolerance: Double
    private var anchor: LeanVector?
    private var first: TimeInterval = 0
    private var last: TimeInterval = 0
    private var sum = LeanVector(x: 0, y: 0, z: 0)
    private var count = 0

    init(duration: TimeInterval, driftTolerance: Double = 2) {
        self.duration = duration
        self.driftTolerance = driftTolerance
    }

    mutating func reset() { self = Self(duration: duration, driftTolerance: driftTolerance) }

    mutating func sample(_ gravity: LeanVector, still: Bool, at time: TimeInterval) -> (progress: Double, pose: LeanVector?) {
        guard still, gravity.length > 0.5, time.isFinite else { reset(); return (0, nil) }
        let value = gravity.normalized()
        if let anchor, time <= last || time - last > 0.25 || anchor.angle(to: value) > driftTolerance {
            reset()
        }
        if anchor == nil { anchor = value; first = time }
        last = time
        sum = sum + value
        count += 1
        let progress = min(1, (time - first) / duration)
        guard progress >= 1, count >= 15 else { return (progress, nil) }
        let pose = sum.normalized()
        reset()
        return (1, pose)
    }
}

/// A known upright pose and a single left roll determine both the longitudinal axis and sign.
struct LeanReference {
    static let leftRange: ClosedRange<Double> = 6...55
    let upright: LeanVector
    let axis: LeanVector

    init?(upright: LeanVector, left: LeanVector) {
        guard Self.leftRange.contains(upright.angle(to: left)) else { return nil }
        self.upright = upright.normalized()
        axis = left.cross(upright).normalized() // positive rotation = right
        guard axis.length > 0.5 else { return nil }
    }

    func signedAngle(to gravity: LeanVector) -> Double? {
        let projected = gravity - axis * gravity.dot(axis)
        guard projected.length > 0.1 else { return nil }
        return atan2(upright.cross(projected).dot(axis), upright.dot(projected)) * 180 / .pi
    }
}

/// Quarter turns as seen by the rider, with the screen facing the rider. CoreMotion's axes do
/// not rotate with the app UI: +X points right on the phone and +Y towards the phone's top.
enum LeanMountPreset: String, CaseIterable {
    case upright, inverted, topLeft, topRight

    var title: String {
        switch self {
        case .upright: "正放"
        case .inverted: "倒放"
        case .topLeft: "顶部朝左"
        case .topRight: "顶部朝右"
        }
    }

    var clockwiseQuarterTurns: Int {
        switch self {
        case .upright: 0
        case .inverted: 2
        case .topLeft: -1
        case .topRight: 1
        }
    }

    /// 车头方向在手机坐标系中的单位向量；与 signedAngle 的左右约定一致。
    var forwardAxis: LeanVector {
        switch self {
        case .upright: LeanVector(x: 0, y: 1, z: 0)
        case .inverted: LeanVector(x: 0, y: -1, z: 0)
        case .topLeft: LeanVector(x: 1, y: 0, z: 0)
        case .topRight: LeanVector(x: -1, y: 0, z: 0)
        }
    }

    func signedAngle(to gravity: LeanVector) -> Double? {
        guard (0.5...1.5).contains(gravity.length) else { return nil }
        let g = gravity.normalized()
        // Lateral gravity is sin(lean); fore/aft mount tilt does not change the lateral axis.
        let lateral: Double
        switch self {
        case .upright: lateral = g.x
        case .inverted: lateral = -g.x
        case .topLeft: lateral = -g.y
        case .topRight: lateral = g.y
        }
        return asin(min(1, max(-1, lateral))) * 180 / .pi
    }
}

struct LeanMountPreferences {
    let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    private func key(_ vehicleID: UUID) -> String { "ridedeck.leanMount.\(vehicleID.uuidString)" }

    func mount(for vehicleID: UUID) -> LeanMountPreset? {
        defaults.string(forKey: key(vehicleID)).flatMap(LeanMountPreset.init(rawValue:))
    }

    func save(_ preset: LeanMountPreset?, for vehicleID: UUID) {
        defaults.set(preset?.rawValue, forKey: key(vehicleID))
    }
}

enum LeanCalibrationPhase: Equatable {
    case mountSelection, position, upright, left, finished
}

struct LeanCalibrationCapture {
    struct Update {
        let phase: LeanCalibrationPhase
        let progress: Double
        var leanFromUpright: Double? = nil
        var reference: LeanReference? = nil
    }

    private(set) var phase = LeanCalibrationPhase.position
    private var upright: LeanVector?
    private var capture = StableLeanPose(duration: 2)

    mutating func confirmUpright() -> Bool {
        guard phase == .position else { return false }
        phase = .upright
        return true
    }

    mutating func sample(_ gravity: LeanVector, spin: Double, acceleration: Double, at time: TimeInterval) -> Update? {
        guard phase == .upright || phase == .left else { return nil }
        let valid = (0.5...1.5).contains(gravity.length) && time.isFinite
        // Measure the change between two gravity vectors, not the phone's portrait/landscape axis.
        let leftAngle = valid ? upright.map { $0.angle(to: gravity) } : nil
        let eligible: Bool
        if phase == .left {
            eligible = valid && spin <= 0.28 && acceleration < 0.22 &&
                (leftAngle.map(LeanReference.leftRange.contains) ?? false)
        } else {
            eligible = valid && spin <= 0.18 && acceleration < 0.15
        }
        let measurement = capture.sample(gravity, still: eligible, at: time)
        guard let pose = measurement.pose else {
            return Update(phase: phase, progress: measurement.progress, leanFromUpright: leftAngle)
        }
        if phase == .upright {
            upright = pose
            phase = .left
            capture = StableLeanPose(duration: 2.5, driftTolerance: 3)
            return Update(phase: .left, progress: 0, leanFromUpright: 0)
        }
        // By instruction the sampled side is left. The phone may point any way on the mount.
        guard let upright, let reference = LeanReference(upright: upright, left: pose) else {
            return Update(phase: .left, progress: 0, leanFromUpright: leftAngle)
        }
        phase = .finished
        return Update(phase: .finished, progress: 1, reference: reference)
    }
}

/// One filtered Core Motion sample. An uncalibrated reading has a magnitude but no direction.
struct RideLeanReading {
    let magnitude: Double
    let signed: Double?
}

/// 记录阈值只决定哪些倾角读数进入存档派生值；0 表示全部记录。
enum RideLeanRecordingPolicy {
    static func includes(magnitude: Double, threshold: Double) -> Bool {
        threshold <= 0 || magnitude >= threshold
    }
}

struct RideLeanFilter {
    private var degrees = 0.0
    private var lastTime: TimeInterval?
    private var wasSigned = false

    mutating func reset() { self = Self() }

    mutating func sample(_ raw: Double?, signed: Bool, at time: TimeInterval) -> RideLeanReading? {
        guard let raw, raw.isFinite, time.isFinite else { return nil }
        if let lastTime, time <= lastTime || time - lastTime > 0.3 || signed != wasSigned { degrees = 0 }
        lastTime = time
        wasSigned = signed
        let bounded = min(65, max(signed ? -65 : 0, raw))
        degrees += (bounded - degrees) * 0.22
        return RideLeanReading(magnitude: abs(degrees), signed: signed ? degrees : nil)
    }
}

struct RideLeanPeaks {
    private(set) var maximum: Double
    private(set) var left: Double
    private(set) var right: Double

    init(maximum: Double = 0, left: Double = 0, right: Double = 0) {
        self.maximum = maximum
        self.left = left
        self.right = right
    }

    static func isMoving(speed: Double, accuracy: Double, age: TimeInterval) -> Bool {
        speed.isFinite && speed >= 5.0 / 3.6 && (0...65).contains(accuracy) && (-1...5).contains(age)
    }

    mutating func observe(_ reading: RideLeanReading?, moving: Bool) {
        guard moving, let reading else { return }
        maximum = max(maximum, reading.magnitude)
        guard let signed = reading.signed else { return }
        if signed < 0 { left = max(left, -signed) }
        if signed > 0 { right = max(right, signed) }
    }
}
