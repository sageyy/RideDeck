import Foundation
import AVFoundation
import MediaPlayer
import UIKit

/// Physical keys exposed by instrument handlebars. The first four are the CFMOTO layout;
/// the rest are present on dashboards with a full D-pad and a separate confirm key.
/// Double presses are separate signals because the dash turns them into track keys.
enum HandlebarKeyID: String, CaseIterable, Codable, Identifiable {
    case up, down, upDouble, downDouble, left, right, back, confirm, set

    var id: String { rawValue }

    var title: String {
        switch self {
        case .up: CWL("上键")
        case .down: CWL("下键")
        case .upDouble: CWL("双击上键")
        case .downDouble: CWL("双击下键")
        case .left: CWL("左键")
        case .right: CWL("右键")
        case .back: CWL("返回键")
        case .confirm: CWL("确认键")
        case .set: CWL("SET 键")
        }
    }

    var symbol: String {
        switch self {
        case .up: "chevron.up"
        case .down: "chevron.down"
        case .upDouble: "chevron.up.2"
        case .downDouble: "chevron.down.2"
        case .left: "chevron.left"
        case .right: "chevron.right"
        case .back: "arrow.uturn.backward"
        case .confirm: "checkmark.circle"
        case .set: "gearshape"
        }
    }
}

/// Actions a handlebar key can trigger. `exitCarPlay` stops the local session instead of
/// sending a CarPlay HID event, because CarPlay has no public "leave app" control.
enum HandlebarKeyAction: String, CaseIterable, Codable {
    case none
    case knobPrevious, knobNext
    case previous, playPause, next
    case select, back, home, siri, hookSwitch
    case volumeUp, volumeDown
    case exitCarPlay

    var title: String {
        switch self {
        case .none: CWL("无动作")
        case .knobPrevious: CWL("上一项")
        case .knobNext: CWL("下一项")
        case .previous: CWL("上一曲")
        case .playPause: CWL("播放/暂停")
        case .next: CWL("下一曲")
        case .select: CWL("选择")
        case .back: CWL("返回")
        case .home: CWL("主页")
        case .siri: "Siri"
        case .hookSwitch: CWL("接听/挂断")
        case .volumeUp: CWL("音量+")
        case .volumeDown: CWL("音量-")
        case .exitCarPlay: CWL("退出 CarPlay")
        }
    }

    var symbol: String {
        switch self {
        case .none: "slash"
        case .knobPrevious: "chevron.up"
        case .knobNext: "chevron.down"
        case .previous: "backward.fill"
        case .playPause: "playpause.fill"
        case .next: "forward.fill"
        case .select: "smallcircle.filled.circle"
        case .back: "chevron.backward"
        case .home: "house.fill"
        case .siri: "mic.fill"
        case .hookSwitch: "phone.fill"
        case .volumeUp: "speaker.wave.2.fill"
        case .volumeDown: "speaker.wave.1.fill"
        case .exitCarPlay: "rectangle.portrait.and.arrow.right"
        }
    }

    var carPlayControl: CarPlayControl? {
        switch self {
        case .knobPrevious: .knobPrevious
        case .knobNext: .knobNext
        case .previous: .previous
        case .playPause: .playPause
        case .next: .next
        case .select: .select
        case .back: .back
        case .home: .home
        case .siri: .siri
        case .hookSwitch: .hookSwitch
        case .volumeUp: .volumeUp
        case .volumeDown: .volumeDown
        case .none, .exitCarPlay: nil
        }
    }
}

/// An unparsed PXC control frame. Key codes are learned from the instrument itself instead of
/// being hard-coded, so different models can reuse the same configuration UI.
struct HandlebarKeyEvent: Equatable {
    let command: UInt32
    let identifier: UInt32
    let payload: Data
}

/// Keys the iPhone handles itself: handlebars that pair over Bluetooth send ordinary media
/// commands (play/pause, next/previous) and volume changes, and those never reach the PXC or
/// iAP2 link. They are captured through the media remote channel instead.
enum HandlebarMediaKey: UInt8, CaseIterable {
    case play = 1
    case pause
    case togglePlayPause
    case nextTrack
    case previousTrack
    case volumeUp
    case volumeDown
    /// Synthesised when the same volume key is pressed twice inside the double-press window.
    case volumeUpDouble
    case volumeDownDouble

