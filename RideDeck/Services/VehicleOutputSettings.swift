import Foundation

/// Type-safe settings for one vehicle. A running CarPlay session takes a frozen copy so
/// editing preferences (even on the same vehicle) cannot change its reconnect target.
final class VehicleOutputSettings {
    private enum Key {
        static let rightHandDrive = "ridedeck.settings.rightHandDrive"
        static let carPlayAudio = "ridedeck.settings.carPlayAudio"
        static let carPlayAppearance = "ridedeck.settings.carPlayAppearance"
        static let resolution = "ridedeck.settings.resolution"
        static let followDashboardScreen = "ridedeck.settings.followDashboardScreen"
        static let cfmotoOutput = "ridedeck.settings.cfmotoOutput"
        static let cfmotoAddress = "ridedeck.settings.cfmotoAddress"
        static let dashboardOutput = "ridedeck.settings.dashboardOutput"
        static let cfmotoScreen = "ridedeck.settings.cfmotoScreen"
    }

    private let vehicle: Vehicle
    private let preferences: VehicleOutputPreferenceStore
    private let frozen: [String: Any]?
    var vehicleID: UUID { vehicle.id }

    init(vehicle: Vehicle, preferences: VehicleOutputPreferenceStore = VehicleOutputPreferenceStore(), frozen: [String: Any]? = nil) {
        self.vehicle = vehicle
        self.preferences = preferences
        self.frozen = frozen
    }

    func snapshot() -> VehicleOutputSettings {
        VehicleOutputSettings(vehicle: vehicle, preferences: preferences, frozen: frozen ?? preferences.values(for: vehicleID))
    }

    private func object(forKey key: String) -> Any? {
        (frozen ?? preferences.values(for: vehicleID))[key]
    }
    private func string(forKey key: String) -> String? { object(forKey: key) as? String }
    private func integer(forKey key: String, fallback: Int = 0) -> Int { object(forKey: key) as? Int ?? fallback }
    private func bool(forKey key: String, fallback: Bool = false) -> Bool { object(forKey: key) as? Bool ?? fallback }

    private func set(_ value: Any?, _ key: String) {
        guard frozen == nil else { return }
        preferences.set(value, forKey: key, vehicleID: vehicleID)
        NotificationCenter.default.post(name: .rideDeckSettingsChanged, object: key)
    }

    var rightHandDrive: Bool {
        get { bool(forKey: Key.rightHandDrive) }
        set { set(newValue, Key.rightHandDrive) }
    }

    var carPlayAudioEnabled: Bool {
        get { bool(forKey: Key.carPlayAudio, fallback: true) }
        set { set(newValue, Key.carPlayAudio) }
    }

    /// 0 跟随系统，1 白天，2 夜间。
    var carPlayAppearance: Int {
        get { integer(forKey: Key.carPlayAppearance) }
        set { set(newValue, Key.carPlayAppearance) }
    }

    /// 0 480P，1 720P，2 1080P。
    var resolutionIndex: Int {
        get { integer(forKey: Key.resolution, fallback: 1) }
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
        get { bool(forKey: Key.followDashboardScreen, fallback: true) }
        set { set(newValue, Key.followDashboardScreen) }
    }

    /// 是否把 CarPlay 画面转成 PXC 输出给春风 / 张雪仪表。
    var cfmotoOutputEnabled: Bool {
        get { bool(forKey: Key.cfmotoOutput, fallback: true) }
        set { set(newValue, Key.cfmotoOutput) }
    }

