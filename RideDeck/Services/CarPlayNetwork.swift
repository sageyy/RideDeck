import Foundation

/// Wi-Fi identity used for iAP2: never advertise a known different hotspot or link-local IP.
struct CarPlayNetwork: Equatable {
    let address: String
    let ssid: String

    static func resolve(address: String?, observedSSID: String?, boundSSID: String,
                        target: String, requiresSSID: Bool) -> Self? {
        guard let address, let local = ipv4(address), local[0] > 0, local[0] < 224,
              local[0] != 127, !(local[0] == 169 && local[1] == 254) else { return nil }
        if !requiresSSID { return .init(address: address, ssid: observedSSID ?? boundSSID) }
        if !target.isEmpty, let peer = ipv4(target), local.prefix(3) != peer.prefix(3) { return nil }
        if let observedSSID, !boundSSID.isEmpty, observedSSID != boundSSID { return nil }
        let name = observedSSID ?? boundSSID
        guard !name.isEmpty else { return nil }
        return .init(address: address, ssid: name)
    }

    private static func ipv4(_ value: String) -> [UInt8]? {
        let parts = value.split(separator: ".", omittingEmptySubsequences: false).compactMap { UInt8($0) }
        return parts.count == 4 && value.split(separator: ".", omittingEmptySubsequences: false).count == 4 ? parts : nil
    }

    static func retryDelay(failures: Int) -> TimeInterval {
        switch failures {
        case ...1: return 2
        case 2: return 4
        case 3: return 8
        default: return 15
        }
    }
}

/// Keep only the dashboard-reported name for use when iOS does not expose a current SSID.
enum RememberedInstrumentWiFi {
    private static let key = "ridedeck.lastInstrumentWiFiName"
    static var lastName: String? { UserDefaults.standard.string(forKey: key) }
    static func remember(_ name: String) {
        let value = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, value != "-", value.utf8.count <= 32 else { return }
        UserDefaults.standard.set(value, forKey: key)
    }
}
