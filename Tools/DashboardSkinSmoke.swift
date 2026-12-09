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
        verifyClock()
        precondition(DashboardField.allCases.contains(.time))
        for skin in DashboardSkin.allCases {
            let configuration = load(skin)
            precondition(configuration.overrides.isEmpty)
            precondition(skin.slots.suffix(3).elementsEqual(DashboardSlot.footer))
            precondition(configuration[.right] == (skin == .navigation ? .weather : .time))
            if skin == .sport {
                precondition(configuration[.secondary] == .gForce && configuration[.left] == .lean && configuration[.center] == .peakSpeed)
            } else if skin != .navigation {
                precondition(configuration[.left] == .lean && configuration[.center] == .lateralG)
            }
            for slot in skin.slots {
                var edited = configuration
                edited[slot] = .time
                let restored = DashboardSkinConfiguration(skin: skin, stored: edited.overrides)
                precondition(restored[slot] == .time && restored.displays(.time), "所有皮肤的读数位都支持时间")
            }
            let savedBattery = DashboardSkinConfiguration(skin: skin, stored: ["right": "battery"])
            precondition(savedBattery[.right] == .battery && savedBattery.overrides == ["right": "battery"], "保留已保存的电量选项")
        }
        verifySportLayout()
        var sport = load(.sport)
        precondition(!sport.showsMap && sport.mapFraming == .full)
        sport.showsMap = true
        sport.mapFraming = .hide12
        sport[.secondary] = .lean
        store.set(sport.overrides, forKey: sport.skin.configurationKey, vehicleID: spring)
        precondition(load(.sport) == sport && !load(.sport, vehicle: other).showsMap)
        var mapGate = DashboardRefreshGate()
        precondition(mapGate.select(.skin(sport)))
        let beforeToggle = mapGate.request(at: 1)!
        sport.showsMap = false
        store.set(sport.overrides, forKey: sport.skin.configurationKey, vehicleID: spring)
        precondition(load(.sport) == sport && sport.mapFraming == .hide12 && sport[.secondary] == .lean)
        precondition(mapGate.select(.skin(sport)) && !mapGate.complete(beforeToggle), "关地图丢弃旧的合成请求")
        let afterToggle = mapGate.request(at: 1)!
        precondition(mapGate.complete(afterToggle))
        store.set(nil, forKey: sport.skin.configurationKey, vehicleID: spring)
        precondition(load(.sport).overrides.isEmpty && load(.sport).mapFraming == .full)
        var navigation = load(.navigation)
        navigation.showsMap = false
        precondition(navigation.showsMap && navigation.overrides.isEmpty, "原红蓝导航仍默认显示地图")
        precondition(navigation[.secondary] == .lean && navigation[.left] == .altitude && navigation[.right] == .weather)
        precondition(navigation.mapFraming == .standard, "红蓝导航默认收起一个侧栏占位")
        navigation.mapFraming = .full
        navigation[.secondary] = .longitudinalG
        navigation[.right] = .hidden
        precondition(!navigation.displays(.weather))
        store.set(navigation.overrides, forKey: navigation.skin.configurationKey, vehicleID: spring)
        precondition(load(.navigation) == navigation && load(.navigation).mapFraming == .full)
        precondition(load(.navigation, vehicle: other)[.right] == .weather, "每辆车的皮肤独立保存")
        precondition(load(.race)[.secondary] == .peakSpeed && load(.race)[.right] == .time, "不覆盖其他皮肤")
        store.set(nil, forKey: navigation.skin.configurationKey, vehicleID: spring)
        precondition(load(.navigation).displays(.weather) && load(.navigation).mapFraming == .standard, "单独恢复该皮肤默认值")
        var invalid = DashboardSkinConfiguration(skin: .neon, stored: ["secondary": "weather", "left": "bad", "center": "gForce", "garbage": "altitude"])
        precondition(invalid[.secondary] == .hidden && invalid[.left] == .lean && invalid.overrides == ["center": "gForce"])
        invalid.mapFraming = .hide14
        invalid.showsMap = true
        precondition(!invalid.showsMap)
        precondition(invalid.mapFraming == .full, "其他皮肤不启用裁切")
        invalid[.center] = .lateralG
        precondition(invalid.overrides.isEmpty, "不重复存默认值")

        for size in [CGSize(width: 800, height: 386), CGSize(width: 1024, height: 516),
                     CGSize(width: 600, height: 1024), CGSize(width: 480, height: 720)] {
            let frame = CGRect(origin: CGPoint(x: 10, y: 12), size: size)
            let center = DashboardMapLayout.viewport(in: frame)
            let imageWindow = DashboardMapLayout.coreImageViewport(in: frame)
            precondition(frame.contains(center) && frame.contains(imageWindow))
            precondition(abs(center.midX - frame.midX) < 0.001 && abs(center.minY + imageWindow.maxY - frame.minY - frame.maxY) < 0.001)
            let compact = DashboardMapLayout.isCompact(size)
            let wing = compact ? DashboardMapLayout.compactWing : DashboardMapLayout.wideWing
            let topRail = frame.minY + frame.height * wing.minY
            precondition(topRail > frame.minY && topRail < frame.minY + frame.height * 0.06)
            precondition(topRail < center.minY, "上沿必须贴近投屏区顶部，同时高于地图")
            if compact { precondition(frame.minY + frame.height * wing.maxY < center.minY) }
            // Simulate device video padding in both coordinate systems and a mismatched source aspect.
            let topPad: CGFloat = compact ? 110 : 0
            let safePreview = CGRect(x: frame.minX, y: frame.minY + topPad, width: frame.width, height: frame.height - topPad)
            let safeOutput = CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: frame.height - topPad)
            for sourceSize in [size, CGSize(width: 800, height: 386), CGSize(width: 480, height: 720)] {
                let source = CGRect(origin: .zero, size: sourceSize)
                for rightHandDrive in [false, true] {
                    let preview = DashboardMapLayout.place(source: source, in: center.intersection(safePreview),
                                                           framing: .hide10, sidebarOnRight: rightHandDrive)!
                    let output = DashboardMapLayout.place(source: source, in: imageWindow.intersection(safeOutput),
                                                          framing: .hide10, sidebarOnRight: rightHandDrive)!
                    precondition(preview.source == output.source)
                    precondition(preview.source.height == source.height && preview.source.minY == source.minY,
                                 "浏览和导航都不截掉顶部转向提示或底部到达卡片")
                    precondition(preview.picture.minY >= topRail && center.insetBy(dx: -0.001, dy: -0.001).contains(preview.picture))
                    precondition(abs(preview.picture.minX - output.picture.minX) < 0.001 &&
                                 abs(preview.picture.minY + output.picture.maxY - frame.minY - frame.maxY) < 0.001)
                    precondition(abs(preview.picture.width / preview.picture.height - preview.source.width / preview.source.height) < 0.001)
                }
            }
        }
        precondition(DashboardMapLayout.wideWing.maxX + DashboardMapLayout.railReach < 0.5, "两侧渐隐线中央留空")
        precondition(DashboardMapLayout.edgeOpacity.first == 1 && DashboardMapLayout.edgeOpacity.last == 0)
        func ramp(_ t: CGFloat, _ stops: [CGFloat], _ values: [CGFloat]) -> CGFloat {
            for i in 1..<stops.count where t <= stops[i] {
                let u = max(0, (t - stops[i - 1]) / (stops[i] - stops[i - 1]))
                return values[i - 1] + (values[i] - values[i - 1]) * u
            }
            return values.last!
        }
        func transmission(_ x: CGFloat, _ y: CGFloat) -> CGFloat {
            let radial = hypot((x - 0.5) / DashboardMapLayout.vignetteRadii.width,
                               (y - 0.5) / DashboardMapLayout.vignetteRadii.height)
            let centre = 1 - ramp(radial, DashboardMapLayout.vignetteStops, DashboardMapLayout.vignetteOpacity)
            let rim = DashboardMapLayout.sideCover
            let distance = min(x, 1 - x)
            let side = 1 - ramp((distance - rim) / (DashboardMapLayout.sideFeather - rim),
                                DashboardMapLayout.sideStops, DashboardMapLayout.sideOpacity)
            let vertical = 1 - ramp(min(y, 1 - y) / DashboardMapLayout.verticalFeather, DashboardMapLayout.edgeStops, DashboardMapLayout.edgeOpacity)
            return centre * side * vertical
        }
        precondition(transmission(0.5, 0.5) > 0.8 && transmission(0.17, 0.14) > 0.7 && transmission(0.17, 0.88) > 0.7,
                     "地图中心和常见转向/到达卡片区域不应被遮黑")
        precondition(transmission(0.07, 0.04) < transmission(0.07, 0.50), "保留四角渐隐")
        for x in [0.0, 0.03, 0.97, 1.0] as [CGFloat] {
            precondition(transmission(x, 0.5) == 0, "两侧遮边完全不透出地图")
        }
        verifyMapMatte()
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
        print("虚拟仪表设置隔离、时间读数、双翼进度、地图窗口与遮边、在线切换与按需刷新测试通过")
    }

    private static func verifySportLayout() {
        let layout = DashboardSportLayout.self
        for size in [CGSize(width: 800, height: 386), CGSize(width: 1920, height: 540),
                     CGSize(width: 600, height: 600), CGSize(width: 480, height: 720)] {
            let bounds = CGRect(origin: CGPoint(x: 9, y: 11), size: size)
            let left = layout.wing(in: bounds, mirrored: false)
            let right = layout.wing(in: bounds, mirrored: true)
            let center = DashboardMapLayout.viewport(in: bounds, skin: .sport)
            let footer = layout.resolve(layout.footer, in: bounds)
            precondition([left, right, center, footer].allSatisfy { bounds.contains($0) })
            precondition(!left.intersects(right) && !center.intersects(left) && !center.intersects(right))
            precondition(footer.minY > max(left.maxY, center.maxY))
            let width = layout.trackWidth(in: left)
            precondition(width > min(left.width, left.height) * 0.10 && width <= left.width * 0.14)
            let base = layout.point(at: 0, in: left, mirrored: false)
            let full = layout.point(at: 1, in: left, mirrored: false)
            precondition(abs(base.y - (left.minY + left.height * layout.bottom.y)) < 0.001)
            precondition(abs(full.y - (left.minY + left.height * layout.top.y)) < 0.001)
            precondition(layout.point(at: -1, in: left, mirrored: false) == base)
            precondition(layout.point(at: .nan, in: left, mirrored: false) == base)
            precondition(layout.point(at: 2, in: left, mirrored: false) == full)
            var previousY = base.y + 1
            for i in 0...12 {
                let a = layout.point(at: Double(i) / 12, in: left, mirrored: false)
                let b = layout.point(at: Double(i) / 12, in: right, mirrored: true)
                precondition(left.contains(a) && right.contains(b) && a.y < previousY)
                precondition(abs(a.y - b.y) < 0.001 && abs(a.x + b.x - 2 * bounds.midX) < 0.001)
                previousY = a.y
            }
            let video = DashboardMapLayout.coreImageViewport(in: bounds, skin: .sport)
            precondition(abs(center.minY + video.maxY - bounds.minY - bounds.maxY) < 0.001)
            let source = CGRect(x: 0, y: 0, width: 800, height: 386)
            let placement = DashboardMapLayout.place(source: source, in: video, framing: .full, sidebarOnRight: false)!
            precondition(video.insetBy(dx: -0.001, dy: -0.001).contains(placement.picture))
            precondition(placement.source == source && abs(placement.picture.width / placement.picture.height - 800.0 / 386) < 0.001)
        }
    }

    private static func verifyClock() {
        let utc = TimeZone(secondsFromGMT: 0)!
        let china = TimeZone(secondsFromGMT: 8 * 3600)!
        let midnight = Date(timeIntervalSince1970: 16 * 3600)
        var clock = DashboardClock()
        precondition(clock.text(at: midnight.addingTimeInterval(-1), timeZone: china) == "23:59")
        precondition(clock.text(at: midnight, timeZone: china) == "00:00")
        precondition(clock.text(at: midnight.addingTimeInterval(59), timeZone: china) == "00:00")
        let nextMinute = midnight.addingTimeInterval(60)
        precondition(clock.text(at: nextMinute, timeZone: china) == "00:01")
        precondition(clock.text(at: nextMinute, timeZone: utc) == "16:01", "时区切换不复用旧读数")
    }

    /// A fractional fitted window over a very bright source must not leak light at either side.
    private static func verifyMapMatte() {
        let width = 200, height = 80
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        let map = CGRect(x: 25.375, y: 9.25, width: 149.25, height: 61.5)
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let rgba = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        func makeBitmap() -> CGContext {
            CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                      bytesPerRow: width * 4, space: space, bitmapInfo: rgba)!
        }
        func paintBrightSource(in context: CGContext) {
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.fill(map)
        }
        var problems: [String] = []
        for preview in [false, true] {
            let label = preview ? "预览" : "输出"
            let hud = makeBitmap()
            hud.setFillColor(DashboardMapMatte.background)
            hud.fill(bounds)
            let output: CGContext
            if preview {
                DashboardMapMatte.draw(in: map, context: hud) { _ in paintBrightSource(in: hud) }
                output = hud
            } else {
                DashboardMapMatte.draw(in: map, context: hud)
                output = makeBitmap()
                paintBrightSource(in: output)
                output.draw(hud.makeImage()!, in: bounds)
            }
            let pixels = output.data!.assumingMemoryBound(to: UInt8.self)
            func pixel(at column: Int) -> [UInt8] {
                let offset = height / 2 * output.bytesPerRow + column * 4
                return Array(UnsafeBufferPointer(start: pixels + offset, count: 4))
            }
            func red(at fraction: CGFloat) -> UInt8 {
                pixel(at: Int(map.minX + map.width * fraction))[0]
            }
            let outside = pixel(at: Int(map.minX) - 2)
            if outside[3] != 255 {
                problems.append("\(label) 基准列 \(Int(map.minX) - 2) 不透明：\(outside)")
            }
            for fraction in [0, 0.025, 0.975, 1] as [CGFloat] {
                let x = Int(map.minX + map.width * fraction)
                let value = pixel(at: x)
                // The matte paints the same background color twice through 8-bit premultiplied
                // buffers, so one channel may round by a single unit. Alpha must stay fully
                // opaque and nothing may drift towards the bright source behind it.
                let drift = zip(value, outside).map { abs(Int($0) - Int($1)) }.max() ?? 255
                if drift > 1 || value[3] != 255 {
                    problems.append("\(label) 边缘 f=\(fraction) 第 \(x) 列 \(value) 与基准 \(outside) 相差 \(drift)")
                }
            }
            let center = red(at: 0.5)
            if center <= 210 {
                problems.append("\(label) 中心画面偏暗：\(center)")
            }
            for (near, far) in [(0.07, 0.115), (0.93, 0.885)] as [(CGFloat, CGFloat)] {
                let dim = red(at: near), bright = red(at: far)
                if !(dim > outside[0] && dim < bright && bright < center) {
                    problems.append("\(label) 遮边淡出异常：near \(near)=\(dim)，far \(far)=\(bright)，基准 \(outside[0])，中心 \(center)")
                }
            }
        }
        precondition(problems.isEmpty, problems.joined(separator: "｜"))
    }
}
