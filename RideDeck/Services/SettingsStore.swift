import Foundation

extension Notification.Name {
    static let rideDeckSettingsChanged = Notification.Name("RideDeckSettingsChanged")
}

/// RideDeck 设置项：与 CarWithin 设置页风格一致，但剔除 BMS / 支持类入口。
final class SettingsStore {
    static let shared = SettingsStore()

    private enum Key {
        static let liveTrack = "ridedeck.settings.liveTrack"
        static let autoJoinWiFi = "ridedeck.settings.autoJoinWiFi"
        static let backgroundRecording = "ridedeck.settings.backgroundRecording"
        static let rightHandDrive = "ridedeck.settings.rightHandDrive"
        static let carPlayAudio = "ridedeck.settings.carPlayAudio"
        static let carPlayAppearance = "ridedeck.settings.carPlayAppearance"
        static let resolution = "ridedeck.settings.resolution"
        static let followDashboardScreen = "ridedeck.settings.followDashboardScreen"
        static let autoStartOnLaunch = "ridedeck.settings.autoStartOnLaunch"
        static let keepAliveCarPlay = "ridedeck.settings.keepAliveCarPlay"
        static let autoReconnectCarPlay = "ridedeck.settings.autoReconnectCarPlay"
        static let cfmotoOutput = "ridedeck.settings.cfmotoOutput"
        static let cfmotoAddress = "ridedeck.settings.cfmotoAddress"
        static let dashboardOutput = "ridedeck.settings.dashboardOutput"
        static let cfmotoScreen = "ridedeck.settings.cfmotoScreen"
    }

    private let defaults = UserDefaults.standard

    private init() {
        defaults.register(defaults: [
            Key.liveTrack: true,
            Key.autoJoinWiFi: false,
            Key.backgroundRecording: true,
            Key.rightHandDrive: false,
            Key.carPlayAudio: true,
            Key.carPlayAppearance: 0,
            Key.resolution: 1,
            Key.followDashboardScreen: true,
            Key.autoStartOnLaunch: false,
            Key.keepAliveCarPlay: true,
            Key.autoReconnectCarPlay: true,
            Key.cfmotoOutput: true,
            Key.cfmotoAddress: "",
            Key.cfmotoScreen: 2
        ])
    }

    /// 骑行中是否启用实时轨迹（绘制与采样）。
    var liveTrackEnabled: Bool {
        get { defaults.bool(forKey: Key.liveTrack) }
        set { set(newValue, Key.liveTrack) }
    }

    /// 切换车辆时是否自动加入该车绑定的仪表 Wi-Fi。
    var autoJoinDashboardWiFi: Bool {
        get { defaults.bool(forKey: Key.autoJoinWiFi) }
        set { set(newValue, Key.autoJoinWiFi) }
    }

    /// 锁屏与后台是否继续记录骑行。
    var backgroundRecording: Bool {
        get { defaults.bool(forKey: Key.backgroundRecording) }
        set { set(newValue, Key.backgroundRecording) }
    }

    var rightHandDrive: Bool {
        get { defaults.bool(forKey: Key.rightHandDrive) }
        set { set(newValue, Key.rightHandDrive) }
    }

    var carPlayAudioEnabled: Bool {
        get { defaults.bool(forKey: Key.carPlayAudio) }
        set { set(newValue, Key.carPlayAudio) }
    }

    /// 0 跟随系统，1 白天，2 夜间。
    var carPlayAppearance: Int {
        get { defaults.integer(forKey: Key.carPlayAppearance) }
        set { set(newValue, Key.carPlayAppearance) }
    }

    /// 0 480P，1 720P，2 1080P。
    var resolutionIndex: Int {
        get { defaults.integer(forKey: Key.resolution) }
        set { set(newValue, Key.resolution) }
    }

    var resolution: (width: Int, height: Int) {
        switch resolutionIndex {
        case 0: return (800, 480)
        case 2: return (1920, 1080)
        case 3: return (2560, 1440)
        case 4: return (3840, 2160)
        default: return (1280, 720)
        }
    }

    /// 与 CarWithin 的「跟随车机」一致：用浏览器接收页上报的屏幕尺寸作为画布，
    /// `resolution` 退化为最高分辨率上限。关闭后固定使用 `resolution`。
    var followDashboardScreen: Bool {
        get { defaults.bool(forKey: Key.followDashboardScreen) }
        set { set(newValue, Key.followDashboardScreen) }
    }

    /// 打开 App 后自动执行一次「一键启动」。
    var autoStartOnLaunch: Bool {
        get { defaults.bool(forKey: Key.autoStartOnLaunch) }
        set { set(newValue, Key.autoStartOnLaunch) }
    }

    /// 锁屏或切到后台时用静音音频保持 CarPlay 会话（CarWithin 的「锁屏与后台继续运行」）。
    var keepAliveCarPlay: Bool {
        get { defaults.bool(forKey: Key.keepAliveCarPlay) }
        set { set(newValue, Key.keepAliveCarPlay) }
    }

    /// 仪表意外断开后自动重连（CarWithin 的自动重连）。
    var autoReconnectCarPlay: Bool {
        get { defaults.bool(forKey: Key.autoReconnectCarPlay) }
        set { set(newValue, Key.autoReconnectCarPlay) }
    }

