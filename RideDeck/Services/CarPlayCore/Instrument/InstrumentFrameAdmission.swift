import Foundation

/// Limits compressed work before dispatching onto a transport queue. After dropping a
/// reference frame, wait for an IDR instead of passing on a dependent tail of the GOP.
final class InstrumentFrameAdmission: @unchecked Sendable {
    enum Decision { case accept, discard, requestIDR }
    private let lock = NSLock()
    private let maximumFrames: Int
    private let maximumBytes: Int
    private var frames = 0
    private var bytes = 0
    private var waitingForIDR = false

    init(maximumFrames: Int = 6, maximumBytes: Int = 6 * 1024 * 1024) {
        self.maximumFrames = maximumFrames; self.maximumBytes = maximumBytes
    }

    func reserve(bytes count: Int, keyframe: Bool) -> Decision {
        lock.withLock {
            guard count > 0 else { return .discard }
            guard frames < maximumFrames, count <= maximumBytes - bytes else {
                if waitingForIDR { return .discard }
                waitingForIDR = true
                return .requestIDR
            }
            guard !waitingForIDR || keyframe else { return .discard }
            waitingForIDR = false
            frames += 1; bytes += count
            return .accept
        }
    }

    func release(bytes count: Int) {
        lock.withLock { frames -= 1; bytes -= count }
    }
}
