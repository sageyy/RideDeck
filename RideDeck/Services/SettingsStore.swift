import Foundation

extension Notification.Name {
    static let rideDeckSettingsChanged = Notification.Name("RideDeckSettingsChanged")
}

/// 应用级设置；车辆关联的输出参数由 VehicleOutputSettings 管理。
final class SettingsStore {
    static let shared = SettingsStore()

    static let homeWeatherKey = "ridedeck.settings.homeWeather"
    static let liveTrackKey = "ridedeck.settings.liveTrack"

    private enum Key {
        static let autoJoinWiFi = "ridedeck.settings.autoJoinWiFi"
        static let backgroundRecording = "ridedeck.settings.backgroundRecording"
        static let autoStartOnLaunch = "ridedeck.settings.autoStartOnLaunch"
        static let keepAliveCarPlay = "ridedeck.settings.keepAliveCarPlay"
        static let autoReconnectCarPlay = "ridedeck.settings.autoReconnectCarPlay"
    }

    private let defaults = UserDefaults.standard

    private init() {
        defaults.register(defaults: [
            Self.liveTrackKey: true,
            Self.homeWeatherKey: true,
            Key.autoJoinWiFi: false,
            Key.backgroundRecording: true,
            Key.autoStartOnLaunch: false,
            Key.keepAliveCarPlay: true,
            Key.autoReconnectCarPlay: true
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
        get { defaults.bool(forKey: Key.keepAliveCarPlay) }
        set { set(newValue, Key.keepAliveCarPlay) }
    }

    /// 仪表意外断开后自动重连（CarWithin 的自动重连）。
    var autoReconnectCarPlay: Bool {
        get { defaults.bool(forKey: Key.autoReconnectCarPlay) }
        set { set(newValue, Key.autoReconnectCarPlay) }
    }

    var vehicleOutput: VehicleOutputSettings { VehicleOutputSettings(vehicle: VehicleStore.shared.selectedVehicle) }

    private func set(_ value: Any, _ key: String) {
        defaults.set(value, forKey: key)
        NotificationCenter.default.post(name: .rideDeckSettingsChanged, object: key)
    }
}
