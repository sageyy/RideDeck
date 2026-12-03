import UIKit

extension Notification.Name {
    /// CarPlay 画面里点按了 RideDeck 车辆按钮（对应 CarWithin 的 onCarUIRequested）。
    static let rideDeckCarUIRequested = Notification.Name("RideDeckCarUIRequested")
    /// CarPlay 启动/会话失败，object 为失败原因；主页据此弹提示。
    static let carPlayDidFail = Notification.Name("RideDeckCarPlayDidFail")
}

/// CarPlay 会话封装：复用 CarWithin 已验证的会话/投屏/触控核心，
/// 生命周期完全由主页投屏卡片、骑行 HUD、设置页或（开启后）启动时自动触发。
final class CarPlayService {
    static let shared = CarPlayService()

    private let receiver = NativeReceiver()
    private let probe = SameDeviceProbe()
    private let controlBrowser = CarPlayControlBrowser()
    private let keepAlive = BackgroundKeepAlive()
    /// 系统画中画：CarWithin 的「画中画」能力，让 CarPlay 画面在其他 App 上层继续显示。
    private var pictureInPicture: CarPlayPictureInPicture?
    private var identity: AccessoryIdentity?
    private var configuration: ReceiverConfiguration?
    private var surface: H264Surface?

    /// 最近一条接收器/探测日志；失败提示直接引用它，避免只说“连接失败”。
    private var lastReceiverLog = "无"
    private var sessionActive = false
    private var restarting = false
    private var adaptationWork: DispatchWorkItem?
    /// 自动重连次数，连接成功后清零，避免断网时无限重试。
    private var reconnectAttempts = 0
    private static let maxReconnectAttempts = 4

    /// 最近一次车机上报的屏幕（「跟随车机」的依据）。
    private(set) var currentScreen: CarScreen?

    /// 春风仪表输出的最近状态，设置页「输出设置」直接展示。
    private(set) var cfmotoStatus = "未启动"

    private(set) var isConnected = false
    private(set) var statusMessage = "未连接"
    /// 最近一次启动失败的原因；主页据此给出明确提示，不再“点了没反应”。
    private(set) var lastError: String?
    var onStatus: ((Bool, String) -> Void)?

    private func log(_ message: String) {
        lastReceiverLog = message
        DiagnosticLogStore.shared.append("[CarPlay] \(message)")
    }

    private init() {
        receiver.onLog = { [weak self] message in
            self?.lastReceiverLog = message
            DiagnosticLogStore.shared.append(message)
        }
        receiver.onControlConnected = { [weak self] in
            guard let self else { return }
            self.log("CarPlay 控制连接已建立")
            self.reconnectAttempts = 0
            if SettingsStore.shared.keepAliveCarPlay { self.keepAlive.start() }
            self.update(true, "已连接")
        }
        receiver.onCarPlayDisconnected = { [weak self] in
            guard let self else { return }
            self.log("CarPlay 会话已断开")
            HandlebarKeyService.shared.setCarPlayActive(false)
            self.sessionActive = false
            self.update(false, "CarPlay 已断开")
            self.scheduleReconnect(reason: "事件通道断开")
        }
        receiver.onCarUIRequested = { [weak self] in
            guard let self else { return }
            self.log("在 CarPlay 画面中点按了 RideDeck 车辆按钮")
            NotificationCenter.default.post(name: .rideDeckCarUIRequested, object: nil)
        }
        receiver.onFailure = { [weak self] in
            guard let self else { return }
            self.teardown()
            self.fail("连接失败：\(self.lastReceiverLog)")
        }
        receiver.onVideoOutputState = { state in
            DiagnosticLogStore.shared.append("[投屏] \(state)")
        }
        receiver.onBrowserDisplay = { [weak self] display, viewer in
            self?.browserReported(display, viewer: viewer)
        }
        // 同机 iAP2 探测是真正决定“能不能连上”的一环，逐条落到日志里。
        probe.onLog = { message in
            DiagnosticLogStore.shared.append("[iAP2] \(message)")
        }
        probe.onFinished = { [weak self] message in
            guard let self else { return }
            self.log("iAP2 探测结束：\(message)")
            if !self.isConnected {
                self.teardown()
                self.fail(message)
            }
        }
        controlBrowser.onLog = { message in
            DiagnosticLogStore.shared.append("[CarPlay] \(message)")
        }
        keepAlive.onLog = { message in
            DiagnosticLogStore.shared.append("[CarPlay] \(message)")
        }
    }

