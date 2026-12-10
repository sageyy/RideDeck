import Foundation

@main
struct DashboardSessionSpeedSmoke {
    static func main() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        var logs: [String] = []
        let speed = DashboardSessionSpeed { logs.append($0) }
        func fix(_ raw: Double, _ current: Double?, at time: TimeInterval, age: TimeInterval = 0,
                 source: String = "recording-GPS") {
            speed.observe(rawSpeed: raw, currentSpeed: current, sampledAt: start.addingTimeInterval(time - age),
                          receivedAt: start.addingTimeInterval(time), uptime: time, source: source)
        }

        fix(120, 120, at: 9)
        precondition(speed.sessionMaxSpeed == 0 && speed.currentSpeed == nil, "no peak before CarPlay connects")
        speed.connected(at: 10)
        fix(120, 120, at: 10.1, age: 1)
        precondition(speed.peakUpdatedAt == nil, "a new session must not import a cached GPS fix")
        fix(68, 68, at: 12)
        let firstPeakAt = speed.peakUpdatedAt
        precondition(firstPeakAt == start.addingTimeInterval(12))
        fix(0, 0, at: 14)
        precondition(speed.currentSpeed == 0 && speed.sessionMaxSpeed == 68, "stopping only zeroes the current reading")
        fix(42, 42, at: 16)
        precondition(speed.currentSpeed == 42 && speed.sessionMaxSpeed == 68 && speed.peakUpdatedAt == firstPeakAt)
        fix(90, 90, at: 17, age: 13)
        fix(.infinity, nil, at: 18)
        precondition(speed.sessionMaxSpeed == 68, "unavailable and stale readings cannot raise the peak")
        fix(0, 0, at: 600) // No displayed frames while locked/backgrounded; link is still connected.
        speed.connected(at: 601) // A duplicate ready event is not a new session.
        precondition(speed.sessionMaxSpeed == 68 && speed.currentSpeed == 0 && speed.peakUpdatedAt == firstPeakAt)

        speed.disconnected(at: 610, confirmed: false)
        fix(150, 150, at: 612)
        precondition(speed.sessionMaxSpeed == 68 && speed.currentSpeed == nil)
        speed.connected(at: 614)
        precondition(speed.sessionMaxSpeed == 68 && speed.peakUpdatedAt == firstPeakAt, "quick reconnect retains the peak")
        fix(108, 108, at: 615, age: 2)
        precondition(speed.sessionMaxSpeed == 68, "never count samples received from a disconnected interval")
        fix(74, 71, at: 616, source: "display-GPS")
        precondition(speed.currentSpeed == 71 && speed.sessionMaxSpeed == 74, "the measured peak and filtered current value are independent")
        precondition(speed.peakUpdatedAt == start.addingTimeInterval(616))

        speed.disconnected(at: 618, confirmed: true) // Manual stop or peer ends the whole session.
        precondition(speed.sessionMaxSpeed == 74, "don't reset until a confirmed connection starts again")
        speed.connected(at: 619)
        precondition(speed.sessionMaxSpeed == 0 && speed.currentSpeed == nil && speed.peakUpdatedAt == nil)
        fix(23, 23, at: 621)
        speed.disconnected(at: 625, confirmed: false)
        speed.disconnected(at: 630, confirmed: true) // User stops during a retry.
        speed.connected(at: 631)
        precondition(speed.sessionMaxSpeed == 0, "an explicit stop closes the retained session even during a retry")
        fix(15, 15, at: 632)
        speed.disconnected(at: 640, confirmed: false)
        speed.disconnected(at: 650, confirmed: false) // Failed retries must not extend the window.
        speed.connected(at: 640 + DashboardSessionSpeed.reconnectGrace)
        precondition(speed.sessionMaxSpeed == 0 && speed.peakUpdatedAt == nil, "sustained disconnect starts fresh")

        precondition(logs.contains { $0.contains("connected；新会话开始") })
        precondition(logs.contains { $0.contains("disconnected；链路中断") })
        precondition(logs.contains { $0.contains("短时恢复，保留会话最高车速") })
        precondition(logs.contains { $0.contains("rawSpeed=0.0；currentSpeed=0.0；sessionMaxSpeed=68.0；peakUpdatedAt=") })
        precondition(logs.contains { $0.contains("rawSpeed=74.0；currentSpeed=71.0；sessionMaxSpeed=74.0；peakUpdatedAt=") })
        print("仪表会话峰值、停车保持、信号恢复、断开清零与诊断测试通过")
    }
}
