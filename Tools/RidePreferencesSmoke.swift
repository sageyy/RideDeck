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
        precondition(LeanReference(upright: upright, left: gravity(-50)) == nil)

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
        print("Left-only lean calibration and isolated vehicle output preferences passed")
    }

    private static func require<T>(_ value: T?) throws -> T {
        guard let value else { throw NSError(domain: "RidePreferencesSmoke", code: 1) }
        return value
    }
}
