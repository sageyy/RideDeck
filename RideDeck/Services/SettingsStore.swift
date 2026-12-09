import Foundation

extension Notification.Name {
    static let rideDeckSettingsChanged = Notification.Name("RideDeckSettingsChanged")
}

/// 只影响 App 内和分享图片的显示，不改动存档里的公制数据、GPX 坐标或海拔。
enum RideUnitSystem: Int, CaseIterable {
    case metric = 0
    case imperial = 1

    var title: String {
        switch self {
        case .metric: return "公里 (km)"
        case .imperial: return "英里 (mi)"
        }
    }

    var distanceUnit: String { self == .metric ? "km" : "mi" }
    var speedUnit: String { self == .metric ? "km/h" : "mph" }

    func distance(_ kilometers: Double) -> Double {
        self == .imperial ? kilometers / 1.609344 : kilometers
    }

    func speed(_ kilometersPerHour: Double) -> Double {
        self == .imperial ? kilometersPerHour / 1.609344 : kilometersPerHour
    }

    func formattedDistance(_ kilometers: Double, digits: Int = 1) -> String {
        formatted(distance(kilometers), digits: digits)
    }

    func formattedSpeed(_ kilometersPerHour: Double, digits: Int = 1) -> String {
        formatted(speed(kilometersPerHour), digits: digits)
    }

    private func formatted(_ value: Double, digits: Int) -> String {
        guard value.isFinite else { return "—" }
        return String(format: "%.*f", digits, value)
    }
}

/// 应用级设置；车辆关联的输出参数由 VehicleOutputSettings 管理。
final class SettingsStore {
    static let shared = SettingsStore()

    static let homeWeatherKey = "ridedeck.settings.homeWeather"
    static let liveTrackKey = "ridedeck.settings.liveTrack"
    static let pictureInPictureKey = "ridedeck.settings.pictureInPicture"
    static let keepAliveCarPlayKey = "ridedeck.settings.keepAliveCarPlay"
    static let leanThresholdOptions: [Double] = [0, 5, 10, 15, 20, 30, 45]

    static func leanThresholdTitle(_ value: Double) -> String {
        value <= 0 ? "全部记录" : "大于 \(Int(value))°"
    }

    private enum Key {
        static let autoJoinWiFi = "ridedeck.settings.autoJoinWiFi"
        static let backgroundRecording = "ridedeck.settings.backgroundRecording"
        static let autoStartOnLaunch = "ridedeck.settings.autoStartOnLaunch"
        static let autoReconnectCarPlay = "ridedeck.settings.autoReconnectCarPlay"
        static let unitSystem = "ridedeck.settings.unitSystem"
        static let shareMasksEndpoints = "ridedeck.settings.shareMasksEndpoints"
        static let leanRecordThreshold = "ridedeck.settings.leanRecordThreshold"
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [
            Self.liveTrackKey: true,
            Self.homeWeatherKey: true,
            Key.autoJoinWiFi: false,
            Key.backgroundRecording: true,
            Key.autoStartOnLaunch: false,
            Self.keepAliveCarPlayKey: true,
            Self.pictureInPictureKey: true,
            Key.autoReconnectCarPlay: true,
            Key.unitSystem: RideUnitSystem.metric.rawValue,
            Key.shareMasksEndpoints: true,
            Key.leanRecordThreshold: 0
        ])
    }

    /// 是否在骑行地图显示实时轨迹；隐藏不影响记录。
    var liveTrackEnabled: Bool {
        get { defaults.bool(forKey: Self.liveTrackKey) }
        set { set(newValue, Self.liveTrackKey) }
    }

    /// 是否在爱车首页显示并请求天气。
    var homeWeatherEnabled: Bool {
        get { defaults.bool(forKey: Self.homeWeatherKey) }
        set { set(newValue, Self.homeWeatherKey) }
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

    /// 打开 App 后自动执行一次「一键启动」。
    var autoStartOnLaunch: Bool {
        get { defaults.bool(forKey: Key.autoStartOnLaunch) }
        set { set(newValue, Key.autoStartOnLaunch) }
    }

    /// 锁屏或切到后台时用静音音频保持 CarPlay 会话（CarWithin 的「锁屏与后台继续运行」）。
    var keepAliveCarPlay: Bool {
        get { defaults.bool(forKey: Self.keepAliveCarPlayKey) }
        set { set(newValue, Self.keepAliveCarPlayKey) }
    }

    /// App 全局开关：只控制系统画中画，不停投屏或修改车辆输出设置。
    var pictureInPictureEnabled: Bool {
        get { defaults.bool(forKey: Self.pictureInPictureKey) }
        set { set(newValue, Self.pictureInPictureKey) }
    }

    /// 仪表意外断开后自动重连（CarWithin 的自动重连）。
    var autoReconnectCarPlay: Bool {
        get { defaults.bool(forKey: Key.autoReconnectCarPlay) }
        set { set(newValue, Key.autoReconnectCarPlay) }
    }

    /// 公里/英里只切换显示；原始里程、速度与图表采样仍按公制保存。
    var unitSystem: RideUnitSystem {
        get { RideUnitSystem(rawValue: defaults.integer(forKey: Key.unitSystem)) ?? .metric }
        set { set(newValue.rawValue, Key.unitSystem) }
    }

    /// 分享时默认隐藏起终点附近轨迹；用户仍可在分享面板选择完整轨迹。
    var shareMasksEndpointsByDefault: Bool {
        get { defaults.bool(forKey: Key.shareMasksEndpoints) }
        set { set(newValue, Key.shareMasksEndpoints) }
    }

    /// 0 表示全部记录；阈值只过滤新记录中的倾角派生数据，不改变 30Hz 采样和实时读数。
    var leanRecordThreshold: Double {
        get {
            let value = defaults.double(forKey: Key.leanRecordThreshold)
            return Self.leanThresholdOptions.contains(value) ? value : 0
        }
        set { set(newValue, Key.leanRecordThreshold) }
    }

    var vehicleOutput: VehicleOutputSettings { VehicleOutputSettings(vehicle: VehicleStore.shared.selectedVehicle) }

    private func set(_ value: Any, _ key: String) {
        defaults.set(value, forKey: key)
        NotificationCenter.default.post(name: .rideDeckSettingsChanged, object: key)
    }
}
