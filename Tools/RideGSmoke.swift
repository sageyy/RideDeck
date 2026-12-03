import Foundation

@main
struct RideGSmoke {
    static func main() {
        let zero = LeanVector(x: 0, y: 0, z: 0)
        let gravity = LeanVector(x: 0, y: 0.6, z: 0.8)
        let forward = LeanVector(x: 1, y: 0, z: 0)
        let sideways = LeanVector(x: 0, y: 0.8, z: -0.6)
        let brakeAndTurn = forward * -0.3 + sideways * 0.4

        func trace(_ acceleration: (Int) -> LeanVector) -> [RideGReading] {
            var filter = RideGFilter()
            return (0..<70).compactMap {
                filter.sample(acceleration: acceleration($0), gravity: gravity, rotationRate: zero,
                              at: Double($0) / 30)
            }
        }

        let stationary = trace { _ in zero }
        precondition(!stationary.isEmpty && stationary.allSatisfy { $0.value == 0 })
        precondition(trace { _ in gravity * 3.5 }.allSatisfy { $0.value == 0 },
                     "Vertical bumps even with a tilted mount are not riding G")
        let spikes = trace { $0 == 32 || $0 == 33 ? forward * 3 : zero }
        precondition(spikes.allSatisfy { $0.value == 0 }, "A short sharp impact is not a peak")
        let vibration = trace { forward * ($0.isMultiple(of: 2) ? 1.7 : -1.7) }
        precondition(vibration.allSatisfy { $0.value < 0.15 }, "Alternating vibration should cancel")
        let combined = trace { brakeAndTurn + gravity * ($0.isMultiple(of: 3) ? 3 : 0) }
        precondition(combined.allSatisfy { abs($0.value - 0.5) < 0.001 },
                     "Sustained braking and cornering should survive vertical noise")
        let sustained = trace { _ in sideways * 1.2 }
        precondition(sustained.allSatisfy { abs($0.value - 1.2) < 0.001 }, "No arbitrary cap by vehicle class")

        var filter = RideGFilter()
        func sample(at time: Double, rotation: LeanVector = .init(x: 0, y: 0, z: 0)) -> RideGReading? {
            filter.sample(acceleration: brakeAndTurn, gravity: gravity, rotationRate: rotation, at: time)
        }
        for index in 0..<14 {
            precondition(sample(at: Double(index) / 30) == nil, "A partial window cannot report G")
        }
        precondition(sample(at: 1) == nil, "A gap resets the window")
        var reading: RideGReading?
        for index in 1...20 { reading = sample(at: 1 + Double(index) / 30) }
        precondition(abs((reading?.value ?? 0) - 0.5) < 0.001)
        precondition(sample(at: 1.7, rotation: forward * 4) == nil, "Abrupt phone rotation resets the filter")
        precondition(sample(at: 1.74) == nil)

        func moving(_ speed: Double = 6, _ age: Double = 1, speedAccuracy: Double = 0.5,
                    horizontalAccuracy: Double = 8) -> Bool {
            RideGPeak.isMoving(speed: speed, speedAccuracy: speedAccuracy,
                               horizontalAccuracy: horizontalAccuracy, locationAge: age)
        }
        precondition(moving() && !moving(0) && !moving(1) && !moving(-1) && !moving(6, 5) && !moving(6, -1))
        precondition(!moving(speedAccuracy: -1) && !moving(speedAccuracy: 4) && !moving(horizontalAccuracy: 80))

        var peak = RideGPeak()
        peak.observe(.init(value: 1.7, windowStart: 0), at: 0.6, moving: moving(0))
        peak.observe(.init(value: 1.4, windowStart: 0.1), at: 0.7, moving: moving())
        precondition(peak.maximum == 0, "Do not inherit filter history from a stop")
        peak.observe(.init(value: 0.55, windowStart: 0.8), at: 1.4, moving: moving())
        precondition(peak.maximum == 0.55)
        peak.observe(.init(value: 1.5, windowStart: 1), at: 1.6, moving: moving(6, 5))
        peak.observe(.init(value: 1.6, windowStart: 1.2), at: 1.8, moving: moving())
        precondition(peak.maximum == 0.55, "Do not bridge a GPS outage")
        peak.endSegment() // Pause/resume: no overlap with the previous segment.
        peak.observe(.init(value: 1.5, windowStart: 2), at: 2.6, moving: moving())
        precondition(peak.maximum == 0.55)
        peak.observe(.init(value: 0.7, windowStart: 2.7), at: 3.3, moving: moving())
        precondition(peak.maximum == 0.7)
        print("Ride G smoke tests passed")
    }
}