    /// 仪表 IP；留空时按本机 Wi-Fi 网段推网关 .1。
    var cfmotoDashboardIP: String {
        get { string(forKey: Key.cfmotoAddress) ?? "" }
        set { set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), Key.cfmotoAddress) }
    }

    /// 0 5 寸 800×386，1 6.2 寸 1024×515。
    var cfmotoScreenIndex: Int {
        get { integer(forKey: Key.cfmotoScreen, fallback: 2) }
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
        get { DashboardOutput(rawValue: integer(forKey: Key.dashboardOutput)) ?? .automatic }
        set { set(newValue.rawValue, Key.dashboardOutput) }
    }
    var effectiveOutput: DashboardOutput {
        if dashboardOutput != .automatic { return dashboardOutput }
        guard cfmotoOutputEnabled else { return .browser }
        switch vehicle.brand {
        case .cfmoto: return .cfmoto
        case .zhangxue: return .zhangxue
        default: return .browser
        }
    }
    func outputAddress(for mode: DashboardOutput) -> String {
        if mode == .cfmoto { return cfmotoDashboardIP }
        return string(forKey: "ridedeck.outputIP.\(mode.rawValue)") ?? mode.defaultIP
    }
    func setOutputAddress(_ address: String, for mode: DashboardOutput) {
        if mode == .cfmoto { cfmotoDashboardIP = address }
        else { set(address.trimmingCharacters(in: .whitespacesAndNewlines), "ridedeck.outputIP.\(mode.rawValue)") }
    }
    var browserPort: UInt16 {
        get { UInt16(exactly: object(forKey: "ridedeck.browserPort") as? Int ?? 9888) ?? 9888 }
        set { set(Int(newValue), "ridedeck.browserPort") }
    }
    var browserHTTPS: Bool {
        get { object(forKey: "ridedeck.browserHTTPS") as? Bool ?? true }
        set { set(newValue, "ridedeck.browserHTTPS") }
    }
    var browserPerformance: BrowserPerformance {
        get { BrowserPerformance(rawValue: string(forKey: "ridedeck.browserPerformance") ?? "auto") ?? .auto }
        set { set(newValue.rawValue, "ridedeck.browserPerformance") }
    }
    var showTouches: Bool {
        get { bool(forKey: "ridedeck.showTouches") }
        set { set(newValue, "ridedeck.showTouches") }
    }
    var zeehoCanvas: ZeehoCanvas {
        get { ZeehoCanvas(rawValue: integer(forKey: "ridedeck.zeehoCanvas")) ?? .wide }
        set { set(newValue.rawValue, "ridedeck.zeehoCanvas") }
    }
    var zeehoFrameRate: ZeehoFrameRate {
        get { ZeehoFrameRate(rawValue: integer(forKey: "ridedeck.zeehoFPS")) ?? .fps25 }
        set { set(newValue.rawValue, "ridedeck.zeehoFPS") }
    }
    var zeehoVideoMode: ZeehoVideoMode {
        get { ZeehoVideoMode(rawValue: integer(forKey: "ridedeck.zeehoVideoMode")) ?? .transcode }
        set { set(newValue.rawValue, "ridedeck.zeehoVideoMode") }
    }
    var iconSizeIndex: Int {
        get { object(forKey: "ridedeck.iconSize") as? Int ?? 1 }
        set { set(newValue, "ridedeck.iconSize") }
    }
    var aspectRatioIndex: Int {
        get { integer(forKey: "ridedeck.aspectRatio") }
        set { set(newValue, "ridedeck.aspectRatio") }
    }
    var connectionMode: Int {
        get { integer(forKey: "ridedeck.connectionMode") } // 0 本机，1 iPad 接收，2 向 iPad 发送
        set { set(newValue, "ridedeck.connectionMode") }
    }
    var remoteReceiverID: String? {
        get { string(forKey: "ridedeck.remoteReceiverID") }
        set { set(newValue, "ridedeck.remoteReceiverID") }
    }
    var audioRouteIndex: Int {
        get { integer(forKey: "ridedeck.audioRoute") } // 0 本机播放器，1 手机/头盔原生音频，2 浏览器
        set { set(newValue, "ridedeck.audioRoute") }
    }

    func pxcProfile(for output: DashboardOutput) -> CfmotoProfile {
        let profile = output == .zhangxue ? CfmotoProfile.adaptiveZhangxue : cfmotoProfile
        return profile.scoped(to: vehicleID, variant: output == .zhangxue ? 0 : cfmotoScreenIndex)
    }
}
