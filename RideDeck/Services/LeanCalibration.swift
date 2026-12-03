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
    private var anchor: LeanVector?
    private var first: TimeInterval = 0
    private var last: TimeInterval = 0
    private var sum = LeanVector(x: 0, y: 0, z: 0)
    private var count = 0

    init(duration: TimeInterval) { self.duration = duration }

    mutating func reset() { self = Self(duration: duration) }

    mutating func sample(_ gravity: LeanVector, still: Bool, at time: TimeInterval) -> (progress: Double, pose: LeanVector?) {
        guard still, gravity.length > 0.5, time.isFinite else { reset(); return (0, nil) }
        let value = gravity.normalized()
        if let anchor, time <= last || time - last > 0.25 || anchor.angle(to: value) > 2 {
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
    static let leftRange: ClosedRange<Double> = 10...45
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