    /// HUD 的 CarPlay 画面层直接复用这个视图，触控由 H264Surface 回传给 receiver。
    var screenView: UIView {
        if surface == nil {
            let view = H264Surface(frame: .zero)
            view.backgroundColor = .black
            view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.onTouches = { [weak self] points in
                self?.receiver.touches(source: "ridedeck-hud", points)
            }
            view.onKeyframeNeeded = { [weak self] reason in
                self?.receiver.requestKeyFrame(reason: reason)
            }
            surface = view
            // 画面层可能晚于 CarPlay 会话创建，主动要一帧关键帧，避免黑屏等待。
            receiver.requestKeyFrame(reason: "RideDeck 画面层初始化")
        }
        return surface!
    }

    // MARK: - 连接

    func connect() {
        // 重复点按或 HUD/主页同时触发时，先停掉旧会话，否则 9888/7000 会 Address already in use。
        if sessionActive {
            log("检测到已有会话，先停止再重启")
            teardown()
        }
        lastError = nil
        lastReceiverLog = "无"

        guard let identity = loadIdentity() else { return }
        self.identity = identity

        let settings = SettingsStore.shared
        let wifiAddress = ReceiverConfiguration.wifiIPv4Address()
        let others = ReceiverConfiguration.localIPv4Addresses()
        log("本机地址：Wi-Fi \(wifiAddress ?? "无")；其他 \(others.isEmpty ? "无" : others.joined(separator: ", "))")
        guard let address = wifiAddress else {
            fail("尚未连接 Wi-Fi：请先在系统设置连接仪表热点或同一局域网，再回到 RideDeck 重试")
            log("没有可用的 Wi-Fi 地址，CarPlay 会话无法让车机回连")
            return
        }

        currentScreen = settings.followDashboardScreen ? CarScreenStore.preferred() : nil
        let plan = displayPlan(for: currentScreen)
        let ssid = InstrumentWiFiService.shared.ssid
        // iOS 依据 0x4301 的 wireless 组选择 Wi-Fi 传输；省略该组时不会回连播放端（实测 45 秒超时）。
        guard !ssid.isEmpty else {
            log("Wi-Fi 名称为空，iOS 不会选择 Wi-Fi 传输，已停止启动")
            fail("需要 Wi-Fi 名称：iOS 依赖它建立无线 CarPlay。请在车辆页“绑定 Wi-Fi”，或直接在提示里手动填写当前 Wi-Fi 名称。")
            return
        }
        var config = ReceiverConfiguration(name: "RideDeck",
                                           address: address,
                                           ssid: ssid,
                                           password: InstrumentWiFiService.shared.password,
                                           port: 7000,
                                           deviceID: ReceiverConfiguration.persistentDeviceID())
        config.width = plan.width
        config.height = plan.height
        config.maxFPS = plan.fps
        config.videoOutputPort = 9888
        config.secureVideoOutputPort = 9889
        config.browserAudio = settings.carPlayAudioEnabled
        config.audioEnabled = settings.carPlayAudioEnabled
        config.rightHandDrive = settings.rightHandDrive
        // CarPlay 首页上的 RideDeck 车辆按钮，点按后回到 App（CarWithin 同名功能）。
        config.oemIconPNG = Self.vehicleButtonIcon
        config.oemIconLabel = "RideDeck"
        // 春风 / 张雪仪表要再走一遍 PXC 输出（TCP 10920/10921/10922），否则仪表屏幕上没有画面。
        let vehicle = VehicleStore.shared.selectedVehicle
        if settings.cfmotoOutputEnabled, vehicle.brand == .cfmoto {
            config.cfmotoProfile = settings.cfmotoProfile
            config.cfmotoAddress = settings.cfmotoDashboardIP.isEmpty ? nil : settings.cfmotoDashboardIP
            let target = settings.cfmotoDashboardIP.isEmpty
                ? (PxcConnection.gateway(for: address) ?? "未找到网关")
                : settings.cfmotoDashboardIP
            log("春风输出：仪表 \(target)，\(settings.cfmotoProfile.label)，PXC 10920/10921/10922")
            cfmotoStatus = "正在连接仪表 \(target)…"
        } else {
            cfmotoStatus = settings.cfmotoOutputEnabled ? "未启用（当前车辆不是春风）" : "未启用"
        }
        do {
            try config.validate(requiresLocalAddress: true)
        } catch {
            log("配置校验失败：\(error.localizedDescription)")
            fail(error.localizedDescription)
            return
        }
        let source = settings.followDashboardScreen ? "跟随车机" : "固定分辨率"
        let ssidText = config.ssid.isEmpty ? "未绑定（沿用当前网络）" : config.ssid
        log("画布 \(config.width)×\(config.height)@\(config.maxFPS)，来源 \(source)，地址 \(address)，RTSP \(config.port)，投屏 \(config.videoOutputPort ?? 0)/\(config.secureVideoOutputPort ?? 0)，Wi-Fi 名称 \(ssidText)，音频 \(config.audioEnabled ? "开" : "关")")

        configuration = config
        update(false, "正在连接")
        _ = screenView
        surface?.reset()

        receiver.onListening = { [weak self] port in
            guard let self, var live = self.configuration else { return }
            live.port = port
            self.log("RTSP 监听端口 \(port)，开始本机 iAP2 探测")
            self.probe.start(configuration: live, identity: identity)
        }
        receiver.onVideo = { [weak self] data, codec in
            guard let self, let surface = self.surface else { return }
            try? surface.enqueue(accessUnit: data, codec: codec)
        }
        receiver.onCfmotoState = { [weak self] state in
            guard let self else { return }
            self.cfmotoStatus = state
            self.log("[春风] \(state)")
            NotificationCenter.default.post(name: .carPlayStatusChanged, object: nil)
        }
        receiver.onCfmotoMediaSize = { [weak self] width, height in
            guard let self else { return }
            self.log("[春风] 仪表协商尺寸 \(width)×\(height)，下次启动按该尺寸出画")
            self.cfmotoStatus = "仪表已连接，正在投屏（\(width)×\(height)）"
            NotificationCenter.default.post(name: .carPlayStatusChanged, object: nil)
        }
        receiver.onCfmotoConnectionFailed = { [weak self] in
            guard let self else { return }
            self.cfmotoStatus = "仪表输出已断开，可在诊断日志查看原因"
            self.log("[春风] 仪表输出链路断开")
            NotificationCenter.default.post(name: .carPlayStatusChanged, object: nil)
        }
        sessionActive = true
        receiver.start(configuration: config, identity: identity)
        if settings.keepAliveCarPlay {
            keepAlive.start()
            preparePictureInPicture()
            pictureInPicture?.setAutomatic(true)
        }
        controlBrowser.start()
        setNightMode(from: settings.carPlayAppearance)
        HandlebarKeyService.shared.setCarPlayActive(true)
    }

