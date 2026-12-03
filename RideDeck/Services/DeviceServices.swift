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
        if bindingCompletion == nil { central.stopScan() }
        if let peripheral = connectedPeripheral {
            central.cancelPeripheralConnection(peripheral)
            connectedPeripheral = nil
        }
        boundName = name
        boundIdentifier = identifier
        update(false, "蓝牙未连")
    }

    func connectIfBound() {
        guard !isConnected, connectedPeripheral == nil, !central.isScanning,
              boundIdentifier?.isEmpty == false || boundName?.isEmpty == false else { return }
        toggle()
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
        central.stopScan()
        connectedPeripheral = peripheral
        central.connect(peripheral, options: nil)
        update(false, "蓝牙连接中")
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard connectedPeripheral === peripheral else { return }
        update(true, "蓝牙已连")
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        guard connectedPeripheral === peripheral else { return }
        connectedPeripheral = nil
        update(false, "蓝牙连接失败")
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        guard connectedPeripheral === peripheral else { return }
        connectedPeripheral = nil
        update(false, "蓝牙未连")
    }
}

/// 系统 Wi-Fi 与 CarPlay 会话是独立状态；加入请求完成不等于已经拿到 IP。
final class InstrumentWiFiService {
    static let shared = InstrumentWiFiService()

    private(set) var isConnected = false
    private(set) var statusText = "Wi-Fi 未连"
    private(set) var currentSSID: String?
    private(set) var verifiedSSID: String?
    private var verifiedAddress: String?
    private var observationAddress: String?
    private var observationID: UUID?
    private var joinID: UUID?
    private var lastJoin: TimeInterval = -.infinity
    private var lastLookup: TimeInterval = -.infinity
    private(set) var ssid = ""
    private(set) var password = ""
    private(set) var channel: UInt8 = 36
    private(set) var isOpen = false

    var address: String? { ReceiverConfiguration.wifiIPv4Address() }
    var isLookingUp: Bool { observationID != nil }

    func configure(ssid: String, password: String, channel: UInt8 = 36, isOpen: Bool = false) {
        let name = ssid.trimmingCharacters(in: .whitespacesAndNewlines)
        guard self.ssid != name || self.password != password || self.channel != channel || self.isOpen != isOpen else { return }
        self.ssid = name; self.password = password; self.channel = channel; self.isOpen = isOpen
        joinID = nil; lastJoin = -.infinity
        refresh(force: true)
    }

    func toggle() {
        // 不删除系统保存的热点密码；App 也不能断开由用户在设置中加入的网络。
        if isConnected || ssid.isEmpty || (!isOpen && password.isEmpty) {
            UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!)
        } else {
            joinIfNeeded(userInitiated: true)
        }
    }

    func refresh(force: Bool = false) {
        let address = self.address
        if observationAddress != address {
            observationAddress = address; currentSSID = nil; observationID = nil
        }
        if verifiedAddress != address { verifiedAddress = nil; verifiedSSID = nil }
        let now = ProcessInfo.processInfo.systemUptime
        if let address, observationID == nil, force || now - lastLookup >= 5 {
            lastLookup = now
            let id = UUID(); observationID = id
            NEHotspotNetwork.fetchCurrent { [weak self] network in
                DispatchQueue.main.async {
                    guard let self, self.observationID == id, self.address == address else { return }
                    self.observationID = nil
                    self.currentSSID = network?.ssid
                    if let name = network?.ssid {
                        self.verifiedSSID = name; self.verifiedAddress = address
                    }
                    self.publish()
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
                guard let self, self.observationID == id else { return }
                self.observationID = nil
                self.publish()
            }
        }
        publish()
    }

    func joinIfNeeded(userInitiated: Bool = false) {
        guard !ssid.isEmpty, currentSSID != ssid, !(verifiedSSID == ssid && verifiedAddress == address),
              joinID == nil, UIApplication.shared.applicationState == .active,
              isOpen || !password.isEmpty else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard userInitiated || now - lastJoin >= 25 else { return }
        let id = UUID(), name = ssid, oldAddress = address
        joinID = id; lastJoin = now
        publish()
        DiagnosticLogStore.shared.append("[Wi-Fi] 请求加入仪表网络「\(name)」")
        WiFiAutoJoin.join(ssid: name, password: password, isOpen: isOpen) { [weak self] result in
            DispatchQueue.main.async {
                guard let self, self.joinID == id else { return }
                self.joinID = nil
                switch result {
                case .success(let outcome):
                    // fetchCurrent 可能因签名或定位权限返回 nil；记录系统确认过的绑定和当时的 IP。
                    if let address = self.address, outcome == .alreadyAssociated || address != oldAddress {
                        self.verifiedSSID = name; self.verifiedAddress = address; self.currentSSID = nil
                    }
                    DiagnosticLogStore.shared.append("[Wi-Fi] 系统接受加入「\(name)」请求，等待有效 IP")
                case .failure(let error):
                    DiagnosticLogStore.shared.append("[Wi-Fi] \(WiFiAutoJoin.describe(error))")
                }
                self.refresh(force: true)
            }
        }
    }

    private func publish() {
        let name = currentSSID ?? verifiedSSID
        let connected = address != nil && (ssid.isEmpty || name == ssid)
        let text: String
        if connected { text = "Wi-Fi 已连" }
        else if joinID != nil { text = "Wi-Fi 加入中" }
        else if let name { text = "当前 Wi-Fi：\(name)" }
        else if address != nil { text = "Wi-Fi 已连 · 待确认" }
        else { text = "Wi-Fi 未连" }
        guard isConnected != connected || statusText != text else { return }
        isConnected = connected; statusText = text
        NotificationCenter.default.post(name: .instrumentStatusChanged, object: nil)
    }
}
