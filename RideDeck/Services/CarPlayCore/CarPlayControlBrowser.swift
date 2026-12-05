import Foundation
import Network
import Darwin

/// Observes the phone's CarPlay control service. Discovery is always diagnostic;
/// a connection invite is only sent for an explicitly supplied local address so
/// unrelated peers on the same LAN are never contacted.
final class CarPlayControlBrowser {
    private var browser: NWBrowser?
    private var connection: NWConnection?
    private var generation = UUID()
    private var invited = false
    private var discovered = false
    var onLog: ((String) -> Void)?

    func start(inviteAddress: String? = nil) {
        stop()
        let run = generation
        let browser = NWBrowser(for: .bonjourWithTXTRecord(type: "_carplay-ctrl._tcp", domain: nil), using: .tcp)
        self.browser = browser
        browser.stateUpdateHandler = { [weak self] state in
            guard let self, self.generation == run else { return }
            switch state {
            case .ready:
                self.onLog?(CWL("CarPlay 控制服务发现已启动"))
            case .failed(let error):
                self.onLog?(CWL("CarPlay 控制服务发现失败：{1}", [String(describing: error.localizedDescription)]))
            default: break
            }
        }
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            guard let self, self.generation == run else { return }
            if !results.isEmpty { self.discovered = true }
            self.onLog?(CWL("发现 {1} 个 CarPlay 控制服务", [String(describing: results.count)]))
            for result in results {
                let endpointText = String(describing: result.endpoint)
                self.onLog?(CWL("CarPlay 控制端点：{1}", [endpointText]))
                guard let inviteAddress, !self.invited, endpointText.contains(inviteAddress) else { continue }
                self.invited = true
                self.sendConnectInvite(to: result.endpoint, generation: run)
            }
        }
        browser.start(queue: .main)
        for delay in [2.0, 8.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, self.generation == run, !self.discovered, !self.invited else { return }
                self.onLog?(CWL("暂未发现 CarPlay 控制服务（已等待 {1} 秒）", [String(describing: Int(delay))]))
            }
        }
    }

    func stop() {
        generation = UUID()
        browser?.cancel(); browser = nil
        connection?.cancel(); connection = nil
        invited = false; discovered = false
    }

    private func sendConnectInvite(to endpoint: NWEndpoint, generation: UUID) {
        let connection = NWConnection(to: endpoint, using: .tcp)
        self.connection = connection
        let host: String
        if case .hostPort(let endpointHost, let port) = endpoint {
            host = "\(endpointHost):\(port.rawValue)"
        } else {
            host = "localhost"
        }
        let request = "GET /ctrl-int/1/connect HTTP/1.1\r\nHost: \(host)\r\nConnection: close\r\n\r\n"
        onLog?(CWL("正在向 CarPlay 控制服务发送连接邀请：{1}", [host]))
        connection.stateUpdateHandler = { [weak self, weak connection] state in
            guard let self, let connection, self.generation == generation else { return }
            switch state {
            case .ready:
                connection.send(content: Data(request.utf8), completion: .contentProcessed { error in
                    guard self.generation == generation else { return }
                    if let error {
                        self.onLog?(CWL("CarPlay 控制邀请失败：{1}", [String(describing: error.localizedDescription)]))
                        connection.cancel()
                        return
                    }
                    connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { data, _, _, error in
                        guard self.generation == generation else { return }
                        let status = data.flatMap { String(data: $0, encoding: .utf8) }?
                            .components(separatedBy: "\r\n").first ?? ""
                        if let error {
                            self.onLog?(CWL("CarPlay 控制邀请失败：{1}", [String(describing: error.localizedDescription)]))
                        } else {
                            self.onLog?(CWL("CarPlay 控制邀请响应：{1}", [status.isEmpty ? "无" : status]))
                        }
                        connection.cancel()
                    }
                })
            case .failed(let error):
                self.onLog?(CWL("CarPlay 控制邀请失败：{1}", [String(describing: error.localizedDescription)]))
                self.connection = nil
            case .cancelled:
                self.connection = nil
            default: break
            }
        }
        connection.start(queue: .main)
    }
}