    func disconnect() {
        log("手动断开")
        teardown()
        lastError = nil
        update(false, "未连接")
    }

    func toggle() {
        isConnected ? disconnect() : connect()
    }

    // MARK: - 画中画

    var isPictureInPictureActive: Bool { pictureInPicture?.isActive == true }

    private func preparePictureInPicture() {
        guard pictureInPicture == nil, let surface = screenView as? H264Surface else { return }
        let pip = CarPlayPictureInPicture(surface: surface)
        pip.onLog = { DiagnosticLogStore.shared.append("[画中画] \($0)") }
        pip.onFailure = { DiagnosticLogStore.shared.append("[画中画] 启动失败") }
        pictureInPicture = pip
    }

    /// 手动进入系统画中画；首帧就绪后由系统接管转场。
    @discardableResult
    func startPictureInPicture() -> Bool {
        preparePictureInPicture()
        guard let pictureInPicture else {
            log("本机不支持系统画中画")
            return false
        }
        log("请求系统画中画")
        return pictureInPicture.start()
    }

    func stopPictureInPicture() {
        pictureInPicture?.stop()
    }

    private func teardown() {
        adaptationWork?.cancel()
        adaptationWork = nil
        probe.stop()
        receiver.stop()
        controlBrowser.stop()
        keepAlive.stop()
        pictureInPicture?.stop()
        surface?.reset()
        sessionActive = false
        cfmotoStatus = "未启动"
        HandlebarKeyService.shared.setCarPlayActive(false)
    }

