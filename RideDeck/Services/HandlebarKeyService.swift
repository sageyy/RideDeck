import AVFoundation
import MediaPlayer
import UIKit

/// 手把媒体键通道：春风手把在 iPhone 上表现为音量键（上/下、双击上/下）和播放控制键（SET）。
/// 学习时记录按键对应的媒体事件，按车辆保存；CarPlay 运行期间按当前车辆的映射执行动作。
final class HandlebarKeyService: NSObject {
    static let shared = HandlebarKeyService()

    enum MediaKey: String {
        case volumeUp, volumeDown
        case volumeUpDouble, volumeDownDouble
        case togglePlayPause

        var title: String {
            switch self {
            case .volumeUp: return "上键（音量+）"
            case .volumeDown: return "下键（音量-）"
            case .volumeUpDouble: return "双击上键"
            case .volumeDownDouble: return "双击下键"
            case .togglePlayPause: return "SET 键（播放/暂停）"
            }
        }

        /// 未学习时按这个默认对应关系执行。
        var defaultKey: HandlebarKey {
            switch self {
            case .volumeUp: return .up
            case .volumeDown: return .down
            case .volumeUpDouble: return .upDouble
            case .volumeDownDouble: return .downDouble
            case .togglePlayPause: return .set
            }
        }
    }

    private let center = MPRemoteCommandCenter.shared()
    private var targets: [(MPRemoteCommand, Any)] = []
    private var observingVolume = false
    private var lastVolume: Float?
    private var lastVolumeAt = DispatchTime(uptimeNanoseconds: 0)
    /// 一次拨杆可能产生多个快速音量步进，窗口内视为同一次按压。
    private static let burstWindow: UInt64 = 180_000_000
    /// 双击窗口：先压住第一次按压，看是否有第二次。
    private static let doublePressWindow: TimeInterval = 0.35
    private var pendingPress: (key: MediaKey, work: DispatchWorkItem)?

    /// 音量固定在中点，避免到顶/到底后按键不再产生变化。
    private let pinnedVolume: Float = 0.5
    private var volumeHost: MPVolumeView?
    private var volumeSlider: UISlider?
    private var restoringVolume = false
    private var pinnedVolumeApplied = false
    private var retryWork: DispatchWorkItem?
    private var retryCount = 0
    private static let retryLimit = 20

    private var keepAlivePlayer: AVAudioPlayer?
    private var sessionHeld = false
    private var watchdog: Timer?
    private var publishedNowPlaying = false

    private var carPlayActive = false
    private(set) var isRunning = false
    private(set) var learningKey: HandlebarKey?

    /// 学习完成回调：按键 + 学到的媒体事件。
    var onLearned: ((HandlebarKey, String) -> Void)?
    var isLearning: Bool { learningKey != nil }

    func deliverInstrumentEvent(_ event: HandlebarKeyEvent) {
        guard !HandlebarKeyStore.isSessionEvent(event) else { return }
        let signature = "pxc:\(event.command):\(event.identifier):\(event.payload.base64EncodedString())"
        if let learning = learningKey {
            learningKey = nil
            onLearned?(learning, signature)
            refresh()
            return
        }
        guard carPlayActive else { return }
        let vehicle = VehicleStore.shared.selectedVehicle
        guard let key = HandlebarKey.allCases.first(where: { vehicle.handlebarSignature(for: $0) == signature }) else { return }
        CarPlayService.shared.perform(handlebar: vehicle.handlebarAction(for: key))
    }
    var onLog: ((String) -> Void)?

    private override init() { super.init() }

    // MARK: - 开关

    /// CarPlay 会话连接/断开时由 CarPlayService 调用。
    func setCarPlayActive(_ active: Bool) {
        carPlayActive = active
        refresh()
    }

    /// 车辆切换、学习完成或映射变化后重新判断是否需要接收按键。
    func refresh() {
        if shouldRun {
            start()
        } else {
            stop()
        }
    }

