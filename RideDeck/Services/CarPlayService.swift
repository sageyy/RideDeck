import UIKit

/// CarPlay 会话封装：复用 CarWithin 已验证的会话/投屏/触控核心，
/// 生命周期完全由主页投屏卡片与骑行 HUD 手动触发，App 启动不会自动拉起会话。
final class CarPlayService {
    static let shared = CarPlayService()

    private let receiver = NativeReceiver()
    private let probe = SameDeviceProbe()
    private var identity: AccessoryIdentity?
    private var configuration: ReceiverConfiguration?
    private var surface: H264Surface?

    private(set) var isConnected = false
    private(set) var statusMessage = "未连接"
    /// 最近一次启动失败的原因；主页据此给出明确提示，不再“点了没反应”。
    private(set) var lastError: String?
    var onStatus: ((Bool, String) -> Void)?

    private init() {
        receiver.onLog = { [weak self] message in
            DiagnosticLogStore.shared.append(message)
        }
        receiver.onControlConnected = { [weak self] in
            self?.update(true, "已连接")
        }
        receiver.onCarPlayDisconnected = { [weak self] in
            HandlebarKeyService.shared.setCarPlayActive(false)
            self?.update(false, "CarPlay 已断开")
        }
        receiver.onFailure = { [weak self] in
            HandlebarKeyService.shared.setCarPlayActive(false)
            self?.lastError = "连接失败，请查看日志"
            self?.update(false, "连接失败，请查看日志")
        }
        receiver.onVideoOutputState = { [weak self] state in
            DiagnosticLogStore.shared.append("投屏输出：\(state)")
            _ = self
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

    func connect() {
        lastError = nil
        do {
            identity = try AccessoryIdentityStore.load()
        } catch {
            do { identity = try AccessoryIdentityStore.loadFromBundle() }
            catch {
                fail("缺少 MFi 身份，无法连接")
                DiagnosticLogStore.shared.append("RideDeck MFi 身份不可用：\(error.localizedDescription)")
                return
            }
        }
        guard let identity else { return }

        let address = ReceiverConfiguration.wifiIPv4Address() ?? ReceiverConfiguration.localIPv4Addresses().first ?? "127.0.0.1"
        var config = ReceiverConfiguration(name: "RideDeck",
                                           address: address,
                                           ssid: InstrumentWiFiService.shared.ssid,
                                           password: InstrumentWiFiService.shared.password,
                                           port: 7000,
                                           deviceID: ReceiverConfiguration.persistentDeviceID())
        let settings = SettingsStore.shared
        let resolution = settings.resolution
        config.width = resolution.width
        config.height = resolution.height
        config.videoOutputPort = 9888
        config.secureVideoOutputPort = 9889
        config.browserAudio = settings.carPlayAudioEnabled
        config.audioEnabled = settings.carPlayAudioEnabled
        config.rightHandDrive = settings.rightHandDrive
        do {
            try config.validate(requiresLocalAddress: false)
        } catch {
            fail(error.localizedDescription)
            return
        }
        configuration = config
        update(false, "正在连接")
        _ = screenView
        surface?.reset()

        receiver.onListening = { [weak self] port in
            guard let self, var live = self.configuration else { return }
            live.port = port
            self.probe.start(configuration: live, identity: identity)
        }
        receiver.onVideo = { [weak self] data, codec in
            guard let self, let surface = self.surface else { return }
            try? surface.enqueue(accessUnit: data, codec: codec)
        }
        receiver.start(configuration: config, identity: identity)
        setNightMode(from: settings.carPlayAppearance)
        HandlebarKeyService.shared.setCarPlayActive(true)
    }

    func disconnect() {
        probe.stop()
        receiver.stop()
        surface?.reset()
        HandlebarKeyService.shared.setCarPlayActive(false)
        lastError = nil
        update(false, "未连接")
    }

    func toggle() { isConnected ? disconnect() : connect() }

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
    }
}
