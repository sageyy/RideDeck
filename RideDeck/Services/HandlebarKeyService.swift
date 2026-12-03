import UIKit

/// 复用 CarWithin 的 iOS 媒体键接收；学习签名和动作只使用 RideDeck 的车辆档案。
final class HandlebarKeyService: NSObject {
    static let shared = HandlebarKeyService()

    private let capture = HandlebarMediaCapture.shared
    private var carPlayActive = false
    private var activeVehicleID: UUID?
    private var onLearned: ((HandlebarKey, String) -> Void)?
    private(set) var learningKey: HandlebarKey?
    var isLearning: Bool { learningKey != nil }

    private var pendingPress: (key: HandlebarKey, timestamp: TimeInterval, id: UUID, work: DispatchWorkItem)?
    private var lastPress: (key: HandlebarKey, timestamp: TimeInterval)?

    private override init() {
        super.init()
        capture.onLog = { [weak self] message in self?.log(message) }
        capture.onEvent = { [weak self] event in self?.receiveMedia(event) ?? false }
        NotificationCenter.default.addObserver(self, selector: #selector(refresh),
                                               name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    func setCarPlayActive(_ active: Bool) {
        if !active { resetPresses() }
        carPlayActive = active
        refresh()
    }

    @objc func refresh() {
        let vehicle = VehicleStore.shared.selectedVehicle
        if activeVehicleID != vehicle.id {
            activeVehicleID = vehicle.id
            resetPresses()
        }
        let exclusive = carPlayActive && vehicle.isCfmoto && HandlebarInputPolicy.needsExclusiveMedia(in: vehicle)
        let volume = carPlayActive && vehicle.isCfmoto && [("volumeUp", HandlebarKey.up), ("volumeDown", .down)]
            .contains { signal, fallback in
                guard let key = HandlebarInputPolicy.key(for: signal, in: vehicle, fallback: fallback) else { return false }
                return vehicle.handlebarAction(for: key) != .none ||
                    HandlebarInputPolicy.doubleKey(for: key).map { vehicle.handlebarAction(for: $0) != .none } == true
            }
        capture.learnsSinglePresses = isLearning
        // 音量键本身不需要独占音频；只有学习或绑定播放/切歌的车辆需要独占。
        capture.needsMediaSession = capture.takesOverSession && (isLearning || exclusive)
        if isLearning || volume || exclusive {
            if capture.isRunning { capture.refreshNowPlaying() } else { capture.start() }
        } else if capture.isRunning {
            capture.stop()
        }
    }

    func beginLearning(_ key: HandlebarKey, onLearned: @escaping (HandlebarKey, String) -> Void) {
        guard HandlebarInputPolicy.learnableKeys.contains(key) else { return }
        resetPresses()
        learningKey = key
        self.onLearned = onLearned
        refresh()
        log("开始学习\(key.title)，请单按一次手把按键")
    }

    func cancelLearning() {
        guard isLearning else { return }
        learningKey = nil
        onLearned = nil
        resetPresses()
        refresh()
        log("已取消学习")
    }

    private func learn(_ signature: String, description: String) -> Bool {
        guard let key = learningKey else { return false }
        let completion = onLearned
        learningKey = nil
        onLearned = nil
        resetPresses()
        log("已学习\(key.title) → \(description)")
        completion?(key, signature)
        refresh()
        return true
    }

    func deliverInstrumentEvent(_ event: HandlebarKeyEvent) {
        guard !HandlebarKeyStore.isSessionEvent(event) else { return }
        let signature = "pxc:\(event.command):0:\(event.payload.base64EncodedString())"
        if learn(signature, description: String(format: "仪表命令 0x%08X", event.command)) { return }
        guard let vehicle = activeCfmoto,
              let key = HandlebarInputPolicy.key(for: signature, in: vehicle) else { return }
        registerInstrumentPress(key)
    }

    private func receiveMedia(_ event: HandlebarKeyEvent) -> Bool {
        guard let media = HandlebarMediaKey(command: event.command) else { return false }
        let signal: String
        let fallback: HandlebarKey?
        let double: Bool
        switch media {
        case .volumeUp, .volumeUpDouble:
            (signal, fallback, double) = ("volumeUp", .up, media == .volumeUpDouble)
        case .volumeDown, .volumeDownDouble:
            (signal, fallback, double) = ("volumeDown", .down, media == .volumeDownDouble)
        case .play, .pause, .togglePlayPause:
            (signal, fallback, double) = ("togglePlayPause", .set, false)
        case .nextTrack: (signal, fallback, double) = ("nextTrack", .downDouble, false)
        case .previousTrack: (signal, fallback, double) = ("previousTrack", .upDouble, false)
        }
        if isLearning { return !double && learn(signal, description: media.title) }
        guard let vehicle = activeCfmoto,
              let key = HandlebarInputPolicy.key(for: signal, in: vehicle, fallback: fallback) else { return false }
        if double {
            guard let gesture = HandlebarInputPolicy.doubleKey(for: key) else { return true }
            perform(gesture)
        } else {
            perform(key)
        }
        return true
    }

    private var activeCfmoto: Vehicle? {
        guard carPlayActive else { return nil }
        let vehicle = VehicleStore.shared.selectedVehicle
        return vehicle.isCfmoto ? vehicle : nil
    }

    /// 仪表直传的上、下键也按节奏合成双击，不再要求单独学习双击信号。
    private func registerInstrumentPress(_ key: HandlebarKey) {
        let now = ProcessInfo.processInfo.systemUptime
        if let lastPress, lastPress.key == key, now - lastPress.timestamp < HandlebarInputPolicy.repeatWindow { return }
        lastPress = (key, now)
        if let pending = pendingPress {
            pending.work.cancel()
            pendingPress = nil
            if HandlebarInputPolicy.isDoublePress(previous: pending.key, current: key, interval: now - pending.timestamp),
               let gesture = HandlebarInputPolicy.doubleKey(for: key) {
                perform(gesture)
                return
            }
            perform(pending.key)
        }
        guard let gesture = HandlebarInputPolicy.doubleKey(for: key),
              let vehicle = activeCfmoto, vehicle.handlebarAction(for: gesture) != .none else {
            perform(key)
            return
        }
        let id = UUID()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.pendingPress?.id == id else { return }
            self.pendingPress = nil
            self.perform(key)
        }
        pendingPress = (key, now, id, work)
        DispatchQueue.main.asyncAfter(deadline: .now() + HandlebarInputPolicy.doublePressWindow, execute: work)
    }

    private func resetPresses() {
        pendingPress?.work.cancel()
        pendingPress = nil
        lastPress = nil
        capture.resetPresses()
    }

    private func perform(_ key: HandlebarKey) {
        guard !isLearning, let vehicle = activeCfmoto else { return }
        let action = vehicle.handlebarAction(for: key)
        guard action != .none else { return }
        CarPlayService.shared.perform(handlebar: action)
        log("\(key.title) → \(action.title)")
    }

    private func log(_ message: String) {
        DiagnosticLogStore.shared.append("手把按键：\(message)")
    }
}
