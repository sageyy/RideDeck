import CoreBluetooth
import NetworkExtension
import UIKit

/// 仪表蓝牙连接状态（不是头盔耳机，也不是 CarPlay 链路）。
final class InstrumentBluetoothService: NSObject, CBCentralManagerDelegate {
    static let shared = InstrumentBluetoothService()

    private var central: CBCentralManager!
    private(set) var isConnected = false
    private(set) var statusText = "蓝牙未连"
    private(set) var boundName: String?
    private(set) var boundIdentifier: String?
    var onStatus: ((Bool, String) -> Void)?

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: .main)
    }

    /// 由当前车辆写入绑定信息；切换车辆会更新绑定并断开旧连接。
    func configure(name: String?, identifier: String?) {
        if isConnected, let peripheral = connectedPeripheral {
            central.cancelPeripheralConnection(peripheral)
            connectedPeripheral = nil
        }
        boundName = name
        boundIdentifier = identifier
        update(false, "蓝牙未连")
    }

    func toggle() {
        if isConnected {
            if let peripheral = connectedPeripheral { central.cancelPeripheralConnection(peripheral) }
            connectedPeripheral = nil
            update(false, "蓝牙未连")
        } else {
            guard central.state == .poweredOn else {
                update(false, central.state == .unauthorized ? "蓝牙无权限" : "蓝牙不可用")
                return
            }
            central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
            update(false, "蓝牙搜索中")
        }
    }

    private var connectedPeripheral: CBPeripheral?
    private var scannedPeripherals: [CBPeripheral] = []

    private func update(_ connected: Bool, _ text: String) {
        isConnected = connected
        statusText = text
        onStatus?(connected, text)
        NotificationCenter.default.post(name: .instrumentStatusChanged, object: nil)
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if central.state != .poweredOn { update(false, "蓝牙不可用") }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        guard peripheral.name != nil else { return }
        if let identifier = boundIdentifier, !identifier.isEmpty {
            guard peripheral.identifier.uuidString == identifier else { return }
        } else if let name = boundName, !name.isEmpty {
            guard (peripheral.name ?? "").localizedCaseInsensitiveContains(name) else { return }
        }
        scannedPeripherals.append(peripheral)
        central.stopScan()
        connectedPeripheral = peripheral
        central.connect(peripheral, options: nil)
        update(false, "蓝牙连接中")
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        update(true, "蓝牙已连")
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        update(false, "蓝牙连接失败")
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        update(false, "蓝牙未连")
    }
}

/// 仪表 Wi-Fi 热点连接状态（与蓝牙是两个独立状态）。
final class InstrumentWiFiService {
    static let shared = InstrumentWiFiService()

    private let ssidKey = "ridedeck.dashboard.ssid"
    private let passwordKey = "ridedeck.dashboard.password"

    private(set) var isConnected = false
    private(set) var statusText = "Wi-Fi未连"
    var onStatus: ((Bool, String) -> Void)?

    var ssid: String {
        get { UserDefaults.standard.string(forKey: ssidKey) ?? "RideDeck_Dashboard" }
        set { UserDefaults.standard.set(newValue, forKey: ssidKey) }
    }

    var password: String {
        get { UserDefaults.standard.string(forKey: passwordKey) ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: passwordKey) }
    }

    func configure(ssid: String, password: String) {
        self.ssid = ssid
        self.password = password
    }

    func toggle() {
        if isConnected {
            NEHotspotConfigurationManager.shared.removeConfiguration(forSSID: ssid)
            update(false, "Wi-Fi未连")
        } else {
            let configuration = password.isEmpty
                ? NEHotspotConfiguration(ssid: ssid)
                : NEHotspotConfiguration(ssid: ssid, passphrase: password, isWEP: false)
            configuration.joinOnce = false
            NEHotspotConfigurationManager.shared.apply(configuration) { [weak self] error in
                DispatchQueue.main.async {
                    if let error {
                        self?.update(false, "Wi-Fi连接失败")
                        NSLog("RideDeck Wi-Fi 连接失败: \(error.localizedDescription)")
                    } else {
                        self?.update(true, "Wi-Fi已连")
                    }
                }
            }
            update(false, "Wi-Fi连接中")
        }
    }

    private func update(_ connected: Bool, _ text: String) {
        isConnected = connected
        statusText = text
        onStatus?(connected, text)
        NotificationCenter.default.post(name: .instrumentStatusChanged, object: nil)
    }
}
