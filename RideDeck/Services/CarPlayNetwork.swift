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

    /// A readable SSID takes precedence over handshake evidence. A local IP and a configured
    /// (but unreadable) SSID alone cannot establish that the phone has joined the dashboard.
    static func confirmsInstrumentWiFi(address: String?, knownSSID: String?, boundSSID: String,
                                      instrumentLink: Self?) -> Bool {
        guard let address else { return false }
        if let knownSSID, !boundSSID.isEmpty { return knownSSID == boundSSID }
        guard let instrumentLink, instrumentLink.address == address, !instrumentLink.ssid.isEmpty else { return false }
        return (knownSSID == nil || knownSSID == instrumentLink.ssid)
            && (boundSSID.isEmpty || boundSSID == instrumentLink.ssid)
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

/// Do not report a similarly named headset/other vehicle as the selected dashboard.
enum InstrumentBluetoothIdentity {
    static func matches(name: String?, boundName: String?) -> Bool {
        guard let name = name?.trimmingCharacters(in: .whitespacesAndNewlines),
              let boundName = boundName?.trimmingCharacters(in: .whitespacesAndNewlines),
              !name.isEmpty, !boundName.isEmpty else { return false }
        return name.caseInsensitiveCompare(boundName) == .orderedSame
    }
}

/// 仪表在 PXC 握手时自报的 HUName（例如 CFMOTO-58b04a）。经典蓝牙 HID/SPP
/// 设备不出现在 CoreBluetooth，也不一定进入音频路由；这条证据可用于首页状态。
enum InstrumentLinkEvidence {
    private static let lock = NSLock()
    private static var dashboardName: String?

    static func connected(name: String) {
        let value = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        lock.lock(); dashboardName = value; lock.unlock()
    }

    static func clear() {
        lock.lock(); dashboardName = nil; lock.unlock()
    }

    static func matches(boundName: String?) -> Bool {
        lock.lock(); let name = dashboardName; lock.unlock()
        return InstrumentBluetoothIdentity.matches(name: name, boundName: boundName)
    }
}

/// One instance per RTSP listener, mutated only on the receiver queue. Bonjour
/// publication and the TCP-ready event can arrive in either order.
final class CarPlayListenerStartup {
    static let bonjourTimeout: TimeInterval = 2

    enum Action: Equatable {
        case waitForBonjour
        case start(port: UInt16, usedBonjourFallback: Bool)
    }

    private let waitsForBonjour: Bool
    private var port: UInt16?
    private var published = false
    private var started = false

    init(waitsForBonjour: Bool) { self.waitsForBonjour = waitsForBonjour }

    func listenerReady(port: UInt16) -> Action? {
        guard self.port == nil else { return nil }
        self.port = port
        return startIfReady() ?? .waitForBonjour
    }

    func bonjourChanged(published: Bool) -> Action? {
        self.published = published
        return startIfReady()
    }

    func bonjourTimedOut() -> Action? { startIfReady(allowFallback: true) }

    private func startIfReady(allowFallback: Bool = false) -> Action? {
        guard let port, !started, !waitsForBonjour || published || allowFallback else { return nil }
        started = true
        return .start(port: port, usedBonjourFallback: waitsForBonjour && !published)
    }
}

/// Browser connection is not evidence of an active iPhone control session.
enum BrowserCarPlaySourceState: Equatable {
    case awaitingControl, controlDelayed, awaitingVideo

    var canRequestKeyframe: Bool { self == .awaitingVideo }

    mutating func noteControlDelay() -> Bool {
        guard self == .awaitingControl else { return false }
        self = .controlDelayed
        return true
    }

    mutating func noteControlConnection() -> Bool {
        guard self != .awaitingVideo else { return false }
        self = .awaitingVideo
        return true
    }
}

/// 浏览器等待首个关键帧时的有界重试。事件通道可能晚于 HTTP 页面建立，
/// 第一次请求不能因为没有接收者就永久放弃。
enum KeyframeWaitPolicy {
    static let retryInterval: TimeInterval = 1
    static let maximumAttempts = 12

    static func shouldRetry(attempt: Int) -> Bool { attempt < maximumAttempts }
}

/// 爱车页只汇总已确认的连接证据。系统可能在 App 启动前就已完成配对回连，
/// 此时不能要求 App 必须收到 didConnect 或连接事件才显示已连接。
enum InstrumentBluetoothConnection {
    static func isConnected(systemAudio: Bool,
                            appConnected: Bool,
                            peerEventConnected: Bool,
                            cachedPeripheralConnected: Bool,
                            centralPoweredOn: Bool,
                            instrumentLinkConnected: Bool = false) -> Bool {
        systemAudio || (centralPoweredOn && (appConnected || peerEventConnected || cachedPeripheralConnected || instrumentLinkConnected))
    }
}
