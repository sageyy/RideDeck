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
        precondition(navigation.mapFraming == .standard, "红蓝导航默认收起一个侧栏占位")
        navigation.mapFraming = .full
        navigation[.secondary] = .longitudinalG
        navigation[.right] = .hidden
        precondition(!navigation.displays(.weather))
        store.set(navigation.overrides, forKey: navigation.skin.configurationKey, vehicleID: spring)
        precondition(load(.navigation) == navigation && load(.navigation).mapFraming == .full)
        precondition(load(.navigation, vehicle: other)[.right] == .weather, "每辆车的皮肤独立保存")
        precondition(load(.race)[.secondary] == .peakSpeed && load(.race)[.right] == .battery, "不覆盖其他皮肤")
        store.set(nil, forKey: navigation.skin.configurationKey, vehicleID: spring)
        precondition(load(.navigation).displays(.weather) && load(.navigation).mapFraming == .standard, "单独恢复该皮肤默认值")
        var invalid = DashboardSkinConfiguration(skin: .neon, stored: ["secondary": "weather", "left": "bad", "center": "gForce", "garbage": "altitude"])
        precondition(invalid[.secondary] == .hidden && invalid[.left] == .lean && invalid.overrides == ["center": "gForce"])
        invalid.mapFraming = .hide14
        precondition(invalid.mapFraming == .full, "其他皮肤不启用裁切")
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
        let wideFrame = CGRect(x: 5, y: 8, width: 800, height: 386)
        let left = DashboardMapLayout.sourceWindow(in: wideFrame, framing: .hide10, sidebarOnRight: false)
        let right = DashboardMapLayout.sourceWindow(in: wideFrame, framing: .hide10, sidebarOnRight: true)
        precondition(left == CGRect(x: 85, y: 8, width: 720, height: 386))
        precondition(right == CGRect(x: 5, y: 8, width: 720, height: 386))
        precondition(DashboardMapLayout.sourceWindow(in: wideFrame, framing: .full, sidebarOnRight: false) == wideFrame)
        for size in [CGSize(width: 480, height: 720), CGSize(width: 896, height: 768)] {
            let frame = CGRect(origin: .zero, size: size)
            precondition(DashboardMapLayout.sourceWindow(in: frame, framing: .hide14, sidebarOnRight: false) == frame)
        }
        let mapFit = DashboardMapLayout.aspectFit(left.size, in: DashboardMapLayout.coreImageViewport(in: wideFrame))
        precondition(mapFit.height / wideFrame.height > 0.77 && mapFit.width > 550,
                     "宽屏地图应明显大于原来宽 55% 的缩小窗口")
        // With the overlay off, even a stale/mismatched source canvas fits wholly inside the negotiated screen.
        let negotiated = CGRect(x: 0, y: 0, width: 800, height: 386)
        for size in [CGSize(width: 1024, height: 516), CGSize(width: 1920, height: 540), CGSize(width: 480, height: 720)] {
            let raw = DashboardMapLayout.aspectFit(size, in: negotiated)
            precondition(negotiated.insetBy(dx: -0.001, dy: -0.001).contains(raw))
            precondition(abs(raw.midX - negotiated.midX) < 0.001 && abs(raw.midY - negotiated.midY) < 0.001)
        }
        // A session started with the presentation off must never enqueue telemetry work.
        var gate = DashboardRefreshGate()
        precondition(gate.request(at: 0) == nil)
        precondition(gate.select(.skin(navigation)))
        let first = gate.request(at: 10)!
        precondition(gate.request(at: 12) == nil, "只允许一个未完成的采样请求")
        precondition(gate.complete(first))
        let old = gate.request(at: 12)!
        precondition(gate.select(.panels), "投屏中可切换显示方式")
        let panels = gate.request(at: 12.1)!
        precondition(!gate.complete(old), "切换前的采样不能覆盖新显示方式")
        precondition(!gate.select(.panels), "重复点同一项不重启采样")
        precondition(gate.complete(panels) && gate.request(at: 12.24) == nil)
        let late = gate.request(at: 12.36)!
        precondition(gate.select(.off))
        precondition(!gate.complete(late) && gate.request(at: 30) == nil)
        precondition(gate.select(.skin(navigation)), "从关闭重新开启无需创建新会话")
        let fresh = gate.request(at: 30)!
        precondition(!gate.complete(late) && gate.complete(fresh))
        navigation.mapFraming = .hide14
        precondition(gate.select(.skin(navigation)), "在线修改地图窗口也清除旧采样")
        precondition(gate.request(at: 30) != nil)
        print("虚拟仪表设置隔离、地图窗口、在线切换与按需刷新测试通过")
    }
}