    /// "MK" prefix keeps media events apart from real PXC command numbers.
    static let namespace: UInt32 = 0x4D4B_0000

    var command: UInt32 { Self.namespace | UInt32(rawValue) }

    init?(command: UInt32) {
        guard command & 0xFFFF_FF00 == Self.namespace else { return nil }
        self.init(rawValue: UInt8(command & 0xFF))
    }

    var title: String {
        switch self {
        case .play: CWL("播放")
        case .pause: CWL("暂停")
        case .togglePlayPause: CWL("播放/暂停键")
        case .nextTrack: CWL("下一曲键")
        case .previousTrack: CWL("上一曲键")
        case .volumeUp: CWL("音量+键")
        case .volumeDown: CWL("音量-键")
        case .volumeUpDouble: CWL("双击音量+键")
        case .volumeDownDouble: CWL("双击音量-键")
        }
    }

    /// The key this one turns into when pressed twice in a row.
    var doublePressKey: HandlebarMediaKey? {
        switch self {
        case .volumeUp: .volumeUpDouble
        case .volumeDown: .volumeDownDouble
        default: nil
        }
    }

    /// Double presses are synthesised by the capture channel, so they bind to a fixed key row
    /// instead of a learned signature.
    var doublePressBinding: HandlebarKeyID? {
        switch self {
        case .volumeUpDouble: .upDouble
        case .volumeDownDouble: .downDouble
        default: nil
        }
    }

    /// What an unbound key keeps doing, so learning never leaves a key dead.
    var fallbackAction: HandlebarKeyAction? {
        switch self {
        case .play, .pause, .togglePlayPause: .playPause
        case .nextTrack: .next
        case .previousTrack: .previous
        case .volumeUp, .volumeDown, .volumeUpDouble, .volumeDownDouble: nil
        }
    }

    var event: HandlebarKeyEvent {
        HandlebarKeyEvent(command: command, identifier: UInt32(rawValue), payload: Data([rawValue]))
    }
}

struct HandlebarKeySignature: Codable, Equatable {
    var command: UInt32
    var payloadPrefix: Data
    /// Some dashboards vary a counter in the payload; turning this off matches by command only.
    var matchPayload: Bool

    var mediaKey: HandlebarMediaKey? { HandlebarMediaKey(command: command) }

    var display: String {
        if let mediaKey { return CWL("媒体按键 · {1}", [mediaKey.title]) }
        let bytes = payloadPrefix.prefix(12).map { String(format: "%02x", $0) }.joined()
        let commandText = String(format: "0x%08x", command)
        guard matchPayload, !bytes.isEmpty else { return commandText }
        return commandText + " · " + bytes
    }

    func matches(_ event: HandlebarKeyEvent) -> Bool {
        guard command == event.command else { return false }
        guard matchPayload, !payloadPrefix.isEmpty else { return true }
        let count = min(payloadPrefix.count, event.payload.count)
        return payloadPrefix.prefix(count) == event.payload.prefix(count)
    }
}

struct HandlebarBinding: Codable, Equatable, Identifiable {
    var id: HandlebarKeyID
    var action: HandlebarKeyAction
    var signature: HandlebarKeySignature? = nil
    var updatedAt: Date? = nil

    var isLearned: Bool { signature != nil }
}

/// Persists per-key signatures and actions. Bindings without a learned signature are inert,
/// so the app never guesses a handlebar command and never reacts to unrelated PXC traffic.
final class HandlebarKeyStore {
    static let shared = HandlebarKeyStore()

    /// Events generated by the CarPlay session itself must never be learned as handlebar keys.
    private static let rejectedCommands: Set<UInt32> = [
        0xA000_0000,
        0x9000_AA00, 0x9000_AA02, 0x9000_AA05,
        0x9000_1D00, 0x9000_1D02, 0x9000_4300
    ]

