import Foundation

@main
struct SpeedDisplaySmoke {
    static func main() {
        precondition(SpeedDisplayMode(storedValue: nil) == .economy)
        precondition(SpeedDisplayMode(storedValue: "unknown") == .economy)
        precondition(SpeedDisplayMode(storedValue: "smooth") == .smooth)
        precondition(SpeedDisplayMode.economy.readoutInterval == 0.25)
        precondition(SpeedDisplayMode.smooth.readoutInterval == 0.125)
        precondition(SpeedDisplayMode.economy.frameInterval == 2 * SpeedDisplayMode.smooth.frameInterval)
        precondition(SpeedDisplayMode.direct.frameInterval == 0)

        let start = SpeedDisplayMotion(target: 10, at: 0, mode: .economy)
        precondition(start.target == 10 && start.intermediate(at: 0) == nil, "first show uses the real reading")
        let speed = SpeedDisplayMotion(target: 20, at: 1, mode: .economy, previous: start)
        precondition(speed.intermediate(at: 1) == 10)
        precondition(speed.intermediate(at: 1.09).map { $0 > 10 && $0 < 20 } == true)
        precondition(speed.intermediate(at: 1.15) == speed.intermediate(at: 1.09), "reuse between animation frames")
        precondition(speed.intermediate(at: 1.17).map { $0 > speed.intermediate(at: 1.09)! } == true)
        precondition(speed.intermediate(at: 1.201) == nil, "finish within 200 ms")

        let same = SpeedDisplayMotion(target: 20, at: 1.18, mode: .economy, previous: speed)
        precondition(same.intermediate(at: 1.201) == nil, "repeated readings don't restart a transition")
        let faster = SpeedDisplayMotion(target: 30, at: 1.09, mode: .economy, previous: speed)
        precondition(faster.intermediate(at: 1.09) == speed.intermediate(at: 1.09), "retarget continuously")
        let mild = SpeedDisplayMotion(target: 18, at: 2, mode: .economy, previous: speed)
        precondition(mild.intermediate(at: 2.09).map { $0 >= 18 && $0 < 20 } == true)
        precondition(mild.intermediate(at: 2.121) == nil)
        for value in [0.0, 1.0, 16.0] {
            let braking = SpeedDisplayMotion(target: value, at: 1.09, mode: .economy, previous: speed)
            precondition(braking.intermediate(at: 1.09) == nil && braking.target == value, "brake/stop never trails")
        }
        let jitter = SpeedDisplayMotion(target: 20.4, at: 2, mode: .economy, previous: speed)
        precondition(jitter.intermediate(at: 2) == nil, "sub-display movements don't spawn animation work")
        let invalid = SpeedDisplayMotion(target: .nan, at: 1, mode: .economy, previous: start)
        precondition(invalid.target == 0 && invalid.intermediate(at: 1) == nil)
        let direct = SpeedDisplayMotion(target: 50, at: 2, mode: .direct, previous: speed)
        precondition(direct.target == 50 && direct.intermediate(at: 2) == nil)
        let smoothStart = SpeedDisplayMotion(target: 10, at: 0, mode: .smooth)
        let smooth = SpeedDisplayMotion(target: 20, at: 1, mode: .smooth, previous: smoothStart)
        precondition(speed.intermediate(at: 1.05) == 10 && smooth.intermediate(at: 1.05)! > 10)
        let modeChanged = SpeedDisplayMotion(target: 20, at: 1, mode: .smooth, previous: speed)
        precondition(modeChanged.intermediate(at: 1) == nil, "a profile switch must not reuse old animation")
        print("车速显示过渡、节能默认值、帧上限和急减速测试通过")
    }
}
