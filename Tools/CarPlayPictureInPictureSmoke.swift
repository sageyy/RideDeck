import Foundation

@main
struct CarPlayPictureInPictureSmoke {
    static func main() {
        let suite = "RideDeck.pip-smoke.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let settings = SettingsStore(defaults: defaults)
        precondition(settings.pictureInPictureEnabled, "Upgrades and fresh installs keep PiP enabled by default")
        precondition(settings.keepAliveCarPlay && settings.autoReconnectCarPlay)

        settings.pictureInPictureEnabled = false
        let reloaded = SettingsStore(defaults: UserDefaults(suiteName: suite)!)
        precondition(!reloaded.pictureInPictureEnabled, "Registering defaults must not reset an explicit opt-out")
        precondition(reloaded.keepAliveCarPlay && reloaded.autoReconnectCarPlay,
                     "Disabling PiP must not change background or reconnect preferences")

        reloaded.keepAliveCarPlay = false
        precondition(!reloaded.pictureInPictureEnabled, "The background setting must not opt back into PiP")
        reloaded.pictureInPictureEnabled = true
        precondition(settings.pictureInPictureEnabled && !settings.keepAliveCarPlay,
                     "Re-enabling PiP must not enable silent background audio")
        print("画中画偏好默认值、保存与后台开关隔离测试通过")
    }
}

// Unused vehicle output types for compiling the app-level SettingsStore on a macOS test host.
struct Vehicle {}
struct VehicleStore {
    static let shared = Self()
    let selectedVehicle = Vehicle()
}
struct VehicleOutputSettings {
    init(vehicle: Vehicle) {}
}