    private let defaultsKey = "handlebarBindings_v1"
    private(set) var bindings: [HandlebarBinding] = []

    private init() {
        guard let data = UserDefaults.standard.data(forKey: defaultsKey),
              let saved = try? JSONDecoder().decode([HandlebarBinding].self, from: data),
              !saved.isEmpty else {
            bindings = Self.defaultBindings()
            return
        }
        var byID: [HandlebarKeyID: HandlebarBinding] = [:]
        for binding in saved where byID[binding.id] == nil { byID[binding.id] = binding }
        for binding in Self.defaultBindings() where byID[binding.id] == nil { byID[binding.id] = binding }
        var cleaned = false
        for id in HandlebarKeyID.allCases {
            guard let binding = byID[id], let command = binding.signature?.command,
                  Self.rejectedCommands.contains(command) else { continue }
            byID[id] = HandlebarBinding(id: id, action: binding.action, signature: nil, updatedAt: nil)
            cleaned = true
        }
        // Double presses are recognised from the volume keys, so an older build that stored the
        // single volume key for 双击上键/双击下键 is rewritten to the synthesised gesture.
        for id in [HandlebarKeyID.upDouble, .downDouble] {
            guard let binding = byID[id], let key = binding.signature?.mediaKey,
                  key == .volumeUp || key == .volumeDown else { continue }
            let sameDirection = (id == .upDouble) == (key == .volumeUp)
            let signature = sameDirection
                ? key.doublePressKey.map { HandlebarKeySignature(command: $0.command, payloadPrefix: Data(), matchPayload: false) }
                : nil
            byID[id] = HandlebarBinding(id: id, action: binding.action, signature: signature, updatedAt: binding.updatedAt)
            cleaned = true
        }
        bindings = HandlebarKeyID.allCases.compactMap { byID[$0] }
        if cleaned { persist() }
    }

    static func isSessionEvent(_ event: HandlebarKeyEvent) -> Bool {
        rejectedCommands.contains(event.command)
    }

    static func defaultBindings() -> [HandlebarBinding] {
        let actions: [HandlebarKeyID: HandlebarKeyAction] = [
            .up: .knobPrevious, .down: .knobNext,
            .upDouble: .previous, .downDouble: .next,
            .left: .previous, .right: .next,
            .back: .back, .confirm: .select, .set: .select
        ]
        return HandlebarKeyID.allCases.map { HandlebarBinding(id: $0, action: actions[$0] ?? .none, signature: nil, updatedAt: nil) }
    }

    var learnedCount: Int { bindings.filter(\.isLearned).count }

    /// Media capture is only switched on while something needs it (learning, or a learned media
    /// key), so users who never learn media keys keep their normal now-playing app.
    var hasMediaBinding: Bool {
        bindings.contains { $0.signature?.mediaKey != nil }
    }

    /// Play/pause and track keys need CarWithin to hold the session; volume keys do not.
    var hasExclusiveMediaBinding: Bool {
        bindings.contains { binding in
            guard let key = binding.signature?.mediaKey else { return false }
            switch key {
            case .play, .pause, .togglePlayPause, .nextTrack, .previousTrack: return true
            default: return false
            }
        }
    }

    func binding(_ id: HandlebarKeyID) -> HandlebarBinding {
        bindings.first { $0.id == id } ?? HandlebarBinding(id: id, action: .none)
    }

    func setAction(_ id: HandlebarKeyID, action: HandlebarKeyAction) {
        update(id) { $0.action = action }
    }

    func setMatchPayload(_ id: HandlebarKeyID, enabled: Bool) {
        update(id) { $0.signature?.matchPayload = enabled }
    }

    func learn(_ id: HandlebarKeyID, event: HandlebarKeyEvent) {
        let signature = HandlebarKeySignature(command: event.command,
                                              payloadPrefix: Data(event.payload.prefix(16)),
                                              matchPayload: true)
        update(id) { $0.signature = signature; $0.updatedAt = Date() }
    }

    func clear(_ id: HandlebarKeyID) {
        update(id) { $0.signature = nil; $0.updatedAt = nil }
    }

