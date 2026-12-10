import Foundation

/// Display-only statistics shared by receiver attempts in one logical CarPlay session.
/// Access on the main queue. Never changes the live speed pipeline or ride records.
final class DashboardSessionSpeed {
    static let reconnectGrace: TimeInterval = 15
    private let log: (String) -> Void
    private var connectedAt: TimeInterval?
    private var interruptedAt: TimeInterval?
    private var lastSampleLogAt: TimeInterval?
    private(set) var currentSpeed: Double?
    private(set) var sessionMaxSpeed = 0.0
    private(set) var peakUpdatedAt: Date?

    init(log: @escaping (String) -> Void) { self.log = log }

    func connected(at uptime: TimeInterval) {
        guard connectedAt == nil else { return }
        let resumed = interruptedAt.map { uptime - $0 < Self.reconnectGrace } ?? false
        connectedAt = uptime
        interruptedAt = nil
        lastSampleLogAt = nil
        if !resumed {
            sessionMaxSpeed = 0
            peakUpdatedAt = nil
        }
        log("[仪表车速] 状态=connected；\(resumed ? "短时恢复，保留会话最高车速" : "新会话开始")；\(peakDetails)")
    }

    func disconnected(at uptime: TimeInterval, confirmed: Bool) {
        // Don't slide the grace window with repeated failed attempts. A definitive stop may
        // still arrive while waiting for a retry and must close that logical session.
        guard connectedAt != nil || (confirmed && interruptedAt != nil) else { return }
        connectedAt = nil
        currentSpeed = nil
        interruptedAt = confirmed ? nil : uptime
        log("[仪表车速] 状态=disconnected；\(confirmed ? "会话已结束" : "链路中断，等待恢复")；\(peakDetails)")
    }

    func observe(rawSpeed: Double, currentSpeed: Double?, sampledAt: Date, receivedAt: Date,
                 uptime: TimeInterval, source: String) {
        let age = receivedAt.timeIntervalSince(sampledAt)
        // Existing location callbacks can deliver a cached fix when a new attempt starts.
        guard let connectedAt, (-1...12).contains(age), uptime - max(0, age) >= connectedAt else { return }
        let stopped = currentSpeed == 0 && (self.currentSpeed ?? 0) > 0
        self.currentSpeed = currentSpeed
        if (0...1_000).contains(rawSpeed), rawSpeed > sessionMaxSpeed {
            sessionMaxSpeed = rawSpeed
            peakUpdatedAt = receivedAt
        }
        // An existing GPS callback supplies every peak sample; diagnostic writes are coalesced.
        guard lastSampleLogAt.map({ uptime - $0 >= (stopped ? 1 : 5) }) ?? true else { return }
        lastSampleLogAt = uptime
        let shown = currentSpeed.map { String(format: "%.1f", $0) } ?? "—"
        log("[仪表车速] 来源=\(source)；rawSpeed=\(String(format: "%.1f", rawSpeed))；currentSpeed=\(shown)；\(peakDetails)（km/h）")
    }

    private var peakDetails: String {
        "sessionMaxSpeed=\(String(format: "%.1f", sessionMaxSpeed))；peakUpdatedAt=\(peakUpdatedAt?.ISO8601Format() ?? "—")"
    }
}
