import Foundation

struct LeanVector: Sendable {
    static let zero = Self(x: 0, y: 0, z: 0)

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

/// The two taught poses define an orthonormal attitude transform from phone to bike.
/// The left pose establishes the sign; no phone-axis or screen-facing assumption is made.
struct LeanReference: Sendable {
    static let leftRange: ClosedRange<Double> = 6...55
    let upright: LeanVector
    let axis: LeanVector
    private let right: LeanVector

    init?(upright: LeanVector, left: LeanVector) {
        guard (0.5...1.5).contains(upright.length), (0.5...1.5).contains(left.length),
              Self.leftRange.contains(upright.angle(to: left)) else { return nil }
        let vertical = upright.normalized()
        let longitudinal = left.cross(vertical).normalized()
        guard longitudinal.length > 0.5 else { return nil }
        self.upright = vertical
        axis = longitudinal
        right = longitudinal.cross(vertical).normalized()
    }

    func signedAngle(to gravity: LeanVector) -> Double? {
        // Rows of the relative attitude matrix. Ignore the longitudinal component
        // so pitch or a pitched/flat mount is not added to the roll reading.
        let lateral = right.dot(gravity)
        let vertical = upright.dot(gravity)
        guard hypot(lateral, vertical) > 0.1 else { return nil }
        return atan2(lateral, vertical) * 180 / .pi
    }
}

/// Quarter turns as seen by the rider, with the screen facing the rider. CoreMotion's axes do
/// not rotate with the app UI: +X points right on the phone and +Y towards the phone's top.
enum LeanMountPreset: String, CaseIterable, Sendable {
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

/// A live ride can override the saved mount without altering the idle preference.
/// Neither this choice nor its learned transform is part of a RideRecord or draft.
enum RideLeanChoice: Sendable {
    case preset(LeanMountPreset?)
    case smart(LeanReference)
}

struct RideLeanReferenceState {
    private var savedPreset: LeanMountPreset?
    private var ride: RideLeanChoice?

    mutating func updatePreset(_ preset: LeanMountPreset?) { savedPreset = preset }
    mutating func beginRide(using choice: RideLeanChoice) { ride = choice }
    mutating func endRide(restoring preset: LeanMountPreset?) {
        ride = nil
        savedPreset = preset
    }

    private var active: RideLeanChoice { ride ?? .preset(savedPreset) }

    var forwardAxis: LeanVector? {
        switch active {
        case .preset(let preset): preset?.forwardAxis
        case .smart(let reference): reference.axis
        }
    }

    func signedAngle(to gravity: LeanVector) -> Double? {
        switch active {
        case .preset(let preset): preset?.signedAngle(to: gravity)
        case .smart(let reference): reference.signedAngle(to: gravity)
        }
    }
}

enum LeanCalibrationPhase: String, Sendable {
    case upright, shaking, left, finished, failed

    var isTerminal: Bool { self == .finished || self == .failed }
}

/// Small, quantized presentation value shared by both screens, not a sensor reading.
struct LeanCalibrationStatus: Equatable, Sendable {
    let phase: LeanCalibrationPhase
    let progress: Double
    let secondsRemaining: Int

    init(phase: LeanCalibrationPhase, progress: Double = 0, secondsRemaining: Int = 0) {
        self.phase = phase
        self.progress = floor(min(1, max(0, progress)) * 10) / 10
        self.secondsRemaining = secondsRemaining
    }

    var phoneText: String {
        switch phase {
        case .upright: "请保持车身水平静止，倒计时 \(secondsRemaining) 秒"
        case .shaking: "车辆晃动，请摆正车身保持不动"
        case .left: "轻微向左倾斜车身"
        case .finished: "智能校准完成"
        case .failed: "智能校准失败，请返回选择预设方向"
        }
    }

    func projectionText(english: Bool) -> String {
        switch phase {
        case .upright: english ? "Hold upright · \(secondsRemaining)s" : "保持直立 · \(secondsRemaining) 秒"
        case .shaking: english ? "Motion detected · Hold still" : "车辆晃动 · 请保持静止"
        case .left: english ? "Lean left · Hold still" : "轻微左倾 · 短暂停稳"
        case .finished: english ? "Calibrated · Straighten up" : "校准完成 · 请扶正车身"
        case .failed: english ? "Choose a preset on iPhone" : "校准失败 · 请在手机上选预设"
        }
    }
}

/// Gate on sustained motion, not the magnitude of individual engine vibration samples.
/// Two inexpensive low-pass stages keep the signs of each axis until after filtering.
private struct LeanCalibrationMotionFilter {
    private var first = LeanVector.zero
    private var second = LeanVector.zero

    mutating func sample(_ input: LeanVector, weight: Double) -> Double {
        first = first + (input - first) * weight
        second = second + (first - second) * weight
        return second.length
    }
}

enum LeanCalibrationPresentation: Equatable {
    case phone, projection, unavailable