    /// 仪表意外断开后的自动重连，行为对齐 CarWithin 的「自动重连」。
    private func scheduleReconnect(reason: String) {
        guard SettingsStore.shared.autoReconnectCarPlay else { return }
        guard reconnectAttempts < Self.maxReconnectAttempts else {
            log("自动重连已达 \(Self.maxReconnectAttempts) 次上限，停止重试")
            return
        }
        reconnectAttempts += 1
        let delay: TimeInterval = 3
        log("\(reason)，第 \(reconnectAttempts) 次自动重连将在 \(Int(delay)) 秒后开始")
        teardown()
        update(false, "已断开，\(Int(delay)) 秒后自动重连…")
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, !self.isConnected, !self.sessionActive else { return }
            self.connect()
        }
    }

    /// CarPlay 首页按钮图标：120×120 方形 PNG，满足 `CarPlayInfo.vehicleButtonSize` 的限制。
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

    private func loadIdentity() -> AccessoryIdentity? {
        if let stored = try? AccessoryIdentityStore.load() {
            log("使用 Keychain 中的 MFi 身份")
            return stored
        }
        do {
            let bundled = try AccessoryIdentityStore.loadFromBundle()
            log("使用 App 内置的 MFi 身份")
            return bundled
        } catch {
            log("MFi 身份不可用：\(error.localizedDescription)")
            fail("缺少 MFi 身份，无法连接")
            return nil
        }
    }

    // MARK: - 跟随车机分辨率

    /// 与 CarWithin 的 `planDisplay` 一致：先取车机上报尺寸，再按上限面积等比缩到偶数像素。
    private func displayPlan(for screen: CarScreen?) -> (width: Int, height: Int, fps: Int) {
        let settings = SettingsStore.shared
        let cap = settings.resolution
        var width = cap.width
        var height = cap.height
        if settings.followDashboardScreen, let screen {
            width = screen.width
            height = screen.height
        }
        // 春风仪表走过一次握手后会记住原生尺寸；直接按它出画，省掉一层二次缩放。
        if settings.cfmotoOutputEnabled, VehicleStore.shared.selectedVehicle.brand == .cfmoto,
           let negotiated = settings.cfmotoProfile.negotiatedDisplaySize() {
            width = negotiated.width
            height = negotiated.height
        }
        let scale = min(1.0,
                        (Double(cap.width * cap.height) / Double(max(width * height, 1))).squareRoot(),
                        3840.0 / Double(max(width, height)))
        width = max(320, Int(Double(width) * scale) / 2 * 2)
        height = max(320, Int(Double(height) * scale) / 2 * 2)
        var fps = 60
        if let screen, screen.refreshHz > 0, screen.refreshHz < 45 { fps = 30 }
        return (width, height, fps)
    }

    /// 车机浏览器上报屏幕后，等刷新率等字段稳定再决定是否重启。
    private func browserReported(_ display: BrowserDisplay?, viewer: UUID?) {
        guard let display else { return }
        let screen = CarScreenStore.record(display)
        currentScreen = screen
        log("车机屏幕上报 \(screen.title)（像素比 \(String(format: "%g", display.devicePixelRatio))，\(display.fullscreen ? "全屏" : "窗口")，H.265 \(display.supportsH265 ? "可硬解" : "不可硬解")）")
        guard SettingsStore.shared.followDashboardScreen, sessionActive, !restarting else { return }
        scheduleAdaptation()
    }

    private func scheduleAdaptation() {
        adaptationWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.adaptToScreen() }
        adaptationWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
    }

    private func adaptToScreen() {
        guard SettingsStore.shared.followDashboardScreen, sessionActive,
              let screen = currentScreen, let live = configuration, !restarting else { return }
        let plan = displayPlan(for: screen)
        // 4% 以内视为四舍五入或浏览器地址栏变化，不重启。
        func near(_ a: Int, _ b: Int) -> Bool { abs(a - b) * 25 <= max(a, b) }
        let sizeChanged = !(near(plan.width, live.width) && near(plan.height, live.height))
        let fpsChanged = plan.fps != live.maxFPS
        guard sizeChanged || fpsChanged else { return }
        restart(reason: "跟随车机 \(live.width)×\(live.height)@\(live.maxFPS) → \(plan.width)×\(plan.height)@\(plan.fps)")
    }

    private func restart(reason: String) {
        guard !restarting else { return }
        restarting = true
        log("重启会话：\(reason)")
        teardown()
        update(false, "正在按车机屏幕重连")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self else { return }
            self.restarting = false
            self.connect()
        }
    }

    /// 设置页展示用：当前会话或将要使用的画布尺寸。
    var displayDescription: String {
        if let config = configuration {
            return "\(config.width)×\(config.height)@\(config.maxFPS)"
        }
        let plan = displayPlan(for: SettingsStore.shared.followDashboardScreen ? CarScreenStore.preferred() : nil)
        return "\(plan.width)×\(plan.height)@\(plan.fps)"
    }

    // MARK: - 手把按键

    /// 手把按键动作入口：无动作直接忽略，退出 CarPlay 断开本机会话，其余转成 HID 控制。
    /// 映射按当前车辆保存（见 `Vehicle.handlebarAction(for:)`）。
    @discardableResult
    func perform(handlebar action: HandlebarAction) -> Bool {
        switch action {
        case .none:
            return false
        case .exitCarPlay:
            disconnect()
            return true
        default:
            guard let control = action.carPlayControl else { return false }
            receiver.press(control)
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
        receiver.setNightMode(night)
    }

    private func update(_ connected: Bool, _ message: String) {
        isConnected = connected
        statusMessage = message
        if connected { lastError = nil }
        onStatus?(connected, message)
        NotificationCenter.default.post(name: .carPlayStatusChanged, object: nil)
    }

    private func fail(_ message: String) {
        lastError = message
        update(false, message)
        NotificationCenter.default.post(name: .carPlayDidFail, object: message)
    }
}