    private var shouldRun: Bool {
        if learningKey != nil { return true }
        guard carPlayActive else { return false }
        let vehicle = VehicleStore.shared.selectedVehicle
        // 只有春风车、且至少学习过一个按键时才占用媒体通道，避免影响没学按键的用户。
        return vehicle.isCfmoto && vehicle.hasLearnedHandlebarKey
    }

    func beginLearning(_ key: HandlebarKey) {
        learningKey = key
        start()
        log("开始学习\(key.title)，请按手把按键")
    }

    func cancelLearning() {
        guard learningKey != nil else { return }
        learningKey = nil
        log("已取消学习")
        refresh()
    }

    private func start() {
        guard !isRunning else { return }
        isRunning = true
        registerCommands()
        startObservingVolume()
        prepareVolumeControl()
        holdAudioSession()
        log("已开启手把媒体键接收")
    }

    private func stop() {
        guard isRunning else { return }
        isRunning = false
        for (command, target) in targets { command.removeTarget(target) }
        targets.removeAll()
        center.playCommand.isEnabled = false
        center.pauseCommand.isEnabled = false
        center.togglePlayPauseCommand.isEnabled = false
        stopObservingVolume()
        retryWork?.cancel()
        retryWork = nil
        pendingPress?.work.cancel()
        pendingPress = nil
        volumeHost?.removeFromSuperview()
        volumeHost = nil
        volumeSlider = nil
        pinnedVolumeApplied = false
        restoringVolume = false
        releaseAudioSession()
        log("已停止手把媒体键接收")
    }

    // MARK: - 媒体命令

    private func registerCommands() {
        let pairs: [(MPRemoteCommand, MediaKey)] = [
            (center.togglePlayPauseCommand, .togglePlayPause),
            (center.playCommand, .togglePlayPause),
            (center.pauseCommand, .togglePlayPause)
        ]
        for (command, key) in pairs {
            command.isEnabled = true
            let target = command.addTarget { [weak self] _ in
                guard let self else { return .success }
                let handle = {
                    guard self.isRunning else { return }
                    self.deliver(key)
                }
                if Thread.isMainThread { handle() } else { DispatchQueue.main.async(execute: handle) }
                return .success
            }
            targets.append((command, target))
        }
    }

    // MARK: - 音量键

    private func startObservingVolume() {
        guard !observingVolume else { return }
        let session = AVAudioSession.sharedInstance()
        lastVolume = session.outputVolume
        session.addObserver(self, forKeyPath: "outputVolume", options: [.new], context: nil)
        observingVolume = true
    }

    private func stopObservingVolume() {
        guard observingVolume else { return }
        observingVolume = false
        AVAudioSession.sharedInstance().removeObserver(self, forKeyPath: "outputVolume")
        lastVolume = nil
    }

    override func observeValue(forKeyPath keyPath: String?, of object: Any?,
                               change: [NSKeyValueChangeKey: Any]?, context: UnsafeMutableRawPointer?) {
        guard keyPath == "outputVolume", let value = change?[.newKey] as? Float else { return }
        DispatchQueue.main.async { [weak self] in self?.emitVolume(value) }
    }

    private func emitVolume(_ value: Float) {
        let previous = lastVolume
        lastVolume = value
        guard isRunning, !restoringVolume, let previous else { return }
        let delta = value - previous
        guard abs(delta) > 0.004 else { return }
        if volumeSlider == nil { scheduleVolumeRetry() }
        // 把自己写回中点造成的读数当成按键。
        if let slider = volumeSlider, abs(value - pinnedVolume) < 0.02, slider.value == pinnedVolume { return }
        let now = DispatchTime.now()
        guard now.uptimeNanoseconds &- lastVolumeAt.uptimeNanoseconds > Self.burstWindow else { return }
        lastVolumeAt = now
        registerPress(delta > 0 ? .volumeUp : .volumeDown)
        restoreVolume()
    }