    func resetAll() {
        bindings = Self.defaultBindings()
        persist()
    }

    /// The most recently learned matching signature wins when two keys share a command.
    func match(_ event: HandlebarKeyEvent) -> HandlebarBinding? {
        bindings.filter { $0.signature?.matches(event) == true }
            .max { ($0.updatedAt ?? .distantPast) < ($1.updatedAt ?? .distantPast) }
    }

    private func update(_ id: HandlebarKeyID, _ change: (inout HandlebarBinding) -> Void) {
        guard let index = bindings.firstIndex(where: { $0.id == id }) else { return }
        change(&bindings[index])
        persist()
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(bindings) else { return }
        UserDefaults.standard.set(data, forKey: defaultsKey)
    }
}

/// Second capture channel for handlebars that never touch the PXC/iAP2 link: their keys arrive as
/// iOS media remote commands and hardware volume changes. Receiving them requires CarWithin to be
/// the now-playing app, so the channel only runs while a media key is being learned or already bound.
final class HandlebarMediaCapture: NSObject {
    static let shared = HandlebarMediaCapture()

    private let center = MPRemoteCommandCenter.shared()
    private let volumeKeyPath = "outputVolume"
    private var targets: [(MPRemoteCommand, Any)] = []
    private var observingVolume = false
    private var lastVolume: Float?
    private var lastVolumeAt = DispatchTime(uptimeNanoseconds: 0)
    private var lastVolumeKey: HandlebarMediaKey?
    /// One rocker detent can arrive as several rapid volume steps; anything inside this window is
    /// still the same physical press.
    private static let burstWindow = UInt64(HandlebarInputPolicy.repeatWindow * 1_000_000_000)
    /// The dash turns a double press into two volume steps, so the first press is held back briefly
    /// to see whether a second one follows.
    private static let doublePressWindow = HandlebarInputPolicy.doublePressWindow
    private var pendingPress: (key: HandlebarMediaKey, time: DispatchTime, id: UUID, work: DispatchWorkItem)?
    var learnsSinglePresses = false {
        didSet { if oldValue != learnsSinglePresses { resetPresses() } }
    }
    private var publishedNowPlaying = false
    private(set) var isRunning = false

    /// Hardware volume keys cannot be intercepted, and once the phone hits minimum or maximum the
    /// rocker stops producing changes at all. Pinning the level keeps every press detectable and
    /// stops the handlebar from touching the phone's own volume.
    private static let volumeLockKey = "handlebarVolumeLock_v1"
    var locksVolume: Bool {
        get {
            guard let stored = UserDefaults.standard.object(forKey: Self.volumeLockKey) as? Bool else { return true }
            return stored
        }
        set {
            UserDefaults.standard.set(newValue, forKey: Self.volumeLockKey)
            applyVolumeLock()
        }
    }
    /// Middle of the range: far enough from both ends that one press always changes the level.
    private let pinnedVolume: Float = 0.5
    private var volumeHost: MPVolumeView?
    private var volumeSlider: UISlider?
    private var keepAlivePlayer: AVAudioPlayer?
    private var watchdog: Timer?
    private var sessionHeld = false
    private var restoringVolume = false
    private var pinnedVolumeApplied = false
    /// 0.25 s apart, so a run of attempts lasts about five seconds.
    private static let volumeRetryLimit = 20
    private var volumeAttempts = 0
    private var volumeRetryWork: DispatchWorkItem?

    var onLog: ((String) -> Void)?
    /// Returns true when the event was used; unbound media keys keep their normal behaviour.
    var onEvent: ((HandlebarKeyEvent) -> Bool)?
    /// Play/pause and track keys only reach an app that holds the session exclusively. Mixing a
    /// silent loop is not enough: iOS keeps handing those commands to the music app. So the channel
    /// takes the session while it is needed and gives it back afterwards, which also pauses whatever
    /// the phone was playing, hence the switch.
    private static let sessionKey = "handlebarMediaSession_v1"
    var takesOverSession: Bool {
        get {
            guard let stored = UserDefaults.standard.object(forKey: Self.sessionKey) as? Bool else { return true }
            return stored
        }
        set { UserDefaults.standard.set(newValue, forKey: Self.sessionKey) }
    }
    /// Set by the controller: true while learning or while a play/pause/track key is bound.
    var needsMediaSession = false {
        didSet {
            guard isRunning, needsMediaSession != oldValue else { return }
            if needsMediaSession {
                startMediaWatchdog()
                refreshNowPlaying()
            } else {
                releaseAudioSession()
            }
        }
    }

