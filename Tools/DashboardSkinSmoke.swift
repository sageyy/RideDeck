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
        try! verifySportLayout()
        verifySportHUDPixels()
        verifySportSpeedScale()
        var sport = load(.sport)
        precondition(!sport.showsMap && sport.mapFraming == .full && sport.maximumSpeedKPH == 330)
        sport.showsMap = true
        sport.mapFraming = .hide12
        sport[.secondary] = .lean
        sport.maximumSpeedKPH = 180
        sport.maximumSpeedKPH = 999
        precondition(sport.maximumSpeedKPH == 180)
        store.set(sport.overrides, forKey: sport.skin.configurationKey, vehicleID: spring)
        precondition(load(.sport) == sport && !load(.sport, vehicle: other).showsMap)
        precondition(load(.sport, vehicle: other).maximumSpeedKPH == 330)
        precondition(DashboardSkinConfiguration(skin: .sport, stored: ["maximumSpeedKPH": "-9"]).maximumSpeedKPH == 330)
        precondition(DashboardSkinConfiguration(skin: .navigation, stored: ["maximumSpeedKPH": "180"]).overrides.isEmpty)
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
        precondition(load(.sport).overrides.isEmpty && load(.sport).maximumSpeedKPH == 330 && load(.sport).mapFraming == .full)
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
        let previousProfile = gate.request(at: 30)!
        precondition(gate.select(.skin(navigation), refreshSamePresentation: true), "刷新档位变化应立即生效")
        let smoothProfile = gate.request(at: 30, interval: 0.125)!
        precondition(!gate.complete(previousProfile) && gate.complete(smoothProfile))
        precondition(gate.request(at: 30.124, interval: 0.125) == nil)
        precondition(gate.request(at: 30.125, interval: 0.125) != nil)
        print("虚拟仪表设置隔离、时间读数、双翼进度、地图窗口与遮边、在线切换与按需刷新测试通过")
    }

    private static func verifySportLayout() throws {
        let layout = DashboardSportLayout.self
        let artURL = URL(fileURLWithPath: "RideDeck/Resources/SportCockpit.json")
        let art = try JSONDecoder().decode(DashboardSportArtwork.self, from: Data(contentsOf: artURL))
        precondition(art.viewBox.count == 4 && art.wings.count == 2 && art.digitMasks.count == 10)
        precondition(art.facets.count == 7 && art.stripes.count == 2)
        let canvas = art.canvas
        precondition(canvas.minX == 0 && canvas.width == 1152 && canvas.height > 0)
        precondition(art.shell.allSatisfy { canvas.contains(CGPoint(x: $0[0], y: $0[1])) })
        precondition(art.footerShapes.count == DashboardSlot.footer.count && Set(art.footerShapes).count == 3)
        for shape in art.footerShapes {
            precondition(shape.allSatisfy { $0.count == 2 && $0.allSatisfy { (0...1).contains($0) } })
            precondition(shape.filter { $0[1] == 0 }.count >= 2 && shape.filter { $0[1] == 1 }.count >= 2)
        }
        let (left, right) = (art.wings[0], art.wings[1])
        func verifyMirror(_ a: [CGFloat], _ b: [CGFloat]) {
            precondition(a[0] + b[0] == canvas.width && a[1] == b[1], "Corresponding wing points must be level and mirrored")
        }
        for (a, b) in [(left.outer, right.outer), (left.inner, right.inner), (left.spill, right.spill)] {
            precondition(a.count == b.count)
            for (leftPoint, rightPoint) in zip(a, b) { verifyMirror(leftPoint, rightPoint) }
        }
        verifyMirror(left.roof, right.roof)
        verifyMirror(left.floor, right.floor)
        for (a, b) in [(left.readout, right.readout), (left.legend, right.legend)] {
            precondition(a[0] + a[2] + b[0] == canvas.width && a.dropFirst() == b.dropFirst())
        }
        for point in art.shell {
            precondition(art.shell.contains([canvas.width - point[0], point[1]]), "The housing must not introduce perspective tilt")
        }
        for contour in [art.shell, art.facets[3]] + art.stripes + art.wings.map(\.spill) {
            let ys = contour.map { $0[1] }
            let top = ys.min()!, bottom = ys.max()!
            precondition(ys.filter { $0 == top }.count == 2 && ys.filter { $0 == bottom }.count == 2,
                         "Keep the top and bottom edges level, including the glow below the lower rails")
        }
        for (side, wing) in art.wings.enumerated() {
            precondition(wing.outer.count == 3 && wing.inner.count == 3)
            precondition(wing.legend[1] >= canvas.minY + 4, "Trimming the canvas must leave the top legends visible")
            let outer = layout.vertices(wing.outer), inner = layout.vertices(wing.inner)
            precondition(outer[2].y == wing.roof[1] && inner[2].y == wing.roof[1])
            precondition(outer[0].y == wing.floor[1] && inner[0].y == wing.floor[1])
            precondition(wing.spill[0][0] == outer[0].x && wing.spill[3][0] == outer[0].x)
            precondition(wing.spill[1][0] == wing.floor[0] && wing.spill[2][0] == wing.floor[0])
            var y: CGFloat = outer[0].y + 1
            for tick in 0...8 {
                let fraction = CGFloat(tick) / 8
                let a = layout.point(at: fraction, along: outer), b = layout.point(at: fraction, along: inner)
                precondition(abs(a.x - b.x) > 39 && a.y == b.y, "The cursor stays level across the full band, including at zero")
                precondition(side == 0 ? a.x < b.x : a.x > b.x)
                precondition(a.y < y)
                y = a.y
            }
            precondition(layout.edge(to: 0.125, along: outer).count == 2)
            precondition(layout.edge(to: 0.875, along: outer).count == 3)
            precondition(layout.point(at: 0, along: outer) == outer[0])
            precondition(layout.point(at: 1, along: outer) == outer[2])
        }
        for size in [CGSize(width: 480, height: 216), CGSize(width: 800, height: 386), CGSize(width: 1920, height: 540),
                     CGSize(width: 600, height: 480), CGSize(width: 599, height: 480),
                     CGSize(width: 600, height: 600), CGSize(width: 480, height: 720), CGSize(width: 360, height: 780)] {
            let bounds = CGRect(origin: CGPoint(x: 9, y: 11), size: size)
            let center = DashboardMapLayout.viewport(in: bounds, skin: .sport)
            let compact = DashboardMapLayout.isCompact(size)
            precondition(bounds.contains(center) && abs(center.midX - bounds.midX) < 0.001)
            for showsMap in [false, true] {
                let stage = layout.stage(in: bounds, showsMap: showsMap)
                let foot = layout.footer(in: bounds, showsMap: showsMap)
                precondition(bounds.contains(stage) && bounds.contains(foot) && stage.maxY < foot.minY)
                precondition(abs(foot.midX - bounds.midX) < 0.001 && foot.width > bounds.width * 0.55)
                precondition(foot.height > (compact ? min(bounds.width, bounds.height) : bounds.height) * 0.12)
                let roofY = stage.minY + stage.height * (left.roof[1] - canvas.minY) / canvas.height
                precondition(roofY < bounds.minY + bounds.height * (compact ? 0.19 : 0.09), "Use the upper part of the display")
                let tiles = DashboardSlot.footer.indices.map { layout.footerTile(at: $0, in: foot) }
                for tile in tiles {
                    precondition(foot.insetBy(dx: -0.001, dy: -0.001).contains(tile))
                    precondition(tile.minY == foot.minY && tile.maxY == foot.maxY)
                }
                for (a, b) in zip(tiles, tiles.dropFirst()) {
                    precondition(b.minX - a.maxX > foot.width * 0.03, "The three cards must be visually separated")
                }
                if showsMap {
                    precondition(foot.minY > center.maxY)
                    if compact {
                        precondition(stage.maxY < center.minY)
                    } else {
                        precondition(stage.contains(center))
                        let leftReadoutMaxX = (left.readout[0] + left.readout[2]) / canvas.width
                        let rightReadoutMinX = right.readout[0] / canvas.width
                        precondition(center.minX > stage.minX + stage.width * leftReadoutMaxX)
                        precondition(center.maxX < stage.minX + stage.width * rightReadoutMinX)
                    }
                }
            }
            let video = DashboardMapLayout.coreImageViewport(in: bounds, skin: .sport)
            precondition(abs(center.minY + video.maxY - bounds.minY - bounds.maxY) < 0.001)
            if !compact {
                precondition((0.34...0.40).contains((center.midY - bounds.minY) / bounds.height), "The wide HUD sits slightly high")
            }
            let stage = layout.stage(in: bounds, showsMap: true)
            let footer = layout.footer(in: bounds, showsMap: true)
            let leftEdge = stage.minX + stage.width * (left.readout[0] + left.readout[2] - canvas.minX) / canvas.width
            let rightEdge = stage.minX + stage.width * (right.readout[0] - canvas.minX) / canvas.width
            for sourceSize in [CGSize(width: 800, height: 386), CGSize(width: 1920, height: 540),
                               CGSize(width: 600, height: 600), CGSize(width: 480, height: 720)] {
                let source = CGRect(x: 9, y: 11, width: sourceSize.width, height: sourceSize.height)
                for framing in [DashboardMapFraming.full, .hide12] {
                    let placement = DashboardMapLayout.place(source: source, in: video, framing: framing, sidebarOnRight: false)!
                    let crop = placement.source, picture = placement.picture
                    precondition(crop.minY == source.minY && crop.height == source.height)
                    if framing == .full { precondition(crop == source) }
                    precondition(video.insetBy(dx: -0.001, dy: -0.001).contains(picture))
                    precondition(abs(picture.width / picture.height - crop.width / crop.height) < 0.001)
                    // Core Image puts its origin at the bottom. The HUD uses top-down picture coordinates.
                    let displayed = CGRect(x: picture.minX, y: bounds.minY + bounds.maxY - picture.maxY,
                                           width: picture.width, height: picture.height)
                    let hud = DashboardSportMapHUD(picture: displayed)
                    let outer = hud.paintBounds
                    precondition(bounds.contains(outer) && outer.maxY < footer.minY)
                    if compact {
                        precondition(outer.minY > stage.maxY, "Even the glow stays below the compact wings")
                    } else {
                        precondition(stage.contains(outer) && outer.minX > leftEdge && outer.maxX < rightEdge)
                    }
                    let o = hud.outline
                    precondition(o.count == 8 && o[0].y == o[1].y && o[4].y == o[5].y, "Keep the upper and lower bezel level")
                    precondition(abs(o[0].x + o[1].x - 2 * displayed.midX) < 0.001)
                    precondition(o[0].x < displayed.minX + displayed.minY - hud.frame.minY, "The bevel must never cut video corners")
                }
            }
        }
    }

    private static func verifySportHUDPixels() {
        let width = 640, height = 320
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        let picture = CGRect(x: 180, y: 84, width: 280, height: 152)
        let hud = DashboardSportMapHUD(picture: picture)
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        func bitmap() -> CGContext {
            CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)!
        }
        func pixel(_ context: CGContext, x: Int, y: Int) -> [UInt8] {
            let data = context.data!.assumingMemoryBound(to: UInt8.self)
            return (0..<4).map { data[y * context.bytesPerRow + 4 * x + $0] }
        }
        func paintMap(_ context: CGContext) {
            context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
            context.fill(picture)
        }
        for preview in [false, true] {
            let plate = bitmap()
            plate.setFillColor(DashboardMapMatte.background)
            plate.fill(bounds)
            let output: CGContext
            if preview {
                hud.draw(in: plate) { fitted in
                    precondition(fitted == picture, "Preview must use the untrimmed fitted rectangle")
                    paintMap(plate)
                }
                output = plate
            } else {
                hud.draw(in: plate)
                let alpha = pixel(plate, x: width / 2, y: height / 2)[3]
                precondition((20...28).contains(alpha), "The live HUD only lightly tints the center, keeping the video visible: alpha \(alpha)")
                output = bitmap()
                paintMap(output)
                output.draw(plate.makeImage()!, in: bounds)
            }
            let row = height / 2
            let base = pixel(output, x: 2, y: row)
            let rim = pixel(output, x: Int(picture.minX) - 3, y: row)
            let stroke = pixel(output, x: Int(hud.frame.minX), y: row)
            let edge = pixel(output, x: Int(picture.minX) + 1, y: row)[0]
            let feather = pixel(output, x: Int(picture.minX) + 4, y: row)[0]
            let center = pixel(output, x: width / 2, y: row)[0]
            precondition(base == [6, 10, 17, 255] && base[2] < rim[2] && rim[2] < stroke[2], "Only the HUD changes the face, with a blue rim")
            precondition(base[0] < edge && edge < feather && feather < center && center > 225,
                         "A short feather softens only the perimeter and keeps a bright map readable")
        }
    }

    private static func verifySportSpeedScale() {
        let scale = DashboardSportSpeedScale.self
        precondition(scale.ticks(maximumKPH: 330) == [0, 30, 60, 90, 120, 150, 210, 270, 330])
        precondition(scale.ticks(maximumKPH: 165) == [0, 15, 30, 45, 60, 75, 105, 135, 165])
        for maximum in [30, 165, 180, 330, 450] {
            for (index, speed) in scale.ticks(maximumKPH: maximum).enumerated() {
                precondition(scale.fraction(speedKPH: speed, maximumKPH: maximum) == Double(index) / 8)
            }
            precondition(scale.fraction(speedKPH: -8, maximumKPH: maximum) == 0)
            precondition(scale.fraction(speedKPH: .nan, maximumKPH: maximum) == 0)
            precondition(scale.fraction(speedKPH: Double(maximum) + 10, maximumKPH: maximum) == 1)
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