    /// 同一方向 0.35s 内按两次算双击；单击等窗口结束再派发。
    private func registerPress(_ key: MediaKey) {
        if let pending = pendingPress {
            pending.work.cancel()
            pendingPress = nil
            if pending.key == key {
                deliver(key == .volumeUp ? .volumeUpDouble : .volumeDownDouble)
                return
            }
            deliver(pending.key)
        }
        let work = DispatchWorkItem { [weak self] in
            guard let self, let pending = self.pendingPress, pending.key == key else { return }
            self.pendingPress = nil
            self.deliver(key)
        }
        pendingPress = (key, work)
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.doublePressWindow, execute: work)
    }

    private func prepareVolumeControl() {
        guard isRunning else { return }
        if volumeSlider != nil {
            pinVolume()
            return
        }
        if volumeHost == nil {
            let view = MPVolumeView(frame: CGRect(x: -3000, y: -3000, width: 140, height: 40))
            view.alpha = 0.01
            guard let window = Self.hostWindow() else {
                scheduleVolumeRetry()
                return
            }
            window.addSubview(view)
            volumeHost = view
        }
        guard let host = volumeHost else { return }
        host.setNeedsLayout()
        host.layoutIfNeeded()
        volumeSlider = Self.slider(in: host)
        guard volumeSlider != nil else {
            scheduleVolumeRetry()
            return
        }
        retryCount = 0
        pinVolume()
    }

    private func scheduleVolumeRetry() {
        guard isRunning, volumeSlider == nil, retryWork == nil, retryCount < Self.retryLimit else { return }
        retryCount += 1
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.retryWork = nil
            guard self.isRunning, self.volumeSlider == nil else { return }
            self.prepareVolumeControl()
        }
        retryWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }

    private func pinVolume() {
        guard !pinnedVolumeApplied, let slider = volumeSlider else { return }
        pinnedVolumeApplied = true
        restoringVolume = true
        slider.value = pinnedVolume
        lastVolume = pinnedVolume
        lastVolumeAt = DispatchTime.now()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self else { return }
            self.restoringVolume = false
            self.lastVolume = AVAudioSession.sharedInstance().outputVolume
        }
    }

    /// 把音量调回中点，让下一次按键还能被检测到。
    private func restoreVolume() {
        guard let slider = volumeSlider else { return }
        slider.value = pinnedVolume
        lastVolume = pinnedVolume
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self, !self.restoringVolume else { return }
            self.lastVolume = AVAudioSession.sharedInstance().outputVolume
        }
    }

    private static func hostWindow() -> UIWindow? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.flatMap { $0.windows }.first { $0.isKeyWindow } ?? scenes.first?.windows.first
    }

    private static func slider(in view: UIView) -> UISlider? {
        for subview in view.subviews {
            if let slider = subview as? UISlider { return slider }
            if let found = slider(in: subview) { return found }
        }
        return nil
    }

    // MARK: - 媒体会话（SET 键需要）

    private func holdAudioSession() {
        guard keepAlivePlayer == nil else { return }
        guard !CarPlayAudio.isStreamingAudio else { return }
        BackgroundKeepAlive.prefersMixWithOthers = false
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [])
            try session.setActive(true)
            let player = try AVAudioPlayer(data: Self.silentWave())
            player.numberOfLoops = -1
            player.volume = 1
            _ = player.play()
            keepAlivePlayer = player
            sessionHeld = true
            NotificationCenter.default.addObserver(self,
                                                   selector: #selector(handleInterruption(_:)),
                                                   name: AVAudioSession.interruptionNotification,
                                                   object: nil)
            startWatchdog()
            publishNowPlaying()
        } catch {
            BackgroundKeepAlive.prefersMixWithOthers = true
            log("无法接管媒体会话：\(error.localizedDescription)")
        }
    }

    private func releaseAudioSession() {
        watchdog?.invalidate()
        watchdog = nil
        keepAlivePlayer?.stop()
        keepAlivePlayer = nil
        NotificationCenter.default.removeObserver(self, name: AVAudioSession.interruptionNotification, object: nil)
        clearNowPlaying()
        guard sessionHeld else { return }
        sessionHeld = false
        BackgroundKeepAlive.prefersMixWithOthers = true
        let session = AVAudioSession.sharedInstance()
        do {
            if BackgroundKeepAlive.holdsAudioSession {
                try session.setCategory(.playback, mode: session.mode,
                                        options: session.categoryOptions.union(.mixWithOthers))
            } else if session.category == .playback {
                try session.setActive(false, options: [.notifyOthersOnDeactivation])
            }
        } catch {
            log("释放媒体会话失败：\(error.localizedDescription)")
        }
    }

    private func startWatchdog() {
        guard watchdog == nil else { return }
        let timer = Timer(timeInterval: 3, repeats: true) { [weak self] _ in
            guard let self, self.isRunning else { return }
            guard let player = self.keepAlivePlayer, !player.isPlaying else { return }
            if player.play() { self.log("媒体会话静音播放已恢复") }
        }
        RunLoop.main.add(timer, forMode: .common)
        watchdog = timer
    }

    private func publishNowPlaying() {
        guard !publishedNowPlaying else { return }
        publishedNowPlaying = true
        var info = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
        info[MPNowPlayingInfoPropertyPlaybackRate] = 0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        MPNowPlayingInfoCenter.default().playbackState = .playing
    }

    private func clearNowPlaying() {
        guard publishedNowPlaying else { return }
        publishedNowPlaying = false
        MPNowPlayingInfoCenter.default().playbackState = .stopped
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    @objc private func handleInterruption(_ note: Notification) {
        guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        switch type {
        case .began: log("媒体会话被打断，手把按键暂时不可用")
        case .ended: log("媒体会话打断结束")
        @unknown default: break
        }
    }

    /// 一秒 8kHz 单声道 16bit 静音 WAV。
    private static func silentWave(seconds: Double = 1, sampleRate: Int = 8000) -> Data {
        let dataSize = Int(Double(sampleRate) * seconds) * 2
        var data = Data()
        func text(_ value: String) { data.append(contentsOf: Array(value.utf8)) }
        func put32(_ value: UInt32) { var v = value.littleEndian; withUnsafeBytes(of: &v) { data.append(contentsOf: $0) } }
        func put16(_ value: UInt16) { var v = value.littleEndian; withUnsafeBytes(of: &v) { data.append(contentsOf: $0) } }
        text("RIFF"); put32(UInt32(36 + dataSize)); text("WAVE")
        text("fmt "); put32(16); put16(1); put16(1)
        put32(UInt32(sampleRate)); put32(UInt32(sampleRate * 2)); put16(2); put16(16)
        text("data"); put32(UInt32(dataSize))
        data.append(Data(count: dataSize))
        return data
    }

    // MARK: - 派发

    private func deliver(_ key: MediaKey) {
        if let learning = learningKey {
            learningKey = nil
            log("已学习\(learning.title) → \(key.title)")
            onLearned?(learning, key.rawValue)
            refresh()
            return
        }
        guard carPlayActive else { return }
        let vehicle = VehicleStore.shared.selectedVehicle
        guard vehicle.isCfmoto else { return }
        let matched = HandlebarKey.allCases.first { vehicle.handlebarSignature(for: $0) == key.rawValue }
            ?? key.defaultKey
        let action = vehicle.handlebarAction(for: matched)
        guard action != .none else { return }
        log("\(key.title) → \(matched.title) → \(action.title)")
        CarPlayService.shared.perform(handlebar: action)
    }

    private func log(_ message: String) {
        onLog?(message)
        DiagnosticLogStore.shared.append("手把按键：\(message)")
    }
}
