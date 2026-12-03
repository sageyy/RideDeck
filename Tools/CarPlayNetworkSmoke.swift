import Foundation

@main
struct CarPlayNetworkSmoke {
    static func main() {
        func ready(_ address: String?, _ actual: String?, _ bound: String = "MOTO", _ target: String = "192.168.0.1", requiresSSID: Bool = true) -> CarPlayNetwork? {
            CarPlayNetwork.resolve(address: address, observedSSID: actual, boundSSID: bound, target: target, requiresSSID: requiresSSID)
        }
        precondition(ready(nil, "MOTO") == nil, "Wait for DHCP")
        precondition(ready("169.254.1.8", "MOTO") == nil, "Do not advertise a link-local IP")
        precondition(ready("192.168.3.4", "MOTO") == nil, "Wrong dashboard subnet")
        precondition(ready("192.168.0.8", "Home") == nil, "Reject a known different SSID even in the same subnet")
        precondition(ready("192.168.0.8", nil)?.ssid == "MOTO", "Stored SSID works without Location permission")
        precondition(ready("192.168.0.8", "MOTO", "", "")?.address == "192.168.0.8", "No vehicle binding required with a readable SSID")
        precondition(ready("192.168.0.8", nil, "", "") == nil, "A same-phone request needs Wi-Fi identity")
        precondition(ready("192.168.0.8", "MOTO", "", "", requiresSSID: false)?.ssid == "MOTO", "BLE receiver advertises detected SSID")
        precondition(ready("192.168.0.8", nil, "", "", requiresSSID: false)?.ssid == "", "iPad receiver can wait without credentials")
        precondition(ready("192.168.0.8", "MOTO") != ready("192.168.0.9", "MOTO"), "IP changes require a new advertised session")
        precondition([1, 2, 3, 4, 100].map(CarPlayNetwork.retryDelay(failures:)) == [2, 4, 8, 15, 15])
        print("CarPlay network / retry policy passed")
    }
}
