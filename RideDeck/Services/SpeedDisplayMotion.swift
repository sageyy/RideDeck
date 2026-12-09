import Foundation

/// Display workload only; none of these profiles reconfigure location or the video stream.
enum SpeedDisplayMode: String, CaseIterable {
    case economy, smooth, direct

    init(storedValue: String?) {
        self = storedValue.flatMap(Self.init(rawValue:)) ?? .economy
    }

    var readoutInterval: TimeInterval { self == .smooth ? 0.125 : 0.25 }

    var frameInterval: TimeInterval {
        switch self {
        case .economy: return 1.0 / 12
        case .smooth: return 1.0 / 24
        case .direct: return 0
        }
    }
}

/// A bounded, display-only interpolation. Repeat samples don't restart it. No extrapolation,
/// and a stop or sharp deceleration takes effect on the next draw.
struct SpeedDisplayMotion {
    static let lifetime: TimeInterval = 0.75
    static let durationLimit: TimeInterval = 0.20
    static let gentleDropDuration: TimeInterval = 0.12
    static let stopThresholdKPH = 1.0
    static let quickDropKPH = 4.0
    static let minimumChangeKPH = 0.5

    let target: Double
    private let from: Double
    private let start: TimeInterval
    private let duration: TimeInterval
    private let mode: SpeedDisplayMode

    init(target: Double, at now: TimeInterval, mode: SpeedDisplayMode, previous: Self? = nil) {
        let speed = target.isFinite ? max(0, target) : 0
        let prior = previous.flatMap { $0.mode == mode ? $0 : nil }
        if let prior, prior.target == speed {
            self = prior
            return
        }
        let shown = prior?.intermediate(at: now) ?? prior?.target ?? speed
        self.target = speed
        from = shown
        start = now
        self.mode = mode
        if mode == .direct || speed <= Self.stopThresholdKPH || abs(speed - shown) < Self.minimumChangeKPH
            || max(shown, prior?.target ?? shown) - speed >= Self.quickDropKPH {
            duration = 0
        } else {
            duration = speed < shown ? Self.gentleDropDuration : Self.durationLimit
        }
    }

    /// `nil` means draw the real target normally, without allocating a transition bitmap.
    func intermediate(at now: TimeInterval) -> Double? {
        let elapsed = max(0, now - start)
        guard duration > 0, elapsed < duration else { return nil }
        let step = mode.frameInterval
        let part = (floor(elapsed / step) * step) / duration
        return from + (target - from) * part
    }
}
