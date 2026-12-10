import Foundation

/// The faster feed is for instrument artwork only. Never hand it to the ride recorder.
enum DashboardSpeedArtwork: Equatable {
    case measured(Double)
    case unavailable

    var kph: Double? {
        if case .measured(let value) = self { return value }
        return nil
    }
}

enum DashboardSpeedSource: String {
    case responsiveGPS = "display-GPS"
    case recordingGPS = "recording-GPS"
}

struct DashboardSpeedFix {
    let source: DashboardSpeedSource
    let timestamp: TimeInterval
    let kph: Double
    let speedAccuracyKPH: Double
    let horizontalAccuracy: Double
    let latitude: Double
    let longitude: Double

    func distance(to other: Self) -> Double {
        // Local displacement, in meters; wrap longitude for the antimeridian.
        let radians = Double.pi / 180
        let north = (other.latitude - latitude) * radians
        let east = (other.longitude - longitude).remainder(dividingBy: 360) * radians
            * cos((latitude + other.latitude) * radians / 2)
        return hypot(north, east) * 6_371_000
    }
}

struct DashboardSpeedReading {
    let kph: Double
    let source: DashboardSpeedSource
    let parked: Bool
    let expiresAt: TimeInterval

    func artwork(at now: TimeInterval) -> DashboardSpeedArtwork {
        // Signal loss is not evidence of stopping.
        now < expiresAt ? .measured(kph) : .unavailable
    }
}

struct DashboardSpeedFilter {
    static let maximumAge: TimeInterval = 2.8
    private static let futureTolerance: TimeInterval = 0.5
    private static let minimumParkTime: TimeInterval = 1.5
    private static let maximumParkAccuracy = 15.0

    private var latest: DashboardSpeedFix?
    private var latestResponsiveTime: TimeInterval?
    private var candidate: (anchor: DashboardSpeedFix, count: Int)?
    private var parked = false
    private var shown = 0.0

    mutating func accept(_ fix: DashboardSpeedFix, now: TimeInterval, uptime: TimeInterval) -> DashboardSpeedReading? {
        let age = now - fix.timestamp
        guard (-Self.futureTolerance...Self.maximumAge).contains(age),
              (0...1_000).contains(fix.kph), (0...10.8).contains(fix.speedAccuracyKPH),
              (0...65).contains(fix.horizontalAccuracy),
              (-90...90).contains(fix.latitude), (-180...180).contains(fix.longitude) else { return nil }
        if let latest, latest.timestamp > now + Self.futureTolerance { self = Self() } // wall-clock adjustment
        if fix.source == .responsiveGPS {
            latestResponsiveTime = max(latestResponsiveTime ?? fix.timestamp, fix.timestamp)
        } else if let latestResponsiveTime, fix.timestamp <= latestResponsiveTime + 0.12 {
            // Prefer the no-distance-filter stream for the same fix. A truly newer backup may take over.
            return nil
        }
        let gap = latest.map { fix.timestamp - $0.timestamp }
        if let gap, gap < 0.05 { return nil } // duplicate / late callbacks do not count as separate stop evidence
        let freshStart = gap.map { $0 > Self.maximumAge } ?? true
        if freshStart { candidate = nil; parked = false; shown = 0 }
        latest = fix

        let positionUsable = fix.horizontalAccuracy <= Self.maximumParkAccuracy
        let confidentCrawl = fix.kph >= 1.3 && fix.kph > 2 * fix.speedAccuracyKPH
        if parked, let anchor = candidate?.anchor {
            let displacement = anchor.distance(to: fix)
            let moving = fix.kph >= 4.3 || (positionUsable && fix.kph >= 1.3
                && (displacement > 2.2 || (confidentCrawl && displacement > 1.35)))
            if moving { candidate = nil; parked = false }
        }
        if !parked {
            if positionUsable && fix.kph <= 3.3 {
                if let prior = candidate {
                    let displacement = prior.anchor.distance(to: fix)
                    if displacement <= 1.35 && (!confidentCrawl || displacement <= 0.65) {
                        candidate = (prior.anchor, min(3, prior.count + 1))
                        parked = prior.count >= 2 && fix.timestamp - prior.anchor.timestamp >= Self.minimumParkTime
                    } else { candidate = (fix, 1) }
                } else { candidate = (fix, 1) }
            } else { candidate = nil }
        }

        if parked || fix.kph <= 0.55 || (shown < 0.75 && fix.kph < 1.35) {
            shown = 0
        } else if freshStart || shown - fix.kph >= 4 {
            shown = fix.kph
        } else {
            // Asymmetric EMA: modest acceleration smoothing, little inertia on the falling edge.
            let elapsed = gap ?? Self.maximumAge
            let tau = fix.kph < shown ? 0.08 : 0.28
            let weight = 1 - exp(-elapsed / tau)
            shown += (fix.kph - shown) * weight
        }
        return DashboardSpeedReading(kph: (shown * 10).rounded() / 10, source: fix.source,
                                     parked: parked, expiresAt: uptime + Self.maximumAge - max(0, age))
    }
}

/// Native output is frame-driven. Give it a short grace period without scheduling work on every frame.
struct DashboardSpeedDemand {
    static let idleGrace: TimeInterval = 3
    private var deadline: TimeInterval = 0

    mutating func renew(at now: TimeInterval) { deadline = now + Self.idleGrace }
    mutating func release() { deadline = 0 }
    func remaining(at now: TimeInterval) -> TimeInterval { max(0, deadline - now) }
}

/// A display session never requests its own location authorization. Only an already-running
/// When In Use session may keep its dedicated feed after the app goes to the background.
enum DashboardSpeedSamplingAccess: Equatable {
    enum Authorization: Equatable { case none, whenInUse, always }
    case stopped, recordingOnly, dedicated

    static func resolve(hasDemand: Bool, authorization: Authorization, isBackground: Bool,
                        allowsBackground: Bool, isRunning: Bool) -> Self {
        guard hasDemand, authorization != .none, !isBackground || allowsBackground else { return .stopped }
        if isBackground && authorization == .whenInUse && !isRunning { return .recordingOnly }
        return .dedicated
    }
}
