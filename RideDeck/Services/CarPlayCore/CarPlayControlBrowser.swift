import Foundation
import Network

/// 观察本机 iPhone 的 CarPlay 控制服务（`_carplay-ctrl._tcp`）。
/// 只做日志诊断：确认 iOS 在收到 0x4301 后是否真的开始连接播放端。
final class CarPlayControlBrowser {
    private var browser: NWBrowser?
    var onLog: ((String) -> Void)?

    func start() {
        stop()
        let browser = NWBrowser(for: .bonjourWithTXTRecord(type: "_carplay-ctrl._tcp", domain: nil), using: .tcp)
        self.browser = browser
        browser.stateUpdateHandler = { [weak self] state in
            if case .failed(let error) = state {
                self?.onLog?(CWL("CarPlay 控制服务发现失败：\(error.localizedDescription)"))
            }
        }
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            self?.onLog?(CWL("发现 \(results.count) 个 CarPlay 控制服务"))
            for result in results {
                self?.onLog?(CWL("CarPlay 控制端点：\(result.endpoint)"))
            }
        }
        browser.start(queue: .main)
    }

    func stop() {
        browser?.cancel()
        browser = nil
    }
}
