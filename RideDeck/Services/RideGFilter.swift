import Foundation

struct RideGReading {
    let value: Double
    /// Earliest raw sample that may contribute to this reading (Core Motion time).
    let windowStart: TimeInterval
    /// 平均后的水平加速度向量（设备坐标系），用于拆分横向/纵向 G。
    var horizontal: LeanVector? = nil
}

/// Estimated horizontal acceleration in g, independent of the phone's mounting orientation.
/// Discard vertical bumps, median-filter isolated impulses, then average the vector (not its magnitude).
struct RideGFilter {
    private static let windowDuration: TimeInterval = 0.45
    private static let maximumSampleGap: TimeInterval = 0.15

    private struct Sample {
        let time: TimeInterval
        let vector: LeanVector
    }

    private struct FilteredSample {
        let sample: Sample
        let sourceStart: TimeInterval
    }

    private var raw: [Sample] = []
    private var filtered: [FilteredSample] = []

    mutating func sample(acceleration: LeanVector, gravity: LeanVector, rotationRate: LeanVector,
                         at time: TimeInterval) -> RideGReading? {
        // Core Motion's userAcceleration is already gravity-free. The gravity vector identifies vertical.
        guard time.isFinite, acceleration.length.isFinite, (0.5...1.5).contains(gravity.length),
              rotationRate.length <= 3 else {
            reset()
            return nil
        }
        if let last = raw.last, time <= last.time || time - last.time > Self.maximumSampleGap { reset() }

        let vertical = gravity.normalized()
        let horizontal = acceleration - vertical * acceleration.dot(vertical)
        raw.append(Sample(time: time, vector: horizontal))
        guard raw.count == 5 else { return nil }
        let median = LeanVector(x: raw.map { $0.vector.x }.sorted()[2],
                                y: raw.map { $0.vector.y }.sorted()[2],
                                z: raw.map { $0.vector.z }.sorted()[2])
        filtered.append(FilteredSample(sample: Sample(time: time, vector: median), sourceStart: raw[0].time))
        raw.removeFirst()

        let cutoff = time - Self.windowDuration
        guard filtered[0].sample.time <= cutoff else { return nil }
        while filtered.count > 1, filtered[1].sample.time <= cutoff { filtered.removeFirst() }

        // Time-weighted average so irregular motion delivery cannot overweight a burst of samples.
        var sum = LeanVector(x: 0, y: 0, z: 0)
        var previous = cutoff
        for entry in filtered.dropFirst() {
            sum = sum + entry.sample.vector * (entry.sample.time - previous)
            previous = entry.sample.time
        }
        let average = sum * (1 / Self.windowDuration)
        let value = average.length
        return RideGReading(value: value < 0.02 ? 0 : value, windowStart: filtered[0].sourceStart,
                            horizontal: average)
    }

    private mutating func reset() {
        raw.removeAll(keepingCapacity: true)
        filtered.removeAll(keepingCapacity: true)
    }
}

/// Only record a peak when the entire filter window belongs to a confirmed moving segment.
struct RideGPeak {
    private var movingSince: TimeInterval?
    private(set) var maximum: Double

    init(maximum: Double = 0) { self.maximum = maximum }

    static func isMoving(speed: Double, speedAccuracy: Double, horizontalAccuracy: Double,
                         locationAge: TimeInterval) -> Bool {
        (0...3).contains(locationAge) && (0...35).contains(horizontalAccuracy) &&
            (0...2).contains(speedAccuracy) && speed.isFinite && speed >= 5 / 3.6 && speed > speedAccuracy
    }

    mutating func observe(_ reading: RideGReading?, at time: TimeInterval, moving: Bool) {
        guard moving else { endSegment(); return }
        let start = movingSince ?? time
        movingSince = start
        if let reading, reading.windowStart >= start {
            maximum = max(maximum, reading.value)
        }
    }

    mutating func endSegment() { movingSince = nil }
}