    func start() {
        guard Thread.isMainThread else { DispatchQueue.main.async { [weak self] in self?.start() }; return }
        guard !isRunning else { return }
        isRunning = true
        registerCommands()
        if needsMediaSession { startMediaWatchdog() }
        volumeAttempts = 0
        prepareVolumeControl()
        startObservingVolume()
        pinVolumeIfLocked()
        refreshNowPlaying()
        onLog?(CWL("开始接收媒体按键（音量与播放控制）"))
    }

    func stop() {
        guard Thread.isMainThread else { DispatchQueue.main.async { [weak self] in self?.stop() }; return }
        guard isRunning else { return }
        isRunning = false
        for (command, target) in targets { command.removeTarget(target) }
        targets.removeAll()
        center.playCommand.isEnabled = false
        center.pauseCommand.isEnabled = false
        center.togglePlayPauseCommand.isEnabled = false
        center.nextTrackCommand.isEnabled = false
        center.previousTrackCommand.isEnabled = false
        stopObservingVolume()
        volumeRetryWork?.cancel()
        volumeRetryWork = nil
        // The host is kept alive: iOS only builds the slider while the app is in the foreground, so
        // a reconnect in the background would never get a usable control if it were torn down here.
        restoringVolume = false
        pinnedVolumeApplied = false
        resetPresses()
        releaseAudioSession()
        clearNowPlaying()
        onLog?(CWL("已停止接收媒体按键"))
    }

    /// Play/pause and track keys only reach an app that holds the session exclusively. A mixing
    /// silent loop is not enough: iOS keeps handing those commands to the music app. So the channel
    /// takes the session while it is open, and gives it back when it closes.
    private func holdAudioSession() {
        guard keepAlivePlayer == nil else { return }
        guard !CarPlayAudio.isStreamingAudio else {
            onLog?(CWL("跳过媒体会话接管：CarPlay 音频正在输出"))
            return
        }
        let session = AVAudioSession.sharedInstance()
        // Taking the category back while another app is playing is what stops music the
        // moment the user presses play. Let that app keep focus until it stops by itself.
        guard !session.isOtherAudioPlaying else {
            BackgroundKeepAlive.prefersMixWithOthers = true
            onLog?(CWL("跳过媒体会话接管：其它音频正在播放"))
            return
        }
        BackgroundKeepAlive.prefersMixWithOthers = false
        do {
            try session.setCategory(.playback, mode: .default, options: [])
            try session.setActive(true)
            let player = try AVAudioPlayer(data: Self.silentWave())
            player.numberOfLoops = -1
            player.volume = 1
            _ = player.play()
            sessionHeld = true
            keepAlivePlayer = player
            NotificationCenter.default.addObserver(self, selector: #selector(handleInterruption(_:)),
                                                  name: AVAudioSession.interruptionNotification, object: nil)
            startMediaWatchdog()
            onLog?(CWL("已接管媒体会话：其它音频{1}播放", [session.isOtherAudioPlaying ? "正在" : "未"]))
        } catch {
            BackgroundKeepAlive.prefersMixWithOthers = true
            onLog?(CWL("无法占用媒体会话：{1}", [error.localizedDescription]))
        }
    }

    /// Route changes and the keep-alive player can stop the silent loop; without playback iOS stops
    /// treating CarWithin as the media app and the keys go back to the music app.
    private func startMediaWatchdog() {
        guard watchdog == nil else { return }
        let timer = Timer(timeInterval: 3, repeats: true) { [weak self] _ in
            guard let self, self.isRunning, self.needsMediaSession else { return }
            if AVAudioSession.sharedInstance().isOtherAudioPlaying {
                if self.keepAlivePlayer != nil { self.yieldAudioSession() }
                return
            }
            guard let player = self.keepAlivePlayer else {
                if !CarPlayAudio.isStreamingAudio { self.refreshNowPlaying() }
                return
            }
            guard !player.isPlaying else { return }
            if player.play() { self.onLog?(CWL("媒体会话静音播放已恢复")) }
        }
        RunLoop.main.add(timer, forMode: .common)
        watchdog = timer
    }

