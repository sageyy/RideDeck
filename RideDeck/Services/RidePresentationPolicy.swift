import Foundation

/// Limits UI fan-out, not Core Motion/GPS sampling, statistics, or draft persistence.
struct RideReadoutCadence {
    private var last: TimeInterval?
    private let interval: TimeInterval = 0.1

    mutating func shouldPublish(at now: TimeInterval, immediately: Bool = false) -> Bool {
        guard now.isFinite else { return false }
        if !immediately, let last, now >= last, now - last < interval { return false }
        last = now
        return true
    }
}

/// Exactly one map renderer is active while the HUD's map layer is visible.
enum RideMapPresentation: Equatable {
    case hidden, roads, offline

    init(hudVisible: Bool, inForeground: Bool, showingCarPlay: Bool, offline: Bool) {
        if !hudVisible || !inForeground || showingCarPlay { self = .hidden }
        else { self = offline ? .offline : .roads }
    }
}
