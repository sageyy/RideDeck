import CoreGraphics
import Foundation

@main
struct DashboardSkinSmoke {
    static func main() {
        let suite = "ridedeck-dashboard-smoke-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = VehicleOutputPreferenceStore(defaults: defaults)
        let spring = UUID(), other = UUID()
        func load(_ skin: DashboardSkin, vehicle: UUID? = nil) -> DashboardSkinConfiguration {
            DashboardSkinConfiguration(skin: skin, stored: store.values(for: vehicle ?? spring)[skin.configurationKey] as? [String: String])
        }
        for skin in DashboardSkin.allCases {
            let configuration = load(skin)
            precondition(configuration.overrides.isEmpty)
            precondition(skin.slots.suffix(3).elementsEqual(DashboardSlot.footer))
            if skin != .navigation {
                precondition(configuration[.left] == .lean && configuration[.center] == .lateralG && configuration[.right] == .battery)
            }
        }
        var navigation = load(.navigation)
        precondition(navigation[.secondary] == .lean && navigation[.left] == .altitude && navigation[.right] == .weather)
        navigation[.secondary] = .longitudinalG
        navigation[.right] = .hidden
        precondition(!navigation.displays(.weather))
        store.set(navigation.overrides, forKey: navigation.skin.configurationKey, vehicleID: spring)
        precondition(load(.navigation) == navigation)
        precondition(load(.navigation, vehicle: other)[.right] == .weather, "每辆车的皮肤独立保存")
        precondition(load(.race)[.secondary] == .peakSpeed && load(.race)[.right] == .battery, "不覆盖其他皮肤")
        store.set(nil, forKey: navigation.skin.configurationKey, vehicleID: spring)
        precondition(load(.navigation).displays(.weather), "单独恢复该皮肤默认值")
        var invalid = DashboardSkinConfiguration(skin: .neon, stored: ["secondary": "weather", "left": "bad", "center": "gForce", "garbage": "altitude"])
        precondition(invalid[.secondary] == .hidden && invalid[.left] == .lean && invalid.overrides == ["center": "gForce"])
        invalid[.center] = .lateralG
        precondition(invalid.overrides.isEmpty, "不重复存默认值")

        for size in [CGSize(width: 800, height: 386), CGSize(width: 1024, height: 516), CGSize(width: 480, height: 720)] {
            let frame = CGRect(origin: CGPoint(x: 10, y: 12), size: size)
            let center = DashboardMapLayout.viewport(in: frame)
            let imageWindow = DashboardMapLayout.coreImageViewport(in: frame)
            precondition(frame.contains(center) && frame.contains(imageWindow))
            precondition(abs(center.midX - frame.midX) < 0.001 && abs(center.minY + imageWindow.maxY - frame.minY - frame.maxY) < 0.001)
            let source = CGSize(width: 800, height: 386)
            let fit = DashboardMapLayout.aspectFit(source, in: imageWindow)
            precondition(imageWindow.insetBy(dx: -0.001, dy: -0.001).contains(fit))
            precondition(abs(fit.midY - imageWindow.midY) < 0.001 && abs(fit.width / fit.height - source.width / source.height) < 0.001)
            precondition(DashboardMapLayout.isCompact(size) == (size.width < size.height))
        }
        // Real work only when a frame/viewer asks; no catch-up queue after a stop or stalled UI.
        var gate = DashboardRefreshGate()
        precondition(gate.request(at: 0) == nil)
        gate.reset(active: true)
        let first = gate.request(at: 10)!
        precondition(gate.request(at: 12) == nil, "只允许一个未完成的采样请求")
        precondition(gate.complete(first))
        let next = gate.request(at: 12)!
        precondition(gate.complete(next) && gate.request(at: 12.249) == nil)
        let late = gate.request(at: 12.25)!
        gate.reset(active: false)
        precondition(!gate.complete(late) && gate.request(at: 30) == nil)
        gate.reset(active: true)
        let fresh = gate.request(at: 30)!
        precondition(!gate.complete(late) && gate.complete(fresh), "旧会话的采样不能刷新新会话缓存")
        print("虚拟仪表设置隔离、地图窗口与按需刷新测试通过")
    }
}
