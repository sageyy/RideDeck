import Foundation

@main
struct RidePreferencesSmoke {
    static func main() throws {
        var cadence = RideReadoutCadence()
        precondition(cadence.shouldPublish(at: 5))
        precondition(!cadence.shouldPublish(at: 5.03))
        precondition(cadence.shouldPublish(at: 5.04, immediately: true), "暂停等状态变化不等 UI 刷新间隔")
        precondition(!cadence.shouldPublish(at: 5.08))
        precondition(cadence.shouldPublish(at: 5.15))
        precondition(!cadence.shouldPublish(at: .nan))
        var regularReadouts = RideReadoutCadence()
        var count = 0
        for sample in 0..<30 where regularReadouts.shouldPublish(at: Double(sample) / 30) { count += 1 }
        precondition((8...10).contains(count), "只合并 UI 刷新，不降低采样频率")

        for visible in [false, true] {
            for foreground in [false, true] {
                for carPlay in [false, true] {
                    for offline in [false, true] {
                        let map = RideMapPresentation(hudVisible: visible, inForeground: foreground,
                                                      showingCarPlay: carPlay, offline: offline)
                        precondition(map == (visible && foreground && !carPlay ? (offline ? .offline : .roads) : .hidden))
                    }
                }
            }
        }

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
        // 右弯完整发生在两个整秒之间，旧的整秒取样看不到它。
        for preset in LeanMountPreset.allCases {
            for pitch in [0.0, .pi / 3, .pi / 2] {
                var filter = RideLeanFilter()
                var peaks = RideLeanPeaks()
                for frame in 0...60 {
                    let angle = (7...19).contains(frame) ? 26.0 : (37...52).contains(frame) ? -32.0 : 0
                    let gravity = rotateZ(rotateX(ridingGravity(angle), by: pitch),
                                          by: Double(preset.clockwiseQuarterTurns) * .pi / 2)
                    let reading = filter.sample(preset.signedAngle(to: gravity), signed: true, at: Double(frame) / 30)
                    peaks.observe(reading, moving: true)
                }
                precondition((24...26).contains(peaks.right), "短右倾需独立记录：\(preset.title)")
                precondition((30...32).contains(peaks.left), "短左倾需独立记录：\(preset.title)")
                precondition(peaks.maximum == peaks.left)
            }
        }
        var fallback = RideLeanPeaks(maximum: 12, left: 8, right: 9)
        fallback.observe(nil, moving: true)
        fallback.observe(RideLeanReading(magnitude: 65, signed: 65), moving: false)
        fallback.observe(RideLeanReading(magnitude: 18, signed: nil), moving: true)
        precondition(fallback.maximum == 18 && fallback.left == 8 && fallback.right == 9, "草稿累计不丢，参考角不推测左右")
        precondition(RideLeanPeaks.isMoving(speed: 5.0 / 3.6, accuracy: 10, age: 2))
        precondition(!RideLeanPeaks.isMoving(speed: 0, accuracy: 10, age: 0))
        precondition(!RideLeanPeaks.isMoving(speed: 10, accuracy: 10, age: 12))
        precondition(RideLeanRecordingPolicy.includes(magnitude: 12, threshold: 0), "0 表示全部记录")
        precondition(!RideLeanRecordingPolicy.includes(magnitude: 19.9, threshold: 20))
        precondition(RideLeanRecordingPolicy.includes(magnitude: 20, threshold: 20))
        precondition(!RideLeanPeaks.isMoving(speed: 10, accuracy: -1, age: 0))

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
            var peaks = RideLeanPeaks()
            [leftReading, rightReading].forEach { peaks.observe(RideLeanReading(magnitude: abs($0), signed: $0), moving: true) }
            precondition(abs(peaks.left - 20) < 0.01 && abs(peaks.right - 26) < 0.01)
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
        let auto = VehicleProjectionLayout(preferences: store.values(for: first))
        precondition(auto.canvas(width: 480, height: 720, maxSide: 3840) == (480, 720),
                     "Automatic mode must keep the RT150E portrait canvas unchanged")
        precondition(auto.canvas(width: 896, height: 768, maxSide: 3840) == (896, 768))
        store.set("portrait", forKey: VehicleProjectionLayout.orientationKey, vehicleID: first)
        store.set("7:6", forKey: VehicleProjectionLayout.aspectKey, vehicleID: first)
        let layout = VehicleProjectionLayout(preferences: store.values(for: first))
        precondition(layout.orientation == .portrait && layout.aspect == .nearSquare)
        precondition(layout.canvas(width: 896, height: 768, maxSide: 3840) == (768, 896))
        precondition(layout.canvas(width: 448, height: 384, maxSide: 3840) == (384, 448),
                     "Switching from the preset to the negotiated NS150LA size must keep the manual orientation")
        precondition(layout.aspect.title(for: layout.orientation) == "6:7")
        precondition(VehicleProjectionLayout(preferences: store.values(for: second)) == auto)
        let horizontal = VehicleProjectionLayout(orientation: .landscape)
        precondition(horizontal.canvas(width: 480, height: 720, maxSide: 3840) == (720, 480))
        let portrait = VehicleProjectionLayout(orientation: .portrait)
        precondition(portrait.canvas(width: 1920, height: 1080, maxSide: 1920) == (1080, 1920))
        let match = VehicleProjectionLayout(aspect: .nearSquare)
        precondition(match.canvas(width: 448, height: 384, maxSide: 3840) == (448, 384))
        let invalid = VehicleProjectionLayout(preferences: [VehicleProjectionLayout.aspectKey: "bad"])
        precondition(invalid == auto)
        for aspect in VehicleProjectionLayout.Aspect.allCases {
            for (width, height) in [(448, 384), (800, 480), (480, 720), (3840, 2160)] {
                let size = VehicleProjectionLayout(orientation: .portrait, aspect: aspect)
                    .canvas(width: width, height: height, maxSide: 3840)
                precondition(size.width >= 320 && size.height <= 3840 && size.height >= size.width)
                precondition(size.width.isMultiple(of: 2) && size.height.isMultiple(of: 2))
                precondition(size.width * size.height <= width * height, "Changing aspect must not increase the rendering load")
            }
        }
        let spring = CfmotoProfile.adaptiveCfmoto.scoped(to: first, variant: 2)
        let otherSpring = CfmotoProfile.adaptiveCfmoto.scoped(to: second, variant: 2)
        precondition(spring.defaultEncodingSize.height == 516, "A fresh PXC profile must use an even CarPlay canvas")
        defaults.set(800, forKey: "cfmotoMediaWidth")
        defaults.set(386, forKey: "cfmotoMediaHeight")
        precondition(spring.negotiatedDisplaySize(defaults: defaults) == nil, "Do not borrow another instrument's legacy size")
        spring.saveNegotiatedDisplaySize(width: 800, height: 386, defaults: defaults)
        precondition(spring.negotiatedDisplaySize(defaults: defaults)?.width == 800)
        precondition(otherSpring.negotiatedDisplaySize(defaults: defaults) == nil)
        print("四种安装方向、左右倾角峰值、自定义校准、UI 刷新与车辆独立设置测试通过")
    }

    private static func require<T>(_ value: T?) throws -> T {
        guard let value else { throw NSError(domain: "RidePreferencesSmoke", code: 1) }
        return value
    }
}
