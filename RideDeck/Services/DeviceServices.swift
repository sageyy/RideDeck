import AVFoundation
import CoreBluetooth
import NetworkExtension
import UIKit

/// 仪表蓝牙状态。只认可当前车辆绑定的 BLE 设备或同名的系统蓝牙音频路由。
final class InstrumentBluetoothService: NSObject, CBCentralManagerDelegate {
    static let shared = InstrumentBluetoothService()

    private var central: CBCentralManager!
    private(set) var isConnected = false
    private(set) var statusText = "蓝牙未连"
    private var boundName: String?
    private var boundID: UUID?
    private var vehicleID: UUID?
    private var peripheral: CBPeripheral?
    private var connectedByApp = false
    private var systemPeerConnected = false
    private var registeredPeer: UUID?
    private var pendingPowerOn = false
    private var connectionTimeout: DispatchWorkItem?
    private var bindingNames: [UUID: String] = [:]
    private var bindingCompletion: (([(name: String, identifier: String)]) -> Void)?
    private var bindingWork: DispatchWorkItem?
    private var bleStatus = "蓝牙未连"

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: .main)
        NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification,
                                               object: nil, queue: .main) { [weak self] _ in self?.refresh() }
    }

    func configure(vehicleID: UUID, name: String?, identifier: String?) {
        let name = name?.trimmingCharacters(in: .whitespacesAndNewlines)
        let id = identifier.flatMap(UUID.init(uuidString:))
        guard self.vehicleID != vehicleID || boundName != name || boundID != id else { return }
        clearConnection()
        InstrumentLinkEvidence.clear()
        if boundID != id { systemPeerConnected = false }
        self.vehicleID = vehicleID
        boundName = name
        boundID = id
        bleStatus = "蓝牙未连"
        observeBoundPeer()
        refresh()
    }

    func connectIfBound() {
        refresh()
        guard hasBinding, !isConnected, peripheral == nil, connectionTimeout == nil,
              bindingCompletion == nil else { return }
        if central.state == .unknown || central.state == .resetting { pendingPowerOn = true; return }
        guard central.state == .poweredOn else { return }
        if let boundID, let known = central.retrievePeripherals(withIdentifiers: [boundID]).first {
            connect(known)
        } else {
            central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
            bleStatus = "蓝牙搜索中"
            beginConnectionTimeout()
            refresh()
        }
    }

    func toggle() {
        refresh()
        if peripheral != nil || pendingPowerOn || connectionTimeout != nil {
            clearConnection()
            bleStatus = "蓝牙未连"
            refresh()
        } else if isConnected {
            // App 无法断开系统或其他 App 正在使用的蓝牙设备。
            UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!)
        } else if !hasBinding {
            bleStatus = "请先绑定仪表蓝牙"
            refresh()
        } else if central.state == .unauthorized {
            UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!)
        } else {
            connectIfBound()
        }
    }

    private var hasBinding: Bool { boundID != nil || boundName?.isEmpty == false }

    func refresh() {
        let session = AVAudioSession.sharedInstance()
        // 经典蓝牙 HID/SPP 设备不出现在 CoreBluetooth，也不一定是当前音频输出；
        // HFP 设备即使未被选为输出，通常仍会出现在可用输入中。
        let systemPorts = session.currentRoute.outputs + session.currentRoute.inputs + (session.availableInputs ?? [])
        let systemAudio = systemPorts.contains { port in
            switch port.portType {
            case .bluetoothA2DP, .bluetoothHFP, .bluetoothLE:
                return InstrumentBluetoothIdentity.matches(name: port.portName, boundName: boundName)
            default: return false
            }
        }
        let centralPoweredOn = central.state == .poweredOn
        let cachedPeripheralConnected: Bool
        if centralPoweredOn, let boundID {
            cachedPeripheralConnected = central.retrievePeripherals(withIdentifiers: [boundID])
                .contains { $0.state == .connected }
        } else {
            cachedPeripheralConnected = false
        }
        let connected = InstrumentBluetoothConnection.isConnected(
            systemAudio: systemAudio,
            appConnected: connectedByApp,
            peerEventConnected: systemPeerConnected,
            cachedPeripheralConnected: cachedPeripheralConnected,
            centralPoweredOn: centralPoweredOn,
            instrumentLinkConnected: InstrumentLinkEvidence.matches(boundName: boundName))
        let text: String
        if connected { text = "蓝牙已连" }
        else if central.state == .unauthorized { text = "蓝牙无权限" }
        else if central.state != .poweredOn && central.state != .unknown { text = "蓝牙不可用" }
        else if bindingCompletion != nil { text = "蓝牙搜索中" }
        else { text = bleStatus }
        guard connected != isConnected || text != statusText else { return }
        isConnected = connected
        statusText = text
        NotificationCenter.default.post(name: .instrumentStatusChanged, object: nil)
    }

    private func observeBoundPeer() {
        guard central.state == .poweredOn, registeredPeer != boundID else { return }
        registeredPeer = boundID
        if let boundID {
            central.registerForConnectionEvents(options: [.peripheralUUIDs: [boundID]])
        } else {
            central.registerForConnectionEvents(options: nil)
        }
    }

    private func connect(_ candidate: CBPeripheral) {
        central.stopScan()
        peripheral = candidate
        if candidate.state == .connected {
            bleStatus = "蓝牙未连"
            connectedByApp = true
            connectionTimeout?.cancel(); connectionTimeout = nil
        } else {
            central.connect(candidate, options: nil)
            bleStatus = "蓝牙连接中"
            beginConnectionTimeout()
        }
        refresh()
    }

    private func beginConnectionTimeout() {
        connectionTimeout?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.bleStatus = self.peripheral == nil ? "蓝牙未发现仪表" : "蓝牙连接超时"
            self.clearConnection()
            self.refresh()
        }
        connectionTimeout = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 10, execute: work)
    }

    private func clearConnection() {
        pendingPowerOn = false
        connectionTimeout?.cancel(); connectionTimeout = nil
        if bindingCompletion == nil && central.state == .poweredOn { central.stopScan() }
        if let peripheral {
            self.peripheral = nil
            if central.state == .poweredOn { central.cancelPeripheralConnection(peripheral) }
        }
        connectedByApp = false
    }

    /// 车辆绑定用：只列出设备，不打断已经建立的仪表连接。
    func scanForBinding(timeout: TimeInterval = 8,
                        completion: @escaping ([(name: String, identifier: String)]) -> Void) {
        guard central.state == .poweredOn else { refresh(); completion([]); return }
        if connectionTimeout != nil { clearConnection(); bleStatus = "蓝牙未连" }
        bindingWork?.cancel()
        bindingNames = [:]
        bindingCompletion = completion
        central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
        let work = DispatchWorkItem { [weak self] in self?.finishBindingScan() }
        bindingWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + timeout, execute: work)
        refresh()
    }

    private func finishBindingScan() {
        guard let completion = bindingCompletion else { return }
        bindingCompletion = nil
        bindingWork?.cancel(); bindingWork = nil
        if central.state == .poweredOn { central.stopScan() }
        let list = bindingNames.map { (name: $0.value, identifier: $0.key.uuidString) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        bindingNames = [:]
        refresh()
        DispatchQueue.main.async { completion(list) }
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if central.state == .poweredOn {
            observeBoundPeer()
            if pendingPowerOn { pendingPowerOn = false; connectIfBound() }
        } else if central.state != .unknown {
            let wasConnecting = pendingPowerOn || peripheral != nil || connectionTimeout != nil
            clearConnection()
            registeredPeer = nil; systemPeerConnected = false
            bleStatus = "蓝牙未连"
            pendingPowerOn = central.state == .resetting && wasConnecting
            finishBindingScan()
        }
        refresh()
    }

    func centralManager(_ central: CBCentralManager, connectionEventDidOccur event: CBConnectionEvent,
                        for peripheral: CBPeripheral) {
        guard central.state == .poweredOn, boundID == peripheral.identifier else { return }
        systemPeerConnected = event == .peerConnected
        if event == .peerDisconnected, connectedByApp, let local = self.peripheral,
           local.identifier == peripheral.identifier, local.state != .connected {
            finishConnection(local, status: "蓝牙未连")
        }
        refresh()
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let name = (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? peripheral.name
        if bindingCompletion != nil {
            if let name, !name.isEmpty { bindingNames[peripheral.identifier] = name }
            return
        }
        guard connectionTimeout != nil, self.peripheral == nil else { return }
        if let boundID {
            guard peripheral.identifier == boundID else { return }
        } else {
            guard InstrumentBluetoothIdentity.matches(name: name, boundName: boundName) else { return }
        }
        if (advertisementData[CBAdvertisementDataIsConnectable] as? NSNumber)?.boolValue == false { return }
        connect(peripheral)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard self.peripheral === peripheral else { return }
        connectedByApp = true
        connectionTimeout?.cancel(); connectionTimeout = nil
        bleStatus = "蓝牙未连"
        refresh()
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        finishConnection(peripheral, status: "蓝牙连接失败")
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        finishConnection(peripheral, status: "蓝牙未连")
    }

    private func finishConnection(_ peripheral: CBPeripheral, status: String) {
        guard self.peripheral === peripheral else { return }
        self.peripheral = nil
        connectedByApp = false
        connectionTimeout?.cancel(); connectionTimeout = nil
        bleStatus = status
        refresh()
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
    private var liveInstrumentNetwork: CarPlayNetwork?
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
        liveInstrumentNetwork = nil
        joinID = nil; lastJoin = -.infinity
        refresh(force: true)
    }

    /// 只由本机当前仪表协议会话在握手成功、掉线或停止时更新。
    func setInstrumentNetwork(_ network: CarPlayNetwork?) {
        liveInstrumentNetwork = network
        publish()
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
        if liveInstrumentNetwork?.address != address { liveInstrumentNetwork = nil }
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
        guard !ssid.isEmpty, !matchesInstrument(address: address),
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

    private func matchesInstrument(address: String?) -> Bool {
        CarPlayNetwork.confirmsInstrumentWiFi(address: address,
            knownSSID: currentSSID ?? (verifiedAddress == address ? verifiedSSID : nil),
            boundSSID: ssid, instrumentLink: liveInstrumentNetwork)
    }

    private func publish() {
        let address = self.address
        let name = currentSSID ?? verifiedSSID
        let connected = matchesInstrument(address: address)
        let text: String
        if connected { text = "Wi-Fi 已连" }
        else if joinID != nil { text = "Wi-Fi 加入中" }
        else if let name, !ssid.isEmpty { text = "当前 Wi-Fi：\(name)" }
        else if address != nil { text = "Wi-Fi 已连 · 待确认" }
        else { text = "Wi-Fi 未连" }
        guard isConnected != connected || statusText != text else { return }
        isConnected = connected; statusText = text
        NotificationCenter.default.post(name: .instrumentStatusChanged, object: nil)
    }
}