    /// 是否把 CarPlay 画面转成 PXC 输出给春风 / 张雪仪表。
    var cfmotoOutputEnabled: Bool {
        get { defaults.bool(forKey: Key.cfmotoOutput) }
        set { set(newValue, Key.cfmotoOutput) }
    }

    /// 仪表 IP；留空时按本机 Wi-Fi 网段推网关 .1。
    var cfmotoDashboardIP: String {
        get { defaults.string(forKey: Key.cfmotoAddress) ?? "" }
        set { set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), Key.cfmotoAddress) }
    }

    /// 0 5 寸 800×386，1 6.2 寸 1024×515。
    var cfmotoScreenIndex: Int {
        get { defaults.integer(forKey: Key.cfmotoScreen) }
        set { set(newValue, Key.cfmotoScreen) }
    }

    var cfmotoProfile: CfmotoProfile {
        switch cfmotoScreenIndex {
        case 0: return .fiveInch
        case 1: return .sixInch
        default: return .adaptiveCfmoto
        }
    }

    var dashboardOutput: DashboardOutput {
        get { DashboardOutput(rawValue: defaults.integer(forKey: Key.dashboardOutput)) ?? .automatic }
        set { set(newValue.rawValue, Key.dashboardOutput) }
    }
    var effectiveOutput: DashboardOutput {
        if dashboardOutput != .automatic { return dashboardOutput }
        guard cfmotoOutputEnabled else { return .browser }
        switch VehicleStore.shared.selectedVehicle.brand {
        case .cfmoto: return .cfmoto
        case .zhangxue: return .zhangxue
        default: return .browser
        }
    }
    func outputAddress(for mode: DashboardOutput) -> String {
        if mode == .cfmoto { return cfmotoDashboardIP }
        return defaults.string(forKey: "ridedeck.outputIP.\(mode.rawValue)") ?? mode.defaultIP
    }
    func setOutputAddress(_ address: String, for mode: DashboardOutput) {
        if mode == .cfmoto { cfmotoDashboardIP = address }
        else { set(address.trimmingCharacters(in: .whitespacesAndNewlines), "ridedeck.outputIP.\(mode.rawValue)") }
    }
    var browserPort: UInt16 {
        get { UInt16(exactly: defaults.object(forKey: "ridedeck.browserPort") as? Int ?? 9888) ?? 9888 }
        set { set(Int(newValue), "ridedeck.browserPort") }
    }
    var browserHTTPS: Bool {
        get { defaults.object(forKey: "ridedeck.browserHTTPS") as? Bool ?? true }
        set { set(newValue, "ridedeck.browserHTTPS") }
    }
    var browserPerformance: BrowserPerformance {
        get { BrowserPerformance(rawValue: defaults.string(forKey: "ridedeck.browserPerformance") ?? "auto") ?? .auto }
        set { set(newValue.rawValue, "ridedeck.browserPerformance") }
    }
    var showTouches: Bool {
        get { defaults.bool(forKey: "ridedeck.showTouches") }
        set { set(newValue, "ridedeck.showTouches") }
    }
    var zeehoCanvas: ZeehoCanvas {
        get { ZeehoCanvas(rawValue: defaults.integer(forKey: "ridedeck.zeehoCanvas")) ?? .wide }
        set { set(newValue.rawValue, "ridedeck.zeehoCanvas") }
    }
    var zeehoFrameRate: ZeehoFrameRate {
        get { ZeehoFrameRate(rawValue: defaults.integer(forKey: "ridedeck.zeehoFPS")) ?? .fps25 }
        set { set(newValue.rawValue, "ridedeck.zeehoFPS") }
    }
    var zeehoVideoMode: ZeehoVideoMode {
        get { ZeehoVideoMode(rawValue: defaults.integer(forKey: "ridedeck.zeehoVideoMode")) ?? .transcode }
        set { set(newValue.rawValue, "ridedeck.zeehoVideoMode") }
    }
    var iconSizeIndex: Int {
        get { defaults.object(forKey: "ridedeck.iconSize") as? Int ?? 1 }
        set { set(newValue, "ridedeck.iconSize") }
    }
    var aspectRatioIndex: Int {
        get { defaults.integer(forKey: "ridedeck.aspectRatio") }
        set { set(newValue, "ridedeck.aspectRatio") }
    }
    var connectionMode: Int {
        get { defaults.integer(forKey: "ridedeck.connectionMode") } // 0 本机，1 iPad 接收，2 向 iPad 发送
        set { set(newValue, "ridedeck.connectionMode") }
    }
    var remoteReceiverID: String? {
        get { defaults.string(forKey: "ridedeck.remoteReceiverID") }
        set { defaults.set(newValue, forKey: "ridedeck.remoteReceiverID") }
    }
    var audioRouteIndex: Int {
        get { defaults.integer(forKey: "ridedeck.audioRoute") } // 0 本机播放器，1 手机/头盔原生音频，2 浏览器
        set { set(newValue, "ridedeck.audioRoute") }
    }

    private func set(_ value: Any, _ key: String) {
        defaults.set(value, forKey: key)
        NotificationCenter.default.post(name: .rideDeckSettingsChanged, object: key)
    }
}
