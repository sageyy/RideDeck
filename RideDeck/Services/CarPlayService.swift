import AVFoundation
import CoreLocation
import Network
import UIKit

extension Notification.Name {
    static let rideDeckCarUIRequested = Notification.Name("RideDeckCarUIRequested")
    static let carPlayDidFail = Notification.Name("RideDeckCarPlayDidFail")
    static let leanCalibrationDisplayChanged = Notification.Name("RideDeckLeanCalibrationDisplayChanged")
}

/// Session intent (including waiting/retrying) is separate from a listener and from Wi-Fi/BLE.
/// All state changes run on the main queue. Each attempt owns its receiver and callback token.
final class CarPlayService {
    static let shared = CarPlayService()
    private let probe = SameDeviceProbe()
    private let controlBrowser = CarPlayControlBrowser()
    private let bluetooth = BLEBootstrap()
    private let keepAlive = BackgroundKeepAlive()
    private let pathMonitor = NWPathMonitor(requiredInterfaceType: .wifi)
    private var receiver: NativeReceiver?
    private var readoutOverlay: LargeReadoutOverlay?
    private let dashboardSpeed = DashboardSessionSpeed { DiagnosticLogStore.shared.append($0) }
    private var dashboardLocationObserver: NSObjectProtocol?
    private var attempt: UUID?
    private var identity: AccessoryIdentity?
    private var configuration: ReceiverConfiguration?
    private var instrumentVideoSize: CGSize?
    private var surface: H264Surface?
    private var pictureInPicture: CarPlayPictureInPicture?
    private var airPlayPlayer: AVPlayer?
    private var airPlayRoute: NSKeyValueObservation?
    private var airPlayItem: NSKeyValueObservation?
    private var retry: DispatchWorkItem?
    private var retryID: UUID?
    private var pollTimer: Timer?
    private var adaptationWork: DispatchWorkItem?
    private var primaryViewer: UUID?
    private var candidate: CarPlayNetwork?
    private var liveNetwork: CarPlayNetwork?
    private var networkLostAt: TimeInterval?
    private var firstFrameDeadline: TimeInterval?
    private var browserControlDeadline: TimeInterval?
    private var lastReceiverLog = "无"
    private var retryCount = 0
    private var manualJoinPending = false
    private var activeOutputSettings: VehicleOutputSettings?
    private var adaptationCount = 0
    private var skippedLocalVideo = false
    private var browserLightMode = false
    private var calibrationDisplayConnected = false
    private(set) var isRunning = false
    private(set) var isConnected = false
    private(set) var statusMessage = "未连接"
    private(set) var outputStatus = "未启动"
    private(set) var lastError: String?
    private(set) var currentScreen: CarScreen?
    private(set) var remoteTargets: [TDSCarKitReceiverBrowser.Target] = []
    private let remoteBrowser = TDSCarKitReceiverBrowser()
    var onRemoteTargets: (() -> Void)?
    var onStatus: ((Bool, String) -> Void)?
    private var settings: SettingsStore { .shared }
    private var wifi: InstrumentWiFiService { .shared }
    private var outputSettings: VehicleOutputSettings { activeOutputSettings ?? settings.vehicleOutput }
    private var mode: DashboardOutput { outputSettings.effectiveOutput }
    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }
    private var connectionMode: Int { outputSettings.connectionMode }
    private var canRun: Bool {
        UIApplication.shared.applicationState != .background || keepAlive.isRunning
            || (receiver != nil && pictureInPicture?.canKeepSessionInBackground == true)
    }

    private init() {
        probe.onLog = { DiagnosticLogStore.shared.append("[iAP2] \($0)") }
        bluetooth.onLog = { DiagnosticLogStore.shared.append("[蓝牙广播] \($0)") }
        controlBrowser.onLog = { DiagnosticLogStore.shared.append("[CarPlay] \($0)") }
        keepAlive.onLog = { DiagnosticLogStore.shared.append("[CarPlay] \($0)") }
        remoteBrowser.onTargets = { [weak self] targets in
            self?.remoteTargets = targets
            self?.onRemoteTargets?()
        }
        remoteBrowser.onLog = { DiagnosticLogStore.shared.append("[iPad] \($0)") }
        pathMonitor.pathUpdateHandler = { [weak self] _ in
            DispatchQueue.main.async {
                self?.wifi.refresh(force: true)
                self?.poll()
            }
        }
        pathMonitor.start(queue: DispatchQueue(label: "RideDeck.CarPlay.wifi"))
        for name in [Notification.Name.leanCalibrationStatusChanged, UIAccessibility.reduceMotionStatusDidChangeNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.refreshLeanCalibrationProjection()
            }
        }
        NotificationCenter.default.addObserver(forName: .rideDeckDashboardPresentationChanged, object: nil, queue: .main) { [weak self] note in
            guard let self, let overlay = self.readoutOverlay, note.object as? UUID == overlay.vehicleID else { return }
            let (presentation, speedMode, highSensitivity) = self.outputSettings.liveDashboardConfiguration()
            guard overlay.select(presentation, speedMode: speedMode, highSensitivitySpeed: highSensitivity) else { return }
            self.log("仪表显示切换：\(presentation.logTitle) / \(speedMode.rawValue)；车速模式=\(highSensitivity ? "高灵敏" : "低功耗")（不重连）")
            if self.mode == .browser { self.receiver?.refreshBrowserReadout() }
        }
        NotificationCenter.default.addObserver(forName: .rideDeckSettingsChanged, object: nil, queue: .main) { [weak self] note in
            guard let self else { return }
            let key = note.object as? String
            if key == SettingsStore.pictureInPictureKey {
                self.updatePictureInPictureConfiguration()
                return
            }
            guard self.isRunning else { return }
            if self.retryCount > 0, !self.settings.autoReconnectCarPlay {
                self.disconnect()
            } else if !self.settings.keepAliveCarPlay {
                self.keepAlive.stop()
                if !self.canRun { self.backgrounded() }
            } else if self.retryCount == 0 || self.settings.autoReconnectCarPlay {
                self.keepAlive.start()
            }
            if key == SettingsStore.keepAliveCarPlayKey { self.updatePictureInPictureConfiguration() }
        }
    }

    /// Lock-screen calibration needs a display that can actually show the card,
    /// and uses the existing background projection policy (no new keep-alive).
    var canGuideLeanCalibration: Bool {
        isRunning && isConnected && receiver != nil && calibrationDisplayConnected && canRun
    }

    private var instrumentShowsCalibration: Bool {
        mode.instrument && (mode != .motorcycle || outputSettings.projectionModel?.motorcycle?.transport != .kove800XEY)
    }

    private func setCalibrationDisplayConnected(_ connected: Bool) {
        guard calibrationDisplayConnected != connected else { return }
        calibrationDisplayConnected = connected
        NotificationCenter.default.post(name: .leanCalibrationDisplayChanged, object: nil)
    }

    private func refreshLeanCalibrationProjection() {
        guard let receiver else { return }
        let status = TelemetryService.shared.calibrationStatus
        let reduceMotion = UIAccessibility.isReduceMotionEnabled
        receiver.setLeanCalibrationStatus(status, reduceMotion: reduceMotion)
        if instrumentShowsCalibration {
            LeanCalibrationInstrumentOverlay.shared.update(status, reduceMotion: reduceMotion)
        }
    }

    func discoverReceivers() { remoteBrowser.start() }
    func stopDiscoveringReceivers() { remoteBrowser.stop() }

    private func log(_ message: String) { DiagnosticLogStore.shared.append("[CarPlay] \(message)") }
    private func setOutput(_ message: String) {
        guard outputStatus != message else { return }
        outputStatus = message
        DiagnosticLogStore.shared.append("[投屏] \(message)")
        NotificationCenter.default.post(name: .carPlayStatusChanged, object: nil)
    }

    /// HUD 的 CarPlay 画面层直接复用这个视图，触控由 H264Surface 回传给 receiver。
    var screenView: UIView {
        if surface == nil {
            let view = H264Surface(frame: .zero)
            view.backgroundColor = .black
            view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.onTouches = { [weak self] points in
                self?.receiver?.touches(source: "ridedeck-hud", points)
            }
            view.onKeyframeNeeded = { [weak self] reason in
                self?.receiver?.requestKeyFrame(reason: reason)
            }
            view.onFirstFrameEnqueued = { [weak self] in
                self?.pictureInPicture?.sourceMayBeReady()
            }
            surface = view
            // 画面层可能晚于 CarPlay 会话创建，主动要一帧关键帧，避免黑屏等待。
            receiver?.requestKeyFrame(reason: "RideDeck 画面层初始化")
        }
        return surface!
    }

    func connect(joinWiFi: Bool = true) {
        guard !isRunning else { return }
        lastError = nil
        guard let identity = (try? AccessoryIdentityStore.load()) ?? (try? AccessoryIdentityStore.loadFromBundle()) else {
            fail("缺少有效的 MFi 身份，请从设置导入后重试")
            return
        }
        if connectionMode == 2 && outputSettings.remoteReceiverID == nil {
            fail("请先在输出设置中发现并选择同一 Wi-Fi 下的 iPad 接收端")
            return
        }
        self.identity = identity
        activeOutputSettings = settings.vehicleOutput.snapshot()
        manualJoinPending = joinWiFi
        if connectionMode == 2 && remoteTargets.isEmpty { discoverReceivers() }
        if connectionMode == 0 { InstrumentBluetoothService.shared.connectIfBound() }
        isRunning = true
        retryCount = 0; adaptationCount = 0; browserLightMode = false
        primaryViewer = nil
        currentScreen = mode == .browser && outputSettings.followDashboardScreen ? CarScreenStore.preferred(vehicleID: outputSettings.vehicleID) : nil
        if settings.keepAliveCarPlay { keepAlive.start() }
        UIApplication.shared.isIdleTimerDisabled = true
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.poll() }
        RunLoop.main.add(timer, forMode: .common); pollTimer = timer
        wifi.refresh(force: true)
        setStatus(false, "正在检查仪表 Wi-Fi…")
        poll()
    }

    func toggle() { isRunning ? disconnect() : connect() }

    func disconnect() {
        log("手动停止 CarPlay")
        stop()
        lastError = nil
        setStatus(false, "未连接")
    }

    func foregrounded() {
        InstrumentBluetoothService.shared.refresh()
        wifi.refresh(force: true)
        guard isRunning else { return }
        if settings.keepAliveCarPlay { keepAlive.start() }
        if skippedLocalVideo {
            receiver?.setLocalVideoEnabled(true)
            surface?.resumeAfterBackground(skippedFrames: true)
            receiver?.requestKeyFrame(reason: "回到前台")
            skippedLocalVideo = false
        }
        pictureInPicture?.returnedToForeground()
        setNightMode(from: outputSettings.carPlayAppearance)
        poll()
    }

    func resigningActive() {
        guard isRunning else { return }
        if settings.keepAliveCarPlay { keepAlive.start() }
        pictureInPicture?.awaitAutomaticStart()
    }

    func backgrounded() {
        guard isRunning else { return }
        if settings.keepAliveCarPlay { keepAlive.start() }
        guard canRun else {
            endAttempt()
            if settings.autoReconnectCarPlay { setStatus(false, "已进入后台，回到前台后继续连接") }
            else { stop(); setStatus(false, "后台保持未开启，已停止") }
            return
        }
        if pictureInPicture?.canKeepSessionInBackground != true && mode != .airPlay {
            skippedLocalVideo = true
            receiver?.reduceBackgroundLoad()
        }
    }

    private func poll() {
        wifi.refresh()
        guard isRunning, canRun, retryID == nil else { return }
        let target = outputSettings.outputAddress(for: mode)
        let sameSubnetTarget = connectionMode == 0 && mode.instrument ? target : ""
        let network = CarPlayNetwork.resolve(address: wifi.address, observedSSID: wifi.currentSSID ?? wifi.verifiedSSID,
                                             boundSSID: wifi.ssid, target: sameSubnetTarget,
                                             requiresSSID: connectionMode != 1)
        if attempt != nil {
            if let liveNetwork, network != liveNetwork {
                if networkLostAt == nil { networkLostAt = now }
                if let since = networkLostAt, now - since >= 2 {
                    recover("仪表 Wi-Fi 或本机地址已变化")
                }
            } else { networkLostAt = nil }
            if mode == .browser, connectionMode == 0,
               let deadline = browserControlDeadline, now >= deadline {
                // Keep the reason available to browsers that connect after the grace period too.
                browserControlDeadline = nil
                receiver?.announceBrowserControlDelay()
            }
            if let deadline = firstFrameDeadline, now >= deadline { recover("等待 CarPlay 画面超时：\(lastReceiverLog)") }
            return
        }
        // Read the real SSID before advertising when permissions allow. Require a stable IP across two reads.
        guard let network, !wifi.isLookingUp || (wifi.currentSSID ?? wifi.verifiedSSID) != nil else {
            candidate = nil
            let hasKnownMismatch = wifi.currentSSID.map { !wifi.ssid.isEmpty && $0 != wifi.ssid } ?? false
            if network == nil, !wifi.isLookingUp, manualJoinPending || settings.autoJoinDashboardWiFi,
               UIApplication.shared.applicationState == .active {
                wifi.joinIfNeeded(userInitiated: false)
                manualJoinPending = false
            }
            let hint = wifi.address == nil || hasKnownMismatch || !sameSubnetTarget.isEmpty
                ? "等待仪表 Wi-Fi：请连接正确热点并等待分配 IP"
                : "已连接 Wi-Fi，但未读到名称；请授权精确定位或在车辆页填写 SSID"
            setStatus(false, hint)
            return
        }
        if connectionMode == 2, !remoteTargets.contains(where: { $0.deviceID == outputSettings.remoteReceiverID }) {
            setStatus(false, "正在等待已绑定的 iPad 接收端…")
            return
        }
        guard candidate == network else { candidate = network; return }
        manualJoinPending = false
        startAttempt(network)
    }

    private func startAttempt(_ network: CarPlayNetwork) {
        guard isRunning, attempt == nil, let identity else { return }
        var config = ReceiverConfiguration(name: "RideDeck", address: network.address,
            ssid: network.ssid, password: network.ssid == wifi.ssid && !wifi.isOpen ? wifi.password : "",
            wifiChannel: wifi.channel, deviceID: ReceiverConfiguration.persistentDeviceID())
        if connectionMode == 2 {
            guard let target = remoteTargets.first(where: { $0.deviceID == outputSettings.remoteReceiverID }) else {
                fail("找不到之前选择的 iPad 接收端，请重新选择"); return
            }
            config = ReceiverConfiguration(name: target.name, address: target.address, ssid: config.ssid,
                password: config.password, port: target.port, wifiChannel: config.wifiChannel,
                audioEnabled: false, deviceID: target.deviceID)
        } else {
            let plan = displayPlan(for: currentScreen)
            config.width = plan.width; config.height = plan.height; config.maxFPS = plan.fps
            config.videoCodec = plan.codec
            config.widthPhysicalMM = ReceiverConfiguration.iconSizes[safe: outputSettings.iconSizeIndex]?.widthMM ?? CarPlayInfo.defaultWidthPhysicalMM
            config.rightHandDrive = outputSettings.rightHandDrive
            config.oemIconPNG = Self.vehicleButtonIcon; config.oemIconLabel = "RideDeck"
            let route = outputSettings.audioRouteIndex
            config.audioEnabled = outputSettings.carPlayAudioEnabled && route != 1 && !mode.instrument && mode != .airPlay && mode != .carLife
            if mode == .cfmoto, outputSettings.projectionModel?.needsCarPlayAudio == true { config.audioEnabled = true }
            config.browserAudio = config.audioEnabled && route == 2 && mode == .browser
            config.sendLegacyWiFiConfiguration = mode == .browser && connectionMode == 0
            mode.configure(&config, settings: outputSettings)
            if mode.instrument, let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first {
                let rotation: Int
                switch scene.interfaceOrientation {
                case .landscapeRight: rotation = 3
                case .portrait: rotation = 0
                case .portraitUpsideDown: rotation = 2
                default: rotation = 1
                }
                let bounds = scene.screen.nativeBounds
                config.tailingPhoneInfo = TailingPhoneInfo(package: Bundle.main.bundleIdentifier ?? "RideDeck",
                    versionCode: Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0") ?? 0,
                    model: UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone", systemVersion: UIDevice.current.systemVersion,
                    width: Int(bounds.width), height: Int(bounds.height), rotation: rotation)
            }
        }
        do { try config.validate(requiresLocalAddress: connectionMode != 2, requiresWiFiCredentials: connectionMode != 1) }
        catch { fail(error.localizedDescription); return }
        let token = UUID()
        attempt = token; configuration = config; liveNetwork = network; lastReceiverLog = "无"
        if connectionMode == 0 { InstrumentBluetoothService.shared.connectIfBound() }
        setStatus(false, "正在启动 CarPlay…")
        log("启动 \(connectionMode == 2 ? "iPad 发送" : mode.title)，\(config.width)×\(config.height)@\(config.maxFPS)，Wi-Fi「\(config.ssid)」，回连 \(config.address):\(config.port)")
        bindProbe(token)
        if connectionMode == 2 {
            probe.start(configuration: config, identity: identity, expectsLocalControl: false)
            return
        }
        if outputSettings.supportsLargeReadout {
            let (presentation, speedMode, highSensitivity) = outputSettings.liveDashboardConfiguration()
            readoutOverlay = LargeReadoutOverlay(vehicleID: outputSettings.vehicleID, presentation: presentation,
                                                 sidebarOnRight: config.rightHandDrive, speedMode: speedMode,
                                                 highSensitivitySpeed: highSensitivity, speedSession: dashboardSpeed)
            log("仪表初始显示：\(presentation.logTitle)；车速模式=\(highSensitivity ? "高灵敏" : "低功耗")")
        }
        let receiver = NativeReceiver()
        self.receiver = receiver
        bind(receiver, token: token)
        let sameDeviceBrowser = mode == .browser && connectionMode == 0
        receiver.onListening = { [weak self] port, pairingID in
            guard let self, self.attempt == token, var live = self.configuration else { return }
            live.port = port
            live.carPlayPairingID = pairingID
            if self.connectionMode == 1 {
                self.setStatus(false, "正在广播 iPad 接收端，等待 iPhone…")
                if !live.ssid.isEmpty {
                    self.bluetooth.start(configuration: live)
                } else {
                    self.setOutput("Wi-Fi 名称不可用，已开启局域网发现；填写 SSID 后可使用蓝牙引导")
                }
            } else {
                self.firstFrameDeadline = self.now + 55
                if sameDeviceBrowser { self.browserControlDeadline = self.now + 12 }
                self.controlBrowser.start(inviteAddress: sameDeviceBrowser ? live.address : nil)
                self.probe.start(configuration: live, identity: identity)
            }
        }
        _ = screenView
        updatePictureInPictureConfiguration()
        // A session started in the background must keep feeding the layer when PiP owns it,
        // otherwise the system window stays on the frame captured before the connection.
        let keepsLocalVideo = pictureInPicture?.canKeepSessionInBackground == true
        skippedLocalVideo = UIApplication.shared.applicationState == .background && !keepsLocalVideo
        if mode.instrument || mode == .carLife || mode == .carLink { setOutput("正在连接\(outputSettings.outputTitle(for: mode))…") }
        if mode == .airPlay { setOutput("正在准备 AirPlay 画面…") }
        receiver.start(configuration: config, identity: identity, advertise: true,
                       waitForAirPlayPublication: sameDeviceBrowser, preferredViewer: primaryViewer,
                       readoutOverlay: readoutOverlay)
        refreshLeanCalibrationProjection()
        if skippedLocalVideo && mode != .airPlay { receiver.reduceBackgroundLoad() }
        setNightMode(from: outputSettings.carPlayAppearance)
        attachBMS()
    }

    private func bindProbe(_ token: UUID) {
        probe.onStage = { [weak self] stage in
            guard let self, self.attempt == token, !self.isConnected else { return }
            if self.connectionMode == 2, self.probe.hasRequestedSession {
                self.setStatus(false, "已向 iPad 请求 CarPlay，请在 iPad 查看画面")
            } else { self.setStatus(false, stage) }
        }
        probe.onFinished = { [weak self] message in
            guard let self, self.attempt == token, !self.isConnected else { return }
            self.recover(message)
        }
        probe.onRawPacket = { [weak self] packet in
            guard self?.attempt == token, HandlebarKeyService.shared.isLearning else { return }
            DiagnosticLogStore.shared.append("[手把/iAP2] session=\(packet.session), bytes=\(packet.payload.count)")
        }
        bluetooth.onFailure = { [weak self] message in
            guard self?.attempt == token else { return }
            self?.setOutput(message)
        }
    }

    private func bind(_ receiver: NativeReceiver, token: UUID) {
        if mode == .browser {
            receiver.onRemoteCalibrationViewer = { [weak self] available in
                guard let self, self.attempt == token else { return }
                self.setCalibrationDisplayConnected(available)
            }
        }
        receiver.onLog = { [weak self] message in
            guard let self, self.attempt == token else { return }
            self.lastReceiverLog = message
            DiagnosticLogStore.shared.append(message)
        }
        if mode.instrument {
            receiver.onInstrumentLink = { [weak self] connected in
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.attempt == token,
                          self.outputSettings.vehicleID == self.settings.vehicleOutput.vehicleID else { return }
                    if self.instrumentShowsCalibration { self.setCalibrationDisplayConnected(connected) }
                    if self.connectionMode == 0 { self.wifi.setInstrumentNetwork(connected ? self.liveNetwork : nil) }
                }
            }
        }
        receiver.onControlConnected = { [weak self] in
            guard let self, self.attempt == token else { return }
            self.browserControlDeadline = nil
            self.probe.didConnectControl()
            if !self.isConnected { self.setStatus(false, "控制连接已建立，等待 CarPlay 画面…") }
        }
        receiver.onFirstVideo = { [weak self] in
            guard let self, self.attempt == token else { return }
            self.firstFrameDeadline = nil; self.retryCount = 0; self.lastError = nil
            HandlebarKeyService.shared.setCarPlayActive(true)
            self.setStatus(true, "CarPlay 已连接")
        }
        receiver.onVideo = { [weak self] data, codec in
            guard let self, self.attempt == token else { return }
            do { try self.surface?.enqueue(accessUnit: data, codec: codec) }
            catch { self.log("本机画面解码：\(error.localizedDescription)") }
        }
        // The peer ended the full media session, rather than briefly losing a channel.
        // This ends only the peak's retention window; the existing recovery callback is unchanged.
        receiver.onPeerSessionTeardown = { [weak self] in
            guard let self, self.attempt == token else { return }
            self.disconnectDashboardSpeed(confirmed: true)
        }
        receiver.onCarPlayDisconnected = { [weak self] in
            guard self?.attempt == token else { return }
            self?.recover("CarPlay 会话已断开")
        }
        receiver.onFailure = { [weak self] in
            guard let self, self.attempt == token else { return }
            self.recover("接收服务启动失败：\(self.lastReceiverLog)")
        }
        receiver.onCarUIRequested = { [weak self] in
            guard self?.attempt == token else { return }
            NotificationCenter.default.post(name: .rideDeckCarUIRequested, object: nil)
        }
        let output: (String) -> Void = { [weak self] text in DispatchQueue.main.async { [weak self] in
                guard self?.attempt == token else { return }
                self?.setOutput(text)
            }
        }
        receiver.onCfmotoState = output; receiver.onZeehoState = output; receiver.onNinebotState = output
        receiver.onTailingState = output; receiver.onCarLifeState = output; receiver.onCarLinkState = output
        if mode == .browser { receiver.onVideoOutputState = output }
        receiver.onCfmotoConnectionFailed = { [weak self] in
            guard self?.attempt == token else { return }
            self?.recover("仪表投屏链路已断开")
        }
        receiver.onCfmotoMediaSize = { [weak self] width, height in
            guard let self, self.attempt == token else { return }
            self.instrumentVideoSize = CGSize(width: width, height: height)
            self.setOutput("仪表已连接，协商尺寸 \(width)×\(height)")
            self.scheduleAdaptation()
        }
        receiver.onBrowserDisplay = { [weak self] display, viewer in
            guard let self, self.attempt == token, self.mode == .browser, let display else { return }
            self.currentScreen = CarScreenStore.record(display, vehicleID: self.outputSettings.vehicleID)
            self.primaryViewer = viewer
            self.scheduleAdaptation()
        }
        receiver.onBrowserStruggling = { [weak self] _, reason in
            guard let self, self.attempt == token, self.mode == .browser,
                  self.outputSettings.browserPerformance == .auto, !self.browserLightMode else { return }
            self.browserLightMode = true
            self.restart("浏览器性能不足：\(reason)，降低画质后重连")
        }
        receiver.onAirPlayReady = { [weak self] id in
            guard self?.attempt == token else { return }
            self?.playAirPlay(id)
        }
        receiver.onHandlebarKey = { [weak self] event in
            // NativeReceiver 已在主线程派发。RideDeck 只使用当前车辆映射，不能回退到全局旧配置。
            if self?.attempt == token { HandlebarKeyService.shared.deliverInstrumentEvent(event) }
            return true
        }
        receiver.onRawProtocolFrame = { frame in
            if HandlebarKeyService.shared.isLearning { DiagnosticLogStore.shared.append("[手把/PXC] \(frame)") }
        }
    }

    private func recover(_ reason: String) {
        guard isRunning, retryID == nil else { return }
        log(reason)
        if !settings.autoReconnectCarPlay { fail(reason); return }
        endAttempt()
        retryCount += 1
        if settings.keepAliveCarPlay { keepAlive.start() }
        let delay = CarPlayNetwork.retryDelay(failures: retryCount)
        setStatus(false, "\(reason)；\(Int(delay)) 秒后自动重连")
        enqueueRetry(after: delay)
    }

    private func enqueueRetry(after delay: TimeInterval) {
        let id = UUID(); retryID = id
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.isRunning, self.retryID == id else { return }
            self.retryID = nil; self.retry = nil
            self.wifi.refresh(force: true)
            self.poll()
        }
        retry = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func endAttempt() {
        attempt = nil
        wifi.setInstrumentNetwork(nil)
        adaptationWork?.cancel(); adaptationWork = nil
        probe.stop(); bluetooth.stop(); controlBrowser.stop()
        readoutOverlay?.select(.off); readoutOverlay = nil
        LeanCalibrationInstrumentOverlay.shared.update(nil, reduceMotion: false)
        receiver?.stop(); receiver = nil
        setCalibrationDisplayConnected(false)
        airPlayItem = nil; airPlayRoute = nil; airPlayPlayer?.pause(); airPlayPlayer = nil
        pictureInPicture?.stop(); surface?.reset()
        liveNetwork = nil; candidate = nil; networkLostAt = nil
        firstFrameDeadline = nil; browserControlDeadline = nil; configuration = nil; instrumentVideoSize = nil
        skippedLocalVideo = false
        HandlebarKeyService.shared.setCarPlayActive(false)
        setOutput("未启动")
    }

    private func stop() {
        disconnectDashboardSpeed(confirmed: true)
        isRunning = false
        retryID = nil; retry?.cancel(); retry = nil
        pollTimer?.invalidate(); pollTimer = nil
        endAttempt()
        keepAlive.stop(); identity = nil; retryCount = 0
        activeOutputSettings = nil; currentScreen = nil
        InstrumentLinkEvidence.clear()
        InstrumentBluetoothService.shared.refresh()
        UIApplication.shared.isIdleTimerDisabled = false
    }

    private func fail(_ message: String) {
        stop()
        lastError = message
        setStatus(false, message)
        log(message)
        NotificationCenter.default.post(name: .carPlayDidFail, object: message)
    }

    private func setStatus(_ connected: Bool, _ message: String) {
        let linkChanged = isConnected != connected
        guard linkChanged || statusMessage != message else { return }
        isConnected = connected; statusMessage = message
        if linkChanged {
            if connected { connectDashboardSpeed() }
            else { disconnectDashboardSpeed(confirmed: false) }
        }
        onStatus?(connected, message)
        NotificationCenter.default.post(name: .carPlayStatusChanged, object: nil)
    }

    private func connectDashboardSpeed() {
        guard readoutOverlay != nil else { return }
        dashboardSpeed.connected(at: now)
        // Track the existing GPS fixes even when the current skin or video frame is hidden.
        dashboardLocationObserver = NotificationCenter.default.addObserver(
            forName: .rideLocationChanged, object: nil, queue: .main
        ) { [weak self] note in
            guard let self, let overlay = self.readoutOverlay, self.isConnected,
                  let locationService = note.object as? LocationService, !locationService.isDenied,
                  let fix = locationService.lastLocation, (0...65).contains(fix.horizontalAccuracy),
                  CLLocationCoordinate2DIsValid(fix.coordinate) else { return }
            let rawSpeed = fix.speed * 3.6
            let uptime = self.now
            let current = overlay.currentSpeedForDiagnostics(fallback: max(0, rawSpeed), at: uptime)
            self.dashboardSpeed.observe(rawSpeed: rawSpeed, currentSpeed: current, sampledAt: fix.timestamp,
                                        receivedAt: Date(), uptime: uptime, source: DashboardSpeedSource.recordingGPS.rawValue)
        }
    }

    private func disconnectDashboardSpeed(confirmed: Bool) {
        if let observer = dashboardLocationObserver {
            NotificationCenter.default.removeObserver(observer)
            dashboardLocationObserver = nil
        }
        dashboardSpeed.disconnected(at: now, confirmed: confirmed)
    }

    private func displayPlan(for screen: CarScreen?, using settings: VehicleOutputSettings? = nil)
        -> (width: Int, height: Int, fps: Int, codec: VideoCodec) {
        let outputSettings = settings ?? self.outputSettings
        let mode = outputSettings.effectiveOutput
        let base = automaticDisplayPlan(for: screen, using: outputSettings,
                                        lightMode: settings == nil && browserLightMode)
        guard mode.supportsProjectionLayout else { return base }
        let canvas = outputSettings.projectionLayout.canvas(width: base.width, height: base.height,
                                                            maxSide: mode.instrument || mode == .browser ? 3840 : 1920)
        return (canvas.width, canvas.height, base.fps, base.codec)
    }

    private func automaticDisplayPlan(for screen: CarScreen?, using outputSettings: VehicleOutputSettings,
                                      lightMode: Bool) -> (width: Int, height: Int, fps: Int, codec: VideoCodec) {
        let mode = outputSettings.effectiveOutput
        let cap = outputSettings.resolution
        if mode.pxc {
            let profile = outputSettings.pxcProfile(for: mode)
            let size = profile.negotiatedDisplaySize() ?? profile.defaultEncodingSize
            return (size.width, size.height, max(30, profile.fps), .h264)
        }
        if mode == .motorcycle, let profile = outputSettings.projectionModel?.motorcycle {
            return (profile.width, profile.height, 30, .h264)
        }
        if mode == .zxmoto || mode == .qianjiang { return (800, 400, 30, .h264) }
        if let profile = mode.zeeho {
            if profile == .zeehoSEPlus {
                let size = outputSettings.zeehoCanvas.size
                return (size.width, size.height, outputSettings.zeehoFrameRate.sourceFPS, .h264)
            }
            return (profile.preferredSize.width, profile.preferredSize.height, 30, .h264)
        }
        if let ninebot = mode.ninebot {
            return ninebot == .sevenInch ? (1024, 600, 30, .h264) : (848, 480, 30, .h264)
        }
        if mode == .tailing { return (800, 480, 30, .h264) }
        let follows = mode == .browser && outputSettings.followDashboardScreen
        let ratio = ReceiverConfiguration.aspectRatios[safe: outputSettings.aspectRatioIndex] ?? ReceiverConfiguration.aspectRatios[0]
        let target = follows ? screen : nil
        let widthLimit = mode == .browser ? 3840 : 1920, heightLimit = mode == .browser ? 3840 : 1080
        let area = lightMode ? min(cap.width * cap.height, 800 * 480) : cap.width * cap.height
        let fixedRatio = target.map { ReceiverConfiguration.AspectRatio(width: $0.width, height: $0.height) } ?? ratio
        let budget = target.map { min(area, $0.width * $0.height) } ?? area
        let size = ReceiverConfiguration.fixedDisplaySize(area: budget, ratio: fixedRatio, maxWidth: widthLimit, maxHeight: heightLimit)
        let fps = mode == .browser && !lightMode && (target?.refreshHz ?? 60) >= 45 ? 60 : 30
        return (size.0, size.1, fps, follows && !lightMode && target?.supportsH265 == true ? .h265 : .h264)
    }

    private func scheduleAdaptation() {
        guard adaptationCount < 2 else { return }
        adaptationWork?.cancel()
        let token = attempt
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.attempt == token, let live = self.configuration else { return }
            let plan = self.displayPlan(for: self.currentScreen)
            func near(_ a: Int, _ b: Int) -> Bool { abs(a - b) * 25 <= max(a, b) }
            guard !near(plan.width, live.width) || !near(plan.height, live.height)
                || plan.fps != live.maxFPS || plan.codec != live.videoCodec else { return }
            self.restart("适配仪表画面 \(plan.width)×\(plan.height)@\(plan.fps)")
        }
        adaptationWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
    }

    private func restart(_ reason: String) {
        guard isRunning, retryID == nil else { return }
        adaptationCount += 1
        log(reason); endAttempt()
        setStatus(false, "\(reason)，正在重连…")
        enqueueRetry(after: 1.5)
    }

    /// The editor uses the final overlay canvas, not a hard-coded 16:9
    /// approximation or a different vehicle's currently running session.
    func layoutPreview(for settings: VehicleOutputSettings)
        -> (size: CGSize, sourceSize: CGSize, videoInsets: UIEdgeInsets, rightHandDrive: Bool, liveView: UIView?) {
        let selectedOutput = settings.effectiveOutput
        let sameSession = receiver != nil && activeOutputSettings?.vehicleID == settings.vehicleID
            && mode == selectedOutput
        let effectiveSettings = sameSession ? outputSettings : settings
        let sourceSize: CGSize
        if sameSession, let config = configuration {
            sourceSize = CGSize(width: config.width, height: config.height)
        } else {
            let plan = displayPlan(for: CarScreenStore.preferred(vehicleID: settings.vehicleID), using: settings)
            sourceSize = CGSize(width: plan.width, height: plan.height)
        }
        let size: CGSize
        var videoInsets = UIEdgeInsets.zero
        if selectedOutput.pxc {
            let profile = effectiveSettings.pxcProfile(for: selectedOutput)
            let fallback = profile.negotiatedDisplaySize() ?? profile.defaultEncodingSize
            size = (sameSession ? instrumentVideoSize : nil) ?? CGSize(width: fallback.width, height: fallback.height)
        } else if let ninebot = selectedOutput.ninebot {
            size = ninebot.canvasSize
        } else if selectedOutput == .tailing {
            size = TailingOutput.canvasSize
        } else if selectedOutput == .motorcycle, effectiveSettings.projectionModel?.motorcycle?.transport == .kove24 {
            let profile = Kove800XProfile.touring
            size = CGSize(width: profile.width, height: profile.height)
            videoInsets = UIEdgeInsets(top: CGFloat(profile.topPadding), left: 0,
                                       bottom: CGFloat(profile.bottomPadding), right: 0)
        } else {
            size = sourceSize
        }
        let live = sameSession && isConnected && pictureInPicture?.canKeepSessionInBackground != true ? surface : nil
        return (size, sourceSize, videoInsets, effectiveSettings.rightHandDrive, live)
    }

    var displayDescription: String {
        if let config = configuration { return "\(config.width)×\(config.height)@\(config.maxFPS)" }
        let screen = currentScreen ?? CarScreenStore.preferred(vehicleID: outputSettings.vehicleID)
        let plan = displayPlan(for: screen)
        return "\(plan.width)×\(plan.height)@\(plan.fps)"
    }

    var browserURL: URL? {
        guard mode == .browser, let config = configuration, let port = config.videoOutputPort else { return nil }
        return URL(string: "http://\(config.address):\(port)")
    }

    private func playAirPlay(_ id: UUID) {
        guard let config = configuration, config.airPlayStreamID == id, let port = config.videoOutputPort,
              let url = URL(string: "http://\(config.address):\(port)/airplay/\(id.uuidString)/master.m3u8") else { return }
        let token = attempt
        let item = AVPlayerItem(url: url)
        let player = AVPlayer(playerItem: item)
        player.allowsExternalPlayback = true
        player.usesExternalPlaybackWhileExternalScreenIsActive = true
        airPlayPlayer = player
        airPlayRoute = player.observe(\.isExternalPlaybackActive, options: [.initial, .new]) { [weak self] player, _ in
            DispatchQueue.main.async { [weak self, weak player] in
                guard let self, self.attempt == token, let player else { return }
                self.setOutput(player.isExternalPlaybackActive ? "AirPlay 正在投屏" : "AirPlay 已就绪，请选择接收设备")
            }
        }
        airPlayItem = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            DispatchQueue.main.async { [weak self, weak item] in
                guard let self, self.attempt == token, let item, item.status == .failed else { return }
                self.setOutput("AirPlay 播放失败：\(item.error?.localizedDescription ?? "未知错误")")
            }
        }
        player.play()
    }

    let bms = ANTBMSController()
    private func attachBMS() {
        if let surface { bms.attach(to: surface) }
        bms.onLog = { DiagnosticLogStore.shared.append("[BMS] \($0)") }
        bms.onImage = { [weak self] image, config in self?.receiver?.setBMSOverlay(image, configuration: config) }
        bms.aspectRatio = mode == .ninebot7 ? 1024 / 600 : 848 / 480
        bms.refreshOutput()
    }

    // MARK: - 画中画

    var isPictureInPictureActive: Bool { pictureInPicture?.isActive == true }

    private func updatePictureInPictureConfiguration() {
        guard settings.pictureInPictureEnabled, receiver != nil else {
            pictureInPicture?.stop()
            return
        }
        // Preserve the existing automatic-start policy and leave background keep-alive independent.
        if settings.keepAliveCarPlay { preparePictureInPicture() }
        pictureInPicture?.setAutomatic(settings.keepAliveCarPlay)
    }

    private func preparePictureInPicture() {
        guard pictureInPicture == nil, let surface else { return }
        let pip = CarPlayPictureInPicture(surface: surface)
        pip.onLog = { DiagnosticLogStore.shared.append("[画中画] \($0)") }
        pip.onFailure = { [weak self] in
            DiagnosticLogStore.shared.append("[画中画] 启动失败")
            if UIApplication.shared.applicationState == .background { self?.backgrounded() }
        }
        pictureInPicture = pip
    }

    /// 手动进入系统画中画；首帧就绪后由系统接管转场。
    func startPictureInPicture(onFailure: @escaping (String) -> Void) {
        guard settings.pictureInPictureEnabled else {
            onFailure("画中画已关闭，可在「设置 → 输出与投屏」开启。")
            return
        }
        guard isConnected, receiver != nil else {
            let message = isRunning ? "手机端 CarPlay 画面尚未就绪，请等画面出现后重试。" : CWL("请先启动 CarPlay")
            log("画中画：\(message)")
            onFailure(message)
            return
        }
        preparePictureInPicture()
        guard let pictureInPicture else {
            onFailure(CWL("暂时无法开启画中画"))
            return
        }
        log("请求系统画中画")
        pictureInPicture.start(onFailure: onFailure)
    }

    func stopPictureInPicture() {
        pictureInPicture?.stopActive()
    }

    private static let vehicleButtonIcon: Data? = {
        let size = CGSize(width: 120, height: 120)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            if let logo = UIImage(named: "Logo") {
                logo.draw(in: CGRect(origin: .zero, size: size))
            } else {
                UIColor.systemOrange.setFill()
                context.fill(CGRect(origin: .zero, size: size))
                let symbol = UIImage(systemName: "motorcycle.fill",
                                     withConfiguration: UIImage.SymbolConfiguration(pointSize: 60, weight: .semibold))?
                    .withTintColor(.white, renderingMode: .alwaysOriginal)
                if let symbol {
                    symbol.draw(in: CGRect(x: (size.width - symbol.size.width) / 2,
                                           y: (size.height - symbol.size.height) / 2,
                                           width: symbol.size.width, height: symbol.size.height))
                }
            }
        }
        return image.pngData()
    }()

    func press(_ control: CarPlayControl) { receiver?.press(control) }

    // MARK: - 手把按键

    /// 手把按键动作入口：无动作直接忽略，退出 CarPlay 断开本机会话，其余转成 HID 控制。
    /// 映射按当前车辆保存（见 `Vehicle.handlebarAction(for:)`）。
    @discardableResult
    func perform(handlebar action: HandlebarAction) -> Bool {
        switch action {
        case .none:
            return false
        case .markRidePoint:
            return RideRecorder.shared.markLocation()
        case .exitCarPlay:
            disconnect()
            return true
        default:
            guard let control = action.carPlayControl else { return false }
            receiver?.press(control)
            return true
        }
    }

    /// 外观设置：0 跟随系统，1 白天，2 夜间。
    func setNightMode(from appearance: Int) {
        let night: Bool
        switch appearance {
        case 1: night = false
        case 2: night = true
        default: night = Theme.shared.isDark
        }
        receiver?.setNightMode(night)
    }

}

private extension Collection where Index == Int {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
