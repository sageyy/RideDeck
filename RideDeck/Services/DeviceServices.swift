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
        // 同一辆车的重复保存不要断开已连上的仪表。
        guard boundName != name || boundIdentifier != identifier else { return }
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
    private var bindingNames: [UUID: String] = [:]
    private var bindingCompletion: (([(name: String, identifier: String)]) -> Void)?
    private var bindingWork: DispatchWorkItem?

    /// 车辆绑定用：扫描附近设备并列出名称/UUID，不自动连接。
    func scanForBinding(timeout: TimeInterval = 8,
                        completion: @escaping ([(name: String, identifier: String)]) -> Void) {
        guard central.state == .poweredOn else {
            update(false, central.state == .unauthorized ? "蓝牙无权限" : "蓝牙不可用")
            completion([])
            return
        }
        bindingWork?.cancel()
        bindingNames = [:]
        bindingCompletion = completion
        update(false, "蓝牙搜索中")
        central.scanForPeripherals(withServices: nil,
                                   options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
        let work = DispatchWorkItem { [weak self] in self?.finishBindingScan() }
        bindingWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + timeout, execute: work)
    }

    private func finishBindingScan() {
        guard let completion = bindingCompletion else { return }
        bindingCompletion = nil
        bindingWork?.cancel()
        bindingWork = nil
        central.stopScan()
        let list = bindingNames
            .map { (name: $0.value, identifier: $0.key.uuidString) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        bindingNames = [:]
        update(false, list.isEmpty ? "蓝牙未发现设备" : "蓝牙已发现 \(list.count) 台")
        DispatchQueue.main.async { completion(list) }
    }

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
        // 绑定模式只收集设备名，等用户从列表里选。
        if bindingCompletion != nil {
            if let name = peripheral.name, !name.isEmpty {
                bindingNames[peripheral.identifier] = name
            }
            return
        }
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
        get { UserDefaults.standard.string(forKey: ssidKey) ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: ssidKey) }
    }

    var password: String {
        get { UserDefaults.standard.string(forKey: passwordKey) ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: passwordKey) }
    }

    func configure(ssid: String, password: String) {
        self.ssid = ssid
        self.password = password
        DiagnosticLogStore.shared.append("[Wi-Fi] 仪表网络已配置：\(ssid.isEmpty ? "未填写名称（沿用当前网络）" : ssid)，密码 \(password.isEmpty ? "空" : "已填写")")
    }

    func toggle() {
        if isConnected {
            DiagnosticLogStore.shared.append("[Wi-Fi] 断开仪表网络 \(ssid)")
            NEHotspotConfigurationManager.shared.removeConfiguration(forSSID: ssid)
            update(false, "Wi-Fi未连")
            return
        }
        guard !ssid.isEmpty else {
            DiagnosticLogStore.shared.append("[Wi-Fi] 未配置仪表 Wi-Fi 名称，跳过自动加入")
            update(false, "Wi-Fi未配置")
            return
        }
        let configuration = password.isEmpty
            ? NEHotspotConfiguration(ssid: ssid)
            : NEHotspotConfiguration(ssid: ssid, passphrase: password, isWEP: false)
        configuration.joinOnce = false
        DiagnosticLogStore.shared.append("[Wi-Fi] 请求加入仪表网络 \(ssid)")
        let name = ssid
        NEHotspotConfigurationManager.shared.apply(configuration) { [weak self] error in
            DispatchQueue.main.async {
                if let error {
                    DiagnosticLogStore.shared.append("[Wi-Fi] 加入 \(name) 失败：\(error.localizedDescription)")
                    self?.update(false, "Wi-Fi连接失败")
                } else {
                    DiagnosticLogStore.shared.append("[Wi-Fi] 已加入 \(name)")
                    self?.update(true, "Wi-Fi已连")
                }
            }
        }
        update(false, "Wi-Fi连接中")
    }

    private func update(_ connected: Bool, _ text: String) {
        isConnected = connected
        statusText = text
        onStatus?(connected, text)
        NotificationCenter.default.post(name: .instrumentStatusChanged, object: nil)
    }
}
