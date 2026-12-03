import Foundation

/// Preferences are stored separately from editable vehicle fields and keyed by stable UUID.
/// Upgrades copy the old global output profile only to the car selected at first launch.
struct VehicleOutputPreferenceStore {
    private let defaults: UserDefaults
    private let prefix = "ridedeck.vehicleOutput.v1."
    private let migrationKey = "ridedeck.vehicleOutput.didMigrate"

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    func values(for vehicleID: UUID) -> [String: Any] {
        defaults.dictionary(forKey: prefix + vehicleID.uuidString) ?? [:]
    }

    func set(_ value: Any?, forKey key: String, vehicleID: UUID) {
        var profile = values(for: vehicleID)
        profile[key] = value
        defaults.set(profile, forKey: prefix + vehicleID.uuidString)
    }

    func remove(vehicleID: UUID) { defaults.removeObject(forKey: prefix + vehicleID.uuidString) }

    func migrateLegacy(to vehicleID: UUID) {
        guard !defaults.bool(forKey: migrationKey) else { return }
        var profile = values(for: vehicleID)
        let legacyKeys = [
            "ridedeck.settings.rightHandDrive", "ridedeck.settings.carPlayAudio", "ridedeck.settings.carPlayAppearance",
            "ridedeck.settings.resolution", "ridedeck.settings.followDashboardScreen", "ridedeck.settings.cfmotoOutput",
            "ridedeck.settings.cfmotoAddress", "ridedeck.settings.cfmotoScreen", "ridedeck.settings.dashboardOutput",
            "ridedeck.browserPort", "ridedeck.browserHTTPS", "ridedeck.browserPerformance", "ridedeck.showTouches",
            "ridedeck.zeehoCanvas", "ridedeck.zeehoFPS", "ridedeck.zeehoVideoMode", "ridedeck.iconSize",
            "ridedeck.aspectRatio", "ridedeck.connectionMode", "ridedeck.remoteReceiverID", "ridedeck.audioRoute"
        ]
        let legacyAddresses = defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix("ridedeck.outputIP.") }
        for key in legacyKeys + legacyAddresses where profile[key] == nil {
            profile[key] = defaults.object(forKey: key)
        }
        defaults.set(profile, forKey: prefix + vehicleID.uuidString)
        defaults.set(true, forKey: migrationKey)
    }
}
