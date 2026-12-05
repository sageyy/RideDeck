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
        let instrumentLink = ready("192.168.0.8", nil)!
        func instrumentWiFi(_ address: String?, _ ssid: String?, _ binding: String, _ link: CarPlayNetwork?) -> Bool {
            CarPlayNetwork.confirmsInstrumentWiFi(address: address, knownSSID: ssid, boundSSID: binding, instrumentLink: link)
        }
        precondition(instrumentWiFi("192.168.0.8", "MOTO", "MOTO", nil), "匹配系统 SSID 不依赖投屏")
        precondition(instrumentWiFi("192.168.0.8", nil, "MOTO", instrumentLink), "仪表握手可补足 SSID 读取限制")
        precondition(instrumentWiFi("192.168.0.8", "MOTO", "", instrumentLink), "未配置绑定时，已验证的仪表会话仍可显示已连接")
        precondition(!instrumentWiFi("192.168.0.8", nil, "MOTO", nil), "仅有 IP 或停止会话后不能猜测车辆 Wi-Fi")
        precondition(!instrumentWiFi("192.168.0.8", "Home", "MOTO", instrumentLink), "已知 SSID 不同优先排除")
        precondition(!instrumentWiFi("192.168.0.8", "Home", "", nil), "普通 Wi-Fi 不当作车辆热点")
        precondition(!instrumentWiFi("192.168.0.8", nil, "OTHER", instrumentLink), "车辆绑定变化后不沿用旧证据")
        precondition(!instrumentWiFi("192.168.0.9", nil, "MOTO", instrumentLink), "IP 变化后不沿用旧证据")
        precondition(!instrumentWiFi(nil, "MOTO", "MOTO", instrumentLink), "掉线后无地址时不显示已连")
        precondition(InstrumentBluetoothIdentity.matches(name: " AURA ", boundName: "aura"))
        precondition(!InstrumentBluetoothIdentity.matches(name: "AURA Headset", boundName: "AURA"))
        precondition(!InstrumentBluetoothIdentity.matches(name: "头盔", boundName: nil))
        func bleConnected(systemAudio: Bool, app: Bool, peer: Bool, cached: Bool, poweredOn: Bool,
                          instrumentLink: Bool = false) -> Bool {
            InstrumentBluetoothConnection.isConnected(systemAudio: systemAudio, appConnected: app,
                peerEventConnected: peer, cachedPeripheralConnected: cached, centralPoweredOn: poweredOn,
                instrumentLinkConnected: instrumentLink)
        }
        precondition(bleConnected(systemAudio: false, app: true, peer: false, cached: false, poweredOn: true))
        precondition(bleConnected(systemAudio: false, app: false, peer: true, cached: false, poweredOn: true))
        precondition(bleConnected(systemAudio: false, app: false, peer: false, cached: true, poweredOn: true),
                     "系统已连接但 App 未收到回调时仍应显示已连接")
        precondition(!bleConnected(systemAudio: false, app: false, peer: false, cached: true, poweredOn: false),
                     "蓝牙关闭时不能沿用缓存连接")
        precondition(!bleConnected(systemAudio: false, app: false, peer: false, cached: false, poweredOn: true),
                     "没有连接证据时显示未连接")
        precondition(bleConnected(systemAudio: true, app: false, peer: false, cached: false, poweredOn: false),
                     "系统蓝牙音频路由是独立证据")
        InstrumentLinkEvidence.clear()
        precondition(!InstrumentLinkEvidence.matches(boundName: "CFMOTO-58b04a"))
        InstrumentLinkEvidence.connected(name: " CFMOTO-58b04a ")
        precondition(InstrumentLinkEvidence.matches(boundName: "cfmoto-58b04a"),
                     "仪表自报 HUName 可确认同名经典蓝牙已连接")
        precondition(!InstrumentLinkEvidence.matches(boundName: "OTHER"))
        precondition(bleConnected(systemAudio: false, app: false, peer: false, cached: false,
                                  poweredOn: true, instrumentLink: true))
        InstrumentLinkEvidence.clear()
        precondition(KeyframeWaitPolicy.retryInterval > 0 && KeyframeWaitPolicy.retryInterval <= 1,
                     "关键帧重试间隔既要给事件通道时间，也必须尽快停止")
        precondition(KeyframeWaitPolicy.shouldRetry(attempt: 0))
        precondition(KeyframeWaitPolicy.shouldRetry(attempt: KeyframeWaitPolicy.maximumAttempts - 1))
        precondition(!KeyframeWaitPolicy.shouldRetry(attempt: KeyframeWaitPolicy.maximumAttempts),
                     "等待首帧必须是有界重试，不能一直唤醒 iPhone")
        print("CarPlay 网络、仪表连接状态、证据判定和重试策略测试通过")
    }
}