    private func releaseAudioSession() {
        watchdog?.invalidate()
        watchdog = nil
        keepAlivePlayer?.stop()
        keepAlivePlayer = nil
        NotificationCenter.default.removeObserver(self, name: AVAudioSession.interruptionNotification, object: nil)
        clearNowPlaying()
        // Only undo what this channel changed; CarPlay audio may own the session otherwise.
        guard sessionHeld else { return }
        sessionHeld = false
        BackgroundKeepAlive.prefersMixWithOthers = true
        let session = AVAudioSession.sharedInstance()
        do {
            if BackgroundKeepAlive.holdsAudioSession {
                // Never leave the keep-alive player holding exclusive focus.
                try session.setCategory(.playback, mode: session.mode, options: session.categoryOptions.union(.mixWithOthers))
            } else if session.category == .playback {
                try session.setActive(false, options: [.notifyOthersOnDeactivation])
            }
        } catch {
            onLog?(CWL("释放媒体会话失败：{1}", [error.localizedDescription]))
        }
    }

    /// Give focus back immediately when another app starts audio. The watchdog stays alive so the
    /// key channel can take over again once that audio ends; neither silent loop fights the music.
    private func yieldAudioSession() {
        keepAlivePlayer?.stop()
        keepAlivePlayer = nil
        sessionHeld = false
        BackgroundKeepAlive.prefersMixWithOthers = true
        clearNowPlaying()
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
        onLog?(CWL("其它音频正在播放，媒体按键通道让出音频焦点"))
    }

    @objc private func handleInterruption(_ note: Notification) {
        guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        switch type {
        case .began:
            onLog?(CWL("媒体会话被打断：按键暂时交给其它播放器"))
            if keepAlivePlayer != nil { yieldAudioSession() }
        case .ended: onLog?(CWL("媒体会话打断结束"))
        @unknown default: break
        }
    }

    /// One second of 8 kHz mono 16-bit silence with a minimal WAV header.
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

    /// Re-published when the app returns to the foreground, because media apps claim it back.
    /// Holding now-playing is what makes iOS deliver these keys to CarWithin instead of the music app.
    /// No title or artist is published: they only made CarPlay show a "CarWithin" banner.
    func refreshNowPlaying() {
        guard isRunning else { return }
        // iOS only builds the volume slider while the app is in the foreground, so the window is the
        // moment to look for it again, with or without a media takeover.
        volumeAttempts = 0
        prepareVolumeControl()
        pinVolumeIfLocked()
        guard needsMediaSession else { return }
        guard !AVAudioSession.sharedInstance().isOtherAudioPlaying else { return }
        // The takeover is skipped while CarPlay audio streams or music is playing, so retry on every refresh.
        if keepAlivePlayer == nil { holdAudioSession() }
        guard keepAlivePlayer != nil else { return }
        let session = AVAudioSession.sharedInstance()
        var info = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
        info.removeValue(forKey: MPMediaItemPropertyTitle)
        info.removeValue(forKey: MPMediaItemPropertyArtist)
        info.removeValue(forKey: MPMediaItemPropertyAlbumTitle)
        info[MPNowPlayingInfoPropertyPlaybackRate] = 0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        MPNowPlayingInfoCenter.default().playbackState = .playing
        publishedNowPlaying = true
        onLog?(CWL("媒体按键通道已登记：音频类别 {1}", [session.category.rawValue]))
    }

