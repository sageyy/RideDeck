import Foundation

/// 仪表显示方式：地图上叠加遥测小卡片、全屏虚拟仪表，或完全不显示车况数据。
enum TelemetryDisplayMode: Int, CaseIterable {
    case panels = 0
    case dashboard = 1
    case off = 2

    var title: String {
        switch self {
        case .panels: return CWL("遥测面板")
        case .dashboard: return CWL("虚拟仪表")
        case .off: return CWL("关闭")
        }
    }

    var explanation: String {
        switch self {
        case .panels: return CWL("在地图上叠加可拖拽的车速、倾角、G 值、BMS 电量小卡片，位置可在手机端自定义。")
        case .dashboard: return CWL("选择仪表皮肤并自定义读数；「红蓝导航」会在中间保留 CarPlay 画面。")
        case .off: return CWL("不在仪表画面上显示任何车况数据，仅保留原始地图。")
        }
    }
}

extension Notification.Name {
    static let rideDeckDashboardPresentationChanged = Notification.Name("RideDeckDashboardPresentationChanged")
}

/// Freeze the transport settings (including the reconnect target) for a running session.
/// Dashboard presentation can instead be read live for that same vehicle.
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
        static let largeReadout = "ridedeck.settings.largeReadout"
        static let telemetryDisplay = "ridedeck.settings.telemetryDisplay"
        static let dashboardSkin = "ridedeck.settings.dashboardSkin"
        static let speedDisplay = "ridedeck.settings.speedDisplay"
        static let highSensitivitySpeed = "ridedeck.settings.highSensitivitySpeed"
    }

    private let vehicle: Vehicle
    private let preferences: VehicleOutputPreferenceStore
    private let frozen: [String: Any]?
    var vehicleID: UUID { vehicle.id }
    var projectionModel: VehicleModelPreset? { vehicle.projectionModel }
    var instrumentPeripheral: UUID? { vehicle.bluetoothIdentifier.flatMap(UUID.init(uuidString:)) }
    var usesModelPXCProfile: Bool { projectionModel?.motorcycle?.transport == .easyConn }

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

    private func set(_ value: Any?, _ key: String, changesPresentation: Bool = false) {
        guard frozen == nil else { return }
        preferences.set(value, forKey: key, vehicleID: vehicleID)
        if changesPresentation {
            NotificationCenter.default.post(name: .rideDeckDashboardPresentationChanged, object: vehicleID)
        } else {
            NotificationCenter.default.post(name: .rideDeckSettingsChanged, object: key)
        }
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

    /// 仅用于升级迁移；新版由品牌 / 型号及输出方式决定。
    var legacyPXCEnabled: Bool { bool(forKey: Key.cfmotoOutput, fallback: true) }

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

    var legacyStoredDashboardOutput: DashboardOutput {
        DashboardOutput(rawValue: integer(forKey: Key.dashboardOutput)) ?? .automatic
    }
    var dashboardOutput: DashboardOutput {
        get {
            let saved = legacyStoredDashboardOutput
            return saved.isSelectableMode ? saved : .automatic
        }
        set { set((newValue.isSelectableMode ? newValue : .automatic).rawValue, Key.dashboardOutput) }
    }
    var effectiveOutput: DashboardOutput { vehicle.projectionOutput(for: dashboardOutput) }
    var effectiveOutputTitle: String { outputTitle(for: effectiveOutput) }

    /// 大字读数只在手机侧已有画面合成路径的输出上叠加；纯转发和中继不重编码，避免增加负载。
    var supportsLargeReadout: Bool {
        guard connectionMode != 2 else { return false }
        switch effectiveOutput {
        case .browser, .cfmoto, .zhangxue, .ninebot43, .ninebot5, .ninebot7, .tailing:
            return true
        case .motorcycle:
            return projectionModel?.motorcycle?.transport == .kove24
        default:
            return false
        }
    }

    /// 旧版只保存「显示遥测面板」开关；没有新键时按开关值迁移为面板 / 关闭。
    var telemetryDisplayMode: TelemetryDisplayMode {
        get {
            if let raw = object(forKey: Key.telemetryDisplay) as? Int,
               let mode = TelemetryDisplayMode(rawValue: raw) {
                return mode
            }
            return bool(forKey: Key.largeReadout) ? .panels : .off
        }
        set { set(newValue.rawValue, Key.telemetryDisplay, changesPresentation: true) }
    }

    var speedDisplayMode: SpeedDisplayMode {
        get { SpeedDisplayMode(storedValue: string(forKey: Key.speedDisplay)) }
        set { set(newValue.rawValue, Key.speedDisplay, changesPresentation: true) }
    }

    var highSensitivitySpeed: Bool {
        get { bool(forKey: Key.highSensitivitySpeed) }
        set { set(newValue, Key.highSensitivitySpeed, changesPresentation: true) }
    }

    var dashboardSkin: DashboardSkin {
        get { DashboardSkin(rawValue: string(forKey: Key.dashboardSkin) ?? "") ?? .neon }
        set { set(newValue.rawValue, Key.dashboardSkin, changesPresentation: true) }
    }

    func dashboardConfiguration(for skin: DashboardSkin) -> DashboardSkinConfiguration {
        DashboardSkinConfiguration(skin: skin, stored: object(forKey: skin.configurationKey) as? [String: String])
    }

    func setDashboardConfiguration(_ configuration: DashboardSkinConfiguration) {
        let overrides = configuration.overrides
        set(overrides.isEmpty ? nil : overrides, configuration.skin.configurationKey, changesPresentation: true)
    }

    func liveDashboardConfiguration() -> (presentation: DashboardPresentation, speedMode: SpeedDisplayMode, highSensitivitySpeed: Bool) {
        let live = frozen == nil ? self : VehicleOutputSettings(vehicle: vehicle, preferences: preferences)
        let presentation: DashboardPresentation
        switch live.telemetryDisplayMode {
        case .off: presentation = .off
        case .panels: presentation = .panels
        case .dashboard: presentation = .skin(live.dashboardConfiguration(for: live.dashboardSkin))
        }
        return (presentation, live.speedDisplayMode, live.highSensitivitySpeed)
    }

    func outputTitle(for mode: DashboardOutput) -> String {
        guard mode.instrument else { return mode.title }
        if let model = vehicle.projectionModel, model.output == mode {
            return "\(vehicle.resolvedBrand.displayName) · \(model.title)"
        }
        if mode == .cfmoto, vehicle.resolvedBrand != .cfmoto {
            return "\(vehicle.resolvedBrand.displayName)仪表（PXC）"
        }
        return mode.title
    }
    func outputAddress(for mode: DashboardOutput) -> String {
        let presetAddress = projectionModel?.output == mode ? projectionModel?.defaultAddress : nil
        let stored = mode == .cfmoto ? cfmotoDashboardIP : string(forKey: "ridedeck.outputIP.\(mode.rawValue)") ?? ""
        if !stored.isEmpty { return stored }
        if let presetAddress, !presetAddress.isEmpty { return presetAddress }
        return mode.defaultIP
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
    /// Pre-existing software output ratio, used by the automatic layout for migrated profiles.
    var aspectRatioIndex: Int { integer(forKey: "ridedeck.aspectRatio") }
    var projectionLayout: VehicleProjectionLayout {
        VehicleProjectionLayout(preferences: frozen ?? preferences.values(for: vehicleID))
    }
    func setProjectionOrientation(_ value: VehicleProjectionLayout.Orientation) {
        set(value.rawValue, VehicleProjectionLayout.orientationKey)
    }
    func setProjectionAspect(_ value: VehicleProjectionLayout.Aspect) {
        set(value.rawValue, VehicleProjectionLayout.aspectKey)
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
        let model = vehicle.projectionModel
        let profile: CfmotoProfile
        let variant: Int
        if usesModelPXCProfile, let model, let preset = model.initialPXCProfile {
            return preset.scoped(to: vehicleID, variant: 0, modelID: model.id)
        }
        if output == .zhangxue {
            profile = model?.initialPXCProfile ?? .adaptiveZhangxue
            variant = 0
        } else if vehicle.resolvedBrand == .sundiroHonda || vehicle.resolvedBrand == .wuyangHonda {
            let base = cfmotoProfile
            profile = CfmotoProfile(width: base.width, height: base.height, fps: base.fps, bitrate: base.bitrate,
                                    label: vehicle.resolvedBrand.displayName, storageKey: vehicle.resolvedBrand.rawValue)
            variant = cfmotoScreenIndex
        } else {
            variant = cfmotoScreenIndex
            profile = variant == 2 ? model?.initialPXCProfile ?? .adaptiveCfmoto : cfmotoProfile
        }
        return profile.scoped(to: vehicleID, variant: variant, modelID: model?.id)
    }
}
