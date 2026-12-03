import Foundation

@main
struct RidePreferencesSmoke {
    static func main() throws {
        func gravity(_ angle: Double) -> LeanVector {
            LeanVector(x: sin(angle * .pi / 180), y: 0, z: cos(angle * .pi / 180))
        }
        let upright = gravity(0)
        let left = gravity(-20)
        let reference = try require(LeanReference(upright: upright, left: left))
        precondition(abs((reference.signedAngle(to: left) ?? 0) + 20) < 0.01)
        precondition(abs((reference.signedAngle(to: gravity(30)) ?? 0) - 30) < 0.01)
        let right = gravity(30)
        let pitchedRight = (right + reference.axis * 0.5).normalized()
        precondition(abs((reference.signedAngle(to: pitchedRight) ?? 0) - 30) < 0.01, "Pitch must not be added to lean")
        precondition(LeanReference(upright: upright, left: gravity(-4)) == nil)
        precondition(LeanReference(upright: upright, left: gravity(-60)) == nil)

        func rotateZ(_ v: LeanVector, by angle: Double) -> LeanVector {
            LeanVector(x: v.x * cos(angle) - v.y * sin(angle), y: v.x * sin(angle) + v.y * cos(angle), z: v.z)
        }
        func rotateX(_ v: LeanVector, by angle: Double) -> LeanVector {
            LeanVector(x: v.x, y: v.y * cos(angle) - v.z * sin(angle), z: v.y * sin(angle) + v.z * cos(angle))
        }

        // Gravity examples are in rider-facing coordinates before transforming to the mounted phone.
        func ridingGravity(_ lean: Double) -> LeanVector {
            let radians = lean * .pi / 180
            return LeanVector(x: sin(radians), y: -cos(radians), z: 0)
        }
        for preset in LeanMountPreset.allCases {
            for pitch in [0.0, 0.65, .pi / 2] {
                for angle in [-32.0, 0, 24] {
                    let mounted = rotateZ(rotateX(ridingGravity(angle), by: pitch),
                                          by: Double(preset.clockwiseQuarterTurns) * .pi / 2)
                    let reading = try require(preset.signedAngle(to: mounted))
                    precondition(abs(reading - angle) < 0.01, "Mount preset must retain left/right at any fore/aft pitch")
                }
            }
        }
        let arbitraryMounts = [(0.0, 0.0), (Double.pi, 0.0), (-Double.pi / 2, 0.4),
                               (Double.pi / 2, 0.3), (1.16, 1.37), (0.0, Double.pi / 2)]
        for (orientation, pitch) in arbitraryMounts {
            func mounted(_ angle: Double) -> LeanVector {
                rotateZ(rotateX(ridingGravity(angle), by: pitch), by: orientation)
            }
            var capture = LeanCalibrationCapture()
            precondition(capture.sample(mounted(0), spin: 0, acceleration: 0, at: 0) == nil)
            precondition(capture.confirmUpright())
            for i in 0...62 {
                _ = capture.sample(mounted(0), spin: 0, acceleration: 0, at: Double(i) / 30)
            }
            precondition(capture.phase == .left)
            for i in 0...92 {
                let invalid = capture.sample(mounted(-8), spin: 0.5, acceleration: 0.15, at: 3 + Double(i) / 30)
                precondition(invalid?.progress == 0 && invalid?.reference == nil, "Movement cannot count as a hold")
            }
            precondition(capture.sample(mounted(-2), spin: 0, acceleration: 0, at: 6.15)?.progress == 0)
            var finished: LeanReference?
            for i in 0...76 {
                let step = capture.sample(mounted(-8), spin: 0.21, acceleration: 0.17, at: 6.2 + Double(i) / 30)
                if i < 75 { precondition(step?.reference == nil, "Left capture still requires a full stable hold") }
                if let reference = step?.reference { finished = reference }
            }
            let leftOnly = try require(finished)
            let leftReading = try require(leftOnly.signedAngle(to: mounted(-20)))
            let rightReading = try require(leftOnly.signedAngle(to: mounted(26)))
            precondition(abs(leftReading + 20) < 0.01 && abs(rightReading - 26) < 0.01)
        }

        var pose = StableLeanPose(duration: 2)
        for i in 0..<40 {
            let sample = pose.sample(upright, still: true, at: Double(i) / 30)
            precondition(sample.pose == nil, "Confirming must not skip the stable hold")
        }
        precondition(pose.sample(upright, still: false, at: 1.4).progress == 0)
        for i in 0..<45 {
            let sample = pose.sample(upright, still: true, at: 2 + Double(i) / 30)
            precondition(sample.pose == nil)
        }
        precondition(pose.sample(gravity(-4), still: true, at: 3.5).progress == 0, "Pose drift resets the hold")
        var captured: LeanVector?
        for i in 1...61 {
            let sample = pose.sample(gravity(-4), still: true, at: 3.5 + Double(i) / 30)
            captured = sample.pose ?? captured
        }
        precondition(captured != nil)
        precondition(pose.sample(left, still: true, at: 9).progress == 0, "Interrupted motion updates must not count as a hold")

        let suite = "RideDeck.output-smoke.\(UUID())"
        let defaults = try require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let first = UUID(), second = UUID()
        let mounts = LeanMountPreferences(defaults: defaults)
        mounts.save(.inverted, for: first)
        mounts.save(.topLeft, for: second)
        precondition(mounts.mount(for: first) == .inverted && mounts.mount(for: second) == .topLeft)
        mounts.save(nil, for: first)
        precondition(mounts.mount(for: first) == nil && mounts.mount(for: second) == .topLeft)
        let store = VehicleOutputPreferenceStore(defaults: defaults)
        defaults.set(2, forKey: "ridedeck.settings.dashboardOutput")
        defaults.set("192.168.0.1", forKey: "ridedeck.settings.cfmotoAddress")
        defaults.set("192.168.4.1", forKey: "ridedeck.outputIP.5")
        store.migrateLegacy(to: first)
        store.migrateLegacy(to: second)
        precondition(store.values(for: first)["ridedeck.settings.dashboardOutput"] as? Int == 2)
        precondition(store.values(for: first)["ridedeck.outputIP.5"] as? String == "192.168.4.1")
        precondition(store.values(for: second).isEmpty)
        store.set(9, forKey: "ridedeck.settings.dashboardOutput", vehicleID: second)
        precondition(store.values(for: first)["ridedeck.settings.dashboardOutput"] as? Int == 2)
        precondition(store.values(for: second)["ridedeck.settings.dashboardOutput"] as? Int == 9)
        store.remove(vehicleID: first)
        precondition(store.values(for: first).isEmpty)
        precondition(store.values(for: second)["ridedeck.settings.dashboardOutput"] as? Int == 9)
        let spring = CfmotoProfile.adaptiveCfmoto.scoped(to: first, variant: 2)
        let otherSpring = CfmotoProfile.adaptiveCfmoto.scoped(to: second, variant: 2)
        precondition(spring.defaultEncodingSize.height == 516, "A fresh PXC profile must use an even CarPlay canvas")
        defaults.set(800, forKey: "cfmotoMediaWidth")
        defaults.set(386, forKey: "cfmotoMediaHeight")
        precondition(spring.negotiatedDisplaySize(defaults: defaults) == nil, "Do not borrow another instrument's legacy size")
        spring.saveNegotiatedDisplaySize(width: 800, height: 386, defaults: defaults)
        precondition(spring.negotiatedDisplaySize(defaults: defaults)?.width == 800)
        precondition(otherSpring.negotiatedDisplaySize(defaults: defaults) == nil)
        print("四种安装方向、任意姿态左倾校准与车辆独立设置测试通过")
    }

    private static func require<T>(_ value: T?) throws -> T {
        guard let value else { throw NSError(domain: "RidePreferencesSmoke", code: 1) }
        return value
    }
}