    /// Gives now-playing back so nothing of ours stays listed in CarPlay.
    private func clearNowPlaying() {
        guard publishedNowPlaying else { return }
        publishedNowPlaying = false
        MPNowPlayingInfoCenter.default().playbackState = .stopped
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    private func registerCommands() {
        let pairs: [(MPRemoteCommand, HandlebarMediaKey)] = [
            (center.playCommand, .play),
            (center.pauseCommand, .pause),
            (center.togglePlayPauseCommand, .togglePlayPause),
            (center.nextTrackCommand, .nextTrack),
            (center.previousTrackCommand, .previousTrack)
        ]
        for (command, key) in pairs {
            command.isEnabled = true
            let target = command.addTarget { [weak self] _ in
                guard let self else { return .success }
                // Media commands usually arrive on the main thread already; skipping the extra hop
                // keeps the handlebar → CarPlay action as short as possible.
                let handle: () -> Void = {
                    guard self.isRunning else { return }
                    self.deliver(key)
                }
                if Thread.isMainThread {
                    handle()
                } else {
                    DispatchQueue.main.async(execute: handle)
                }
                return .success
            }
            targets.append((command, target))
        }
    }

    /// The system volume can only be written through a live MPVolumeView slider; without one the
    /// keys stay observable but the level keeps drifting into the dead zones at both ends.
    private func prepareVolumeControl() {
        guard locksVolume else { return }
        if volumeSlider != nil {
            pinVolumeIfLocked()
            return
        }
        if volumeHost == nil {
            let view = MPVolumeView(frame: CGRect(x: -3000, y: -3000, width: 140, height: 40))
            view.alpha = 0.01
            guard let window = Self.hostWindow() else {
                onLog?(CWL("无法屏蔽音量：没有可用窗口"))
                scheduleVolumeControlRetry()
                return
            }
            window.addSubview(view)
            volumeHost = view
        }
        guard let host = volumeHost else { return }
        // The slider only exists after a layout pass. Force one on every attempt and keep the same
        // host: rebuilding it restarts the wait, so the slider would never get the chance to appear.
        host.setNeedsLayout()
        host.layoutIfNeeded()
        volumeSlider = Self.slider(in: host)
        guard volumeSlider != nil else {
            scheduleVolumeControlRetry()
            return
        }
        volumeAttempts = 0
        onLog?(CWL("已接管媒体音量：手把音量键不再改变手机音量"))
        pinVolumeIfLocked()
    }

    /// MPVolumeView builds its internal slider after a layout pass, which usually is not ready at
    /// the moment CarPlay starts; without it every volume key press stays applied, so keep asking
    /// while the same host stays in the window.
    private func scheduleVolumeControlRetry() {
        guard isRunning, locksVolume, volumeSlider == nil, volumeRetryWork == nil,
              volumeAttempts < Self.volumeRetryLimit else { return }
        volumeAttempts += 1
        if volumeAttempts == 1 { onLog?(CWL("无法屏蔽音量：系统尚未提供音量控件，正在重试")) }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.volumeRetryWork = nil
            guard self.isRunning, self.locksVolume, self.volumeSlider == nil else { return }
            self.prepareVolumeControl()
        }
        volumeRetryWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }

    private func teardownVolumeControl() {
        volumeRetryWork?.cancel()
        volumeRetryWork = nil
        volumeHost?.removeFromSuperview()
        volumeHost = nil
        volumeSlider = nil
        restoringVolume = false
        pinnedVolumeApplied = false
    }

    private func applyVolumeLock() {
        guard Thread.isMainThread else { DispatchQueue.main.async { [weak self] in self?.applyVolumeLock() }; return }
        guard isRunning else { return }
        if locksVolume {
            pinnedVolumeApplied = false
            volumeAttempts = 0
            prepareVolumeControl()
            pinVolumeIfLocked()
        } else {
            teardownVolumeControl()
            onLog?(CWL("已关闭音量屏蔽：手把音量键将改变手机音量"))
        }
    }

