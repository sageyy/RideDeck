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
        testResponsiveFilter()
        testStopAndCrawl()
        testSourceAndExpiry()
        testSamplingLifecycle()
        print("车速显示过渡、高灵敏滤波、停车、定位来源与采样启停测试通过")
    }

    private static func fix(_ filter: inout DashboardSpeedFilter, _ time: Double, _ kph: Double,
                            north: Double = 0, horizontalAccuracy: Double = 4, speedAccuracy: Double = 2,
                            source: DashboardSpeedSource = .responsiveGPS, delay: Double = 0) -> DashboardSpeedReading? {
        let timestamp = 1_000 + time
        let sample = DashboardSpeedFix(source: source, timestamp: timestamp, kph: kph,
                                       speedAccuracyKPH: speedAccuracy, horizontalAccuracy: horizontalAccuracy,
                                       latitude: north * 180 / (.pi * 6_371_000), longitude: 0)
        return filter.accept(sample, now: timestamp + delay, uptime: 100 + time + delay)
    }

    private static func testResponsiveFilter() {
        var filter = DashboardSpeedFilter()
        precondition(fix(&filter, 0, 10)?.kph == 10, "the first valid fix is displayed immediately")
        let rise = fix(&filter, 0.2, 20)!.kph
        precondition((15...16).contains(rise), "acceleration is smoothed, not delayed by a separate animation")
        let fall = fix(&filter, 0.4, 12)!.kph
        precondition((12...12.4).contains(fall), "falling edge has higher weight")
        precondition(fix(&filter, 0.6, 7)?.kph == 7, "a hard brake takes effect on this reading")
        precondition(fix(&filter, 1.0, 0.4)?.kph == 0)
        precondition(fix(&filter, 1.2, 1.0)?.kph == 0, "very low noise does not bounce the displayed zero")
    }

    private static func testStopAndCrawl() {
        var stationary = DashboardSpeedFilter()
        _ = fix(&stationary, 0, 25)
        precondition(fix(&stationary, 1.0, 2.9)?.parked == false)
        precondition(fix(&stationary, 1.01, 2.9) == nil, "duplicates are not stop evidence")
        precondition(fix(&stationary, 1.4, 2.3, north: 0.3)?.parked == false)
        precondition(fix(&stationary, 1.8, 2.5, north: 0.1)?.parked == false, "need sustained evidence as well as three fixes")
        let stopped = fix(&stationary, 2.6, 2.6, north: 0.5)!
        precondition(stopped.parked && stopped.kph == 0, "stationary 2–3 km/h noise must clear")
        precondition(fix(&stationary, 2.8, 1.4, north: 0.4)?.kph == 0, "stationary jitter stays at zero")
        let moving = fix(&stationary, 3.0, 2.8, north: 1.8, speedAccuracy: 0.35)!
        precondition(!moving.parked && moving.kph > 1, "credible displacement releases the stop hold while crawling")

        var threeFixes = DashboardSpeedFilter()
        _ = fix(&threeFixes, 0, 2.9)
        precondition(fix(&threeFixes, 1.6, 2.1)?.parked == false, "two slow fixes are not enough")
        precondition(fix(&threeFixes, 2.4, 2.6)?.kph == 0)
        let afterGap = fix(&threeFixes, 5.5, 2.6)!
        precondition(!afterGap.parked && afterGap.kph == 2.6, "an old stationary streak cannot survive an expired feed")

        var crawl = DashboardSpeedFilter()
        for i in 0...5 {
            let reading = fix(&crawl, Double(i) * 0.8, 2.8, north: Double(i) * 0.62, speedAccuracy: 0.35)!
            precondition(!reading.parked && reading.kph > 2, "don't clamp actual low-speed motion to zero")
        }
        var poorPosition = DashboardSpeedFilter()
        for i in 0...5 {
            precondition(fix(&poorPosition, Double(i), 2.7, horizontalAccuracy: 24)?.parked == false,
                         "an inaccurate position is not enough to confirm a stop")
        }
    }

    private static func testSourceAndExpiry() {
        var filter = DashboardSpeedFilter()
        precondition(fix(&filter, 0, 11, source: .recordingGPS)?.source == .recordingGPS)
        precondition(fix(&filter, 0.1, 12)?.source == .responsiveGPS)
        precondition(fix(&filter, 0.16, 12, source: .recordingGPS) == nil, "keep the lower-latency stream on nearby fixes")
        precondition(fix(&filter, 0.05, 11, delay: 0.3) == nil, "a late callback cannot reverse the feed")
        precondition(fix(&filter, 0.2, 12, speedAccuracy: -1) == nil)
        precondition(fix(&filter, 0.3, 12, horizontalAccuracy: 70) == nil)
        precondition(fix(&filter, 0.35, .nan) == nil)
        precondition(fix(&filter, 0.4, -1) == nil)
        precondition(fix(&filter, 0.45, 12, delay: 3) == nil)
        precondition(fix(&filter, 0.49, 12, delay: -1) == nil)
        let backup = fix(&filter, 0.5, 22, source: .recordingGPS, delay: 1.5)!
        precondition(backup.source == .recordingGPS, "a fresher valid recording fix can take over")
        precondition(backup.artwork(at: 103) == .measured(backup.kph))
        precondition(backup.artwork(at: 103.31) == .unavailable, "age is counted from the fix, not its delivery")
    }

    private static func testSamplingLifecycle() {
        var demand = DashboardSpeedDemand()
        precondition(demand.remaining(at: 10) == 0)
        demand.renew(at: 10)
        demand.renew(at: 12)
        precondition(demand.remaining(at: 13) == 2 && demand.remaining(at: 15) == 0)
        demand.renew(at: 16)
        demand.release()
        precondition(demand.remaining(at: 16) == 0, "hiding the last viewer or turning off speed releases demand")

        typealias Access = DashboardSpeedSamplingAccess
        func access(_ authorization: Access.Authorization, demand: Bool = true,
                    background: Bool = false, allowed: Bool = true, running: Bool = false) -> Access {
            Access.resolve(hasDemand: demand, authorization: authorization, isBackground: background,
                           allowsBackground: allowed, isRunning: running)
        }
        precondition(access(.always, demand: false, running: true) == .stopped)
        precondition(access(.none, running: true) == .stopped)
        precondition(access(.whenInUse, allowed: false) == .dedicated)
        precondition(access(.whenInUse, background: true) == .recordingOnly)
        precondition(access(.whenInUse, background: true, running: true) == .dedicated)
        precondition(access(.always, background: true) == .dedicated)
        precondition(access(.always, background: true, allowed: false, running: true) == .stopped)
    }
}