    init(isOpen: Bool, phoneActive: Bool, projectionAvailable: Bool) {
        if !isOpen { self = .unavailable }
        else if phoneActive { self = .phone }
        else { self = projectionAvailable ? .projection : .unavailable }
    }
}

struct LeanCalibrationCapture {
    static let uprightHold: TimeInterval = 2
    static let leftHold: TimeInterval = 1.4
    static let leftAttemptDuration: TimeInterval = 7
    static let maxLeftAttempts = 3
    static let deadline: TimeInterval = 45
    static let initialStatus = LeanCalibrationStatus(phase: .upright, secondsRemaining: Int(uprightHold))
    private static let gentleLean: ClosedRange<Double> = 6...30
    private static let rawLeanLimits: ClosedRange<Double> = 3...34

    struct Update: Sendable {
        let status: LeanCalibrationStatus
        var reference: LeanReference? = nil
    }

    private(set) var phase: LeanCalibrationPhase = .upright
    private var upright: LeanVector?
    private var pose = StableLeanPose(duration: LeanCalibrationCapture.uprightHold)
    private var filteredGravity: LeanVector?
    private var spinFilter = LeanCalibrationMotionFilter()
    private var accelerationFilter = LeanCalibrationMotionFilter()
    private var previousAt: TimeInterval?
    private var holdProgress = 0.0
    private var settleUntil: TimeInterval = -.infinity
    private var leftAttemptStartedAt: TimeInterval = 0
    private var leftFailures = 0

    mutating func sample(_ gravity: LeanVector, spin: LeanVector, acceleration: LeanVector, at time: TimeInterval) -> Update? {
        guard !phase.isTerminal else { return nil }
        guard time.isFinite else { return resetMotion(at: previousAt ?? 0) }
        let interval = previousAt.map { time - $0 }
        previousAt = time
        let isLeft = phase == .left
        if isLeft, time - leftAttemptStartedAt >= Self.leftAttemptDuration {
            leftFailures += 1
            if leftFailures >= Self.maxLeftAttempts {
                phase = .failed
                return Update(status: .init(phase: .failed))
            }
            leftAttemptStartedAt = time
            pose.reset()
            holdProgress = 0
        }

        // Dropouts, invalid values and hard jolts still invalidate the whole hold.
        guard (0.5...1.5).contains(gravity.length), spin.length <= 3, acceleration.length <= 1.15,
              interval.map({ $0 > 0 && $0 <= 0.25 }) ?? true else { return resetMotion(at: time) }
        let raw = gravity.normalized()
        let step = interval ?? 1.0 / 30.0
        let gravityWeight = 1 - exp(-step / 0.16)
        let value = filteredGravity.map { ($0 + (raw - $0) * gravityWeight).normalized() } ?? raw
        filteredGravity = value
        let motionWeight = 1 - exp(-step / 0.12)
        let sustainedSpin = spinFilter.sample(spin, weight: motionWeight)
        let sustainedAcceleration = accelerationFilter.sample(acceleration, weight: motionWeight)
        guard sustainedSpin <= (isLeft ? 0.25 : 0.18), sustainedAcceleration < (isLeft ? 0.20 : 0.15),
              raw.angle(to: value) <= 8 else { return interrupt(at: time) }

        if isLeft {
            // The filtered pose must still be in the gentle-lean range; the raw
            // safety limit leaves room for oscillation around that pose.
            guard let upright, Self.gentleLean.contains(upright.angle(to: value)),
                  Self.rawLeanLimits.contains(upright.angle(to: raw)) else { return interrupt(at: time) }
        } else if time < settleUntil {
            return Update(status: .init(phase: .shaking))
        }

        let reading = pose.sample(value, still: true, at: time)
        if let recordedPose = reading.pose {
            holdProgress = 0
            if isLeft {
                guard let upright, let reference = LeanReference(upright: upright, left: recordedPose) else {
                    return interrupt(at: time)
                }
                phase = .finished
                return Update(status: .init(phase: .finished, progress: 1), reference: reference)
            }
            upright = recordedPose
            phase = .left
            pose = StableLeanPose(duration: Self.leftHold, driftTolerance: 2.5)
            leftAttemptStartedAt = time
            return Update(status: .init(phase: .left))
        }
        if holdProgress > 0, reading.progress == 0 { return interrupt(at: time) }
        holdProgress = reading.progress
        if isLeft { return Update(status: .init(phase: .left, progress: reading.progress)) }
        phase = .upright
        return Update(status: .init(phase: .upright, progress: reading.progress,
                                   secondsRemaining: max(1, Int(ceil(Self.uprightHold * (1 - reading.progress))))))
    }

    private mutating func resetMotion(at time: TimeInterval) -> Update {
        filteredGravity = nil
        spinFilter = LeanCalibrationMotionFilter()
        accelerationFilter = LeanCalibrationMotionFilter()
        return interrupt(at: time)
    }

    private mutating func interrupt(at time: TimeInterval) -> Update {
        pose.reset()
        holdProgress = 0
        if phase != .left {
            phase = .shaking
            settleUntil = time + 0.45
        }
        return Update(status: .init(phase: phase))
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