    private func pinVolumeIfLocked() {
        guard locksVolume, !pinnedVolumeApplied, let slider = volumeSlider else { return }
        pinnedVolumeApplied = true
        restoringVolume = true
        slider.value = pinnedVolume
        lastVolume = pinnedVolume
        lastVolumeAt = DispatchTime.now()
        onLog?(CWL("媒体音量固定在 {1}", ["\(Int(pinnedVolume * 100))%"]))
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self else { return }
            self.restoringVolume = false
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

    private func startObservingVolume() {
        guard !observingVolume else { return }
        let session = AVAudioSession.sharedInstance()
        lastVolume = session.outputVolume
        session.addObserver(self, forKeyPath: volumeKeyPath, options: [.new], context: nil)
        observingVolume = true
    }

    private func stopObservingVolume() {
        guard observingVolume else { return }
        observingVolume = false
        AVAudioSession.sharedInstance().removeObserver(self, forKeyPath: volumeKeyPath)
        lastVolume = nil
    }

    override func observeValue(forKeyPath keyPath: String?, of object: Any?, change: [NSKeyValueChangeKey: Any]?, context: UnsafeMutableRawPointer?) {
        guard keyPath == volumeKeyPath, let value = change?[.newKey] as? Float else { return }
        DispatchQueue.main.async { [weak self] in self?.emitVolume(value) }
    }

    /// Hardware volume keys move the system volume, so a press is a level change we undo right away.
    private func emitVolume(_ value: Float) {
        let previous = lastVolume
        lastVolume = value
        guard isRunning, !restoringVolume, let previous else { return }
        let delta = value - previous
        guard abs(delta) > 0.004 else { return }
        // Without the slider the level cannot be undone, so a key press is a chance to look again.
        if locksVolume, volumeSlider == nil { scheduleVolumeControlRetry() }
        // Undoing our own level change reads back as a step towards the pinned level.
        if locksVolume, volumeSlider != nil, abs(value - pinnedVolume) < 0.02 { return }
        let now = DispatchTime.now()
        let key: HandlebarMediaKey = delta > 0 ? .volumeUp : .volumeDown
        let elapsed = now.uptimeNanoseconds &- lastVolumeAt.uptimeNanoseconds
        // 相反方向是另一实体键，不吞掉连续拨上、拨下；拒绝同方向过近的重复步进。
        if elapsed < Self.burstWindow, lastVolumeKey == key {
            restoreVolume()
            return
        }
        lastVolumeAt = now
        lastVolumeKey = key
        restoreVolume()
        registerPress(key, at: now)
    }

    /// Two presses of the same key inside the window are a double press; a lone press is delivered
    /// once the window closes.
    private func registerPress(_ key: HandlebarMediaKey, at time: DispatchTime) {
        if learnsSinglePresses { deliver(key); return }
        if let pending = pendingPress {
            pending.work.cancel()
            pendingPress = nil
            let interval = Double(time.uptimeNanoseconds &- pending.time.uptimeNanoseconds) / 1_000_000_000
            if pending.key == key, interval <= Self.doublePressWindow, let double = key.doublePressKey {
                deliver(double)
                return
            }
            deliver(pending.key)
        }
        guard isRunning else { return }
        let id = UUID()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.pendingPress?.id == id else { return }
            self.pendingPress = nil
            self.deliver(key)
        }
        pendingPress = (key, time, id, work)
        DispatchQueue.main.asyncAfter(deadline: time + Self.doublePressWindow, execute: work)
    }

    private func deliver(_ key: HandlebarMediaKey) {
        // Send first, log second: the log write and NSLog must not sit on the action's critical path.
        _ = onEvent?(key.event)
        onLog?(CWL("收到媒体键：{1}", [key.title]))
    }

    func resetPresses() {
        pendingPress?.work.cancel()
        pendingPress = nil
        lastVolumeAt = DispatchTime(uptimeNanoseconds: 0)
        lastVolumeKey = nil
    }

    /// Undo the level change so the next press is detectable again and the phone volume stays put.
    private func restoreVolume() {
        guard locksVolume, let slider = volumeSlider else { return }
        // `restoringVolume` stays off here: the second press of a double press arrives long before
        // the level settles, and the read-back of this write is caught by the pinned-level check.
        slider.value = pinnedVolume
        lastVolume = pinnedVolume
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self, !self.restoringVolume else { return }
            self.lastVolume = AVAudioSession.sharedInstance().outputVolume
        }
    }
}