/// Explicitly choose a TDS Car Kit
/// receiver, then use the source iPhone's accessory transport to request that display.
final class TDSCarKitReceiverBrowser: NSObject, NetServiceBrowserDelegate, NetServiceDelegate {
    struct Target: Equatable {
        let name: String
        let address: String
        let port: UInt16
        let deviceID: String
    }
    private var browser: NetServiceBrowser?
    private var services: [NetService] = []
    private var resolved: [ObjectIdentifier: Target] = [:]
    var onTargets: (([Target]) -> Void)?
    var onLog: ((String) -> Void)?
    func start() {
        stop()
        let browser = NetServiceBrowser(); self.browser = browser; browser.delegate = self
        browser.searchForServices(ofType: ReceiverConfiguration.discoveryType, inDomain: "local.")
    }
    func stop() {
        browser?.delegate = nil; browser?.stop(); browser = nil
        services.forEach { $0.delegate = nil; $0.stop() }; services = []; resolved = [:]
    }
    func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
        guard browser === self.browser else { return }
        services.append(service); service.delegate = self; service.resolve(withTimeout: 8)
    }
    func netServiceBrowser(_ browser: NetServiceBrowser, didRemove service: NetService, moreComing: Bool) {
        guard browser === self.browser else { return }
        let removed = services.filter { $0.name == service.name && $0.type == service.type && $0.domain == service.domain }
        removed.forEach { resolved.removeValue(forKey: ObjectIdentifier($0)); $0.delegate = nil; $0.stop() }
        services.removeAll { candidate in removed.contains { $0 === candidate } }; publish()
    }
    func netServiceBrowser(_ browser: NetServiceBrowser, didNotSearch errorDict: [String: NSNumber]) {
        onLog?(CWL("接收端发现失败：{1}", [String(describing: errorDict)]))
    }
    func netServiceDidResolveAddress(_ sender: NetService) {
        guard services.contains(where: { $0 === sender }), let txtData = sender.txtRecordData() else { return }
        let txt = NetService.dictionary(fromTXTRecord: txtData)
        guard txt["app"] == Data("TDSCarKit".utf8),
              let deviceID = txt["deviceid"].flatMap({ String(data: $0, encoding: .utf8) }),
              deviceID.range(of: "^[0-9A-Fa-f]{2}(:[0-9A-Fa-f]{2}){5}$", options: .regularExpression) != nil,
              deviceID.caseInsensitiveCompare(ReceiverConfiguration.persistentDeviceID()) != .orderedSame,
              let port = UInt16(exactly: sender.port), port > 0 else { return }
        for data in sender.addresses ?? [] {
            var address = sockaddr_in()
            guard data.count >= MemoryLayout<sockaddr_in>.size else { continue }
            _ = withUnsafeMutableBytes(of: &address) { data.copyBytes(to: $0, count: MemoryLayout<sockaddr_in>.size) }
            guard address.sin_family == sa_family_t(AF_INET) else { continue }
            let numeric = UInt32(bigEndian: address.sin_addr.s_addr)
            guard numeric >> 24 != 0, numeric >> 24 != 127, numeric >> 24 < 224 else { continue }
            var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            guard inet_ntop(AF_INET, &address.sin_addr, &buffer, socklen_t(buffer.count)) != nil else { continue }
            let target = Target(name: sender.name, address: String(cString: buffer), port: port, deviceID: deviceID)
            resolved[ObjectIdentifier(sender)] = target
            onLog?(CWL("发现接收端 {1}，地址 {2}:{3}", [String(describing: target.name), String(describing: target.address), String(describing: target.port)]))
            publish(); return
        }
    }
    private func publish() {
        var unique: [String: Target] = [:]
        resolved.values.forEach { unique[$0.deviceID.uppercased()] = $0 }
        onTargets?(unique.values.sorted { $0.name < $1.name })
    }
}
