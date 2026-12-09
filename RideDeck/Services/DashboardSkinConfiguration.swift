import CoreGraphics
import Foundation

/// 虚拟仪表皮肤；具体配色与绘制在 DashboardSkinRenderer 中集中处理。
enum DashboardSkin: String, CaseIterable {
    case neon
    case race
    case minimal
    case track
    case navigation
    case sport

    var title: String {
        switch self {
        case .neon: return CWL("霓虹 HUD")
        case .race: return CWL("赛车圆盘")
        case .minimal: return CWL("极简方块")
        case .track: return CWL("暗黑赛道")
        case .navigation: return CWL("红蓝导航")
        case .sport: return CWL("竞速双翼")
        }
    }

    var subtitle: String {
        switch self {
        case .neon: return CWL("科技感发光，深色夜间")
        case .race: return CWL("红黑赛道，指针圆盘")
        case .minimal: return CWL("浅色白天，清晰易读")
        case .track: return CWL("橙红暖色，氛围感强")
        case .navigation: return CWL("红蓝双翼仪表，中间显示 CarPlay 地图")
        case .sport: return CWL("宽幅红蓝进度条与三块读数卡，可开启中央地图")
        }
    }

    var badge: String {
        switch self {
        case .neon: return CWL("青色发光")
        case .race: return CWL("红色运动")
        case .minimal: return CWL("高对比")
        case .track: return CWL("橙红暖色")
        case .navigation: return CWL("实时地图")
        case .sport: return CWL("双侧联动")
        }
    }
}

enum DashboardField: String, CaseIterable {
    case lean, altitude, gForce, lateralG, longitudinalG, weather, battery, peakSpeed, time, hidden

    var title: String {
        switch self {
        case .lean: return CWL("倾角")
        case .altitude: return CWL("海拔")
        case .gForce: return CWL("G 值")
        case .lateralG: return CWL("横向 G")
        case .longitudinalG: return CWL("纵向 G")
        case .weather: return CWL("天气")
        case .battery: return CWL("BMS 电量")
        case .peakSpeed: return CWL("最高车速")
        case .time: return CWL("时间")
        case .hidden: return CWL("隐藏")
        }
    }
}

enum DashboardSlot: String, CaseIterable {
    case secondary, left, center, right

    var title: String {
        switch self {
        case .secondary: return CWL("右侧主读数")
        case .left: return CWL("底栏左侧")
        case .center: return CWL("底栏中间")
        case .right: return CWL("底栏右侧")
        }
    }

    static let footer: [Self] = [.left, .center, .right]
}

extension DashboardSkin {
    var configurationKey: String { "ridedeck.dashboardFields.v1.\(rawValue)" }
    var supportsMapWindow: Bool { self == .navigation || self == .sport }
    var defaultMapFraming: DashboardMapFraming { self == .navigation ? .standard : .full }

    var slots: [DashboardSlot] {
        (supportsMapWindow || self == .race) ? [.secondary] + DashboardSlot.footer : DashboardSlot.footer
    }

    func slotTitle(_ slot: DashboardSlot) -> String {
        self == .race && slot == .secondary ? CWL("顶部读数") : slot.title
    }

    func defaultField(for slot: DashboardSlot) -> DashboardField {
        switch (self, slot) {
        case (.navigation, .secondary): return .lean
        case (.navigation, .left): return .altitude
        case (.navigation, .center): return .gForce
        case (.navigation, .right): return .weather
        case (.sport, .secondary): return .gForce
        case (.sport, .center): return .peakSpeed
        case (.race, .secondary): return .peakSpeed
        case (_, .secondary): return .hidden
        case (_, .left): return .lean
        case (_, .center): return .lateralG
        case (_, .right): return .time
        }
    }
}

/// Presentation-only trim for a known CarPlay side rail. Keep a full-frame option for
/// app switching or a layout whose dock is wider/narrower than the default.
enum DashboardMapFraming: String, CaseIterable {
    case hide8, hide10, hide12, hide14, full

    static let standard: Self = .hide10

    var sidebarPercent: Int {
        switch self {
        case .hide8: return 8
        case .hide10: return 10
        case .hide12: return 12
        case .hide14: return 14
        case .full: return 0
        }
    }

    var title: String {
        self == .full ? CWL("完整画面") : CWL("隐藏侧栏 · {1}%", [String(sidebarPercent)])
    }
}

/// Only known slots and values are retained. Saved overrides take precedence over new defaults.
struct DashboardSkinConfiguration: Equatable {
    private static let mapKey = "mapFraming"
    private static let mapVisibilityKey = "showsMap"
    private static let speedMaximumKey = "maximumSpeedKPH"
    let skin: DashboardSkin
    private(set) var overrides: [String: String] = [:]

    init(skin: DashboardSkin, stored: [String: String]? = nil) {
        self.skin = skin
        if let raw = stored?[Self.speedMaximumKey], let value = Int(raw) { maximumSpeedKPH = value }
        if stored?[Self.mapVisibilityKey] == "on" { showsMap = true }
        if let raw = stored?[Self.mapKey], let framing = DashboardMapFraming(rawValue: raw) { mapFraming = framing }
        for slot in skin.slots {
            if let raw = stored?[slot.rawValue], let field = DashboardField(rawValue: raw) { self[slot] = field }
        }
    }

    subscript(slot: DashboardSlot) -> DashboardField {
        get { overrides[slot.rawValue].flatMap(DashboardField.init(rawValue:)) ?? skin.defaultField(for: slot) }
        set {
            guard skin.slots.contains(slot) else { return }
            overrides[slot.rawValue] = newValue == skin.defaultField(for: slot) ? nil : newValue.rawValue
        }
    }

    var maximumSpeedKPH: Int {
        get { overrides[Self.speedMaximumKey].flatMap(Int.init) ?? DashboardSportSpeedScale.standard }
        set {
            guard skin == .sport, DashboardSportSpeedScale.allowed.contains(newValue) else { return }
            overrides[Self.speedMaximumKey] = newValue == DashboardSportSpeedScale.standard ? nil : String(newValue)
        }
    }

    var showsMap: Bool {
        get { skin == .navigation || (skin == .sport && overrides[Self.mapVisibilityKey] == "on") }
        set {
            guard skin == .sport else { return }
            overrides[Self.mapVisibilityKey] = newValue ? "on" : nil
        }
    }

    var mapFraming: DashboardMapFraming {
        get { overrides[Self.mapKey].flatMap(DashboardMapFraming.init(rawValue:)) ?? skin.defaultMapFraming }
        set {
            guard skin.supportsMapWindow else { return }
            overrides[Self.mapKey] = newValue == skin.defaultMapFraming ? nil : newValue.rawValue
        }
    }

    func displays(_ field: DashboardField) -> Bool { skin.slots.contains { self[$0] == field } }
}

/// Pulled by the output snapshot, with only the latest local minute cached.
struct DashboardClock {
    private var cached: (minute: Int, text: String)?

    mutating func text(at now: Date, timeZone: TimeZone = .autoupdatingCurrent) -> String {
        // Apply the offset before rounding so timezone and DST changes take effect on the next snapshot.
        let localSeconds = now.timeIntervalSince1970 + Double(timeZone.secondsFromGMT(for: now))
        let minute = Int(floor(localSeconds / 60))
        if let cached, cached.minute == minute { return cached.text }
        let minutesPerDay = 24 * 60
        let minuteOfDay = (minute % minutesPerDay + minutesPerDay) % minutesPerDay
        let text = String(format: "%02d:%02d", minuteOfDay / 60, minuteOfDay % 60)
        cached = (minute, text)
        return text
    }
}

/// Shared viewport and feather geometry for the renderer, Core Image and browser. Trim only
/// the selected horizontal dock strip; aspect-fit everything else without a vertical crop.
enum DashboardMapLayout {
    struct Placement: Equatable {
        let source: CGRect  // Original video pixels after optional dock trim.
        let picture: CGRect // Fitted projection pixels, never stretched.
    }

    static let minimumWideAspect = 1.25
    static let wideWing = CGRect(x: 0.051, y: 0.046, width: 0.174, height: 0.784)
    static let compactWing = CGRect(x: 0.045, y: 0.046, width: 0.43, height: 0.254)
    static let railReach: CGFloat = 0.215
    // These coordinates start inside the projected canvas, below any instrument firmware
    // header. The map stays below the upper HUD rail even when its source fills the aperture.
    static let wide = CGRect(x: 0.09, y: 0.062, width: 0.82, height: 0.778)
    static let compact = CGRect(x: 0.045, y: 0.32, width: 0.91, height: 0.52)
    static let sideCover: CGFloat = 0.036 // opaque rim measured from the actual fitted video, not the nominal viewport
    static let sideFeather: CGFloat = 0.145
    static let sideStops: [CGFloat] = [0, 0.09, 0.26, 0.55, 0.84, 1]
    static let sideOpacity: [CGFloat] = [1, 0.96, 0.68, 0.28, 0.065, 0]
    static let verticalFeather: CGFloat = 0.09
    static let edgeStops: [CGFloat] = [0, 0.15, 0.45, 0.75, 1]
    static let edgeOpacity: [CGFloat] = [1, 0.8, 0.35, 0.075, 0]
    static let vignetteRadii = CGSize(width: 0.66, height: 0.80) // relative to the fitted map
    static let vignetteStops: [CGFloat] = [0, 0.64, 0.87, 1]
    static let vignetteOpacity: [CGFloat] = [0.14, 0.14, 0.35, 0.58]

    static func isCompact(_ size: CGSize) -> Bool {
        size.width < size.height * CGFloat(minimumWideAspect)
    }

    static func viewport(in bounds: CGRect, skin: DashboardSkin = .navigation) -> CGRect {
        let compactLayout = isCompact(bounds.size)
        let rect: CGRect
        if skin == .sport { rect = compactLayout ? DashboardSportLayout.compactCenter : DashboardSportLayout.wideCenter }
        else { rect = compactLayout ? compact : wide }
        return CGRect(x: bounds.minX + rect.minX * bounds.width, y: bounds.minY + rect.minY * bounds.height,
                      width: rect.width * bounds.width, height: rect.height * bounds.height)
    }

    static func coreImageViewport(in bounds: CGRect, skin: DashboardSkin = .navigation) -> CGRect {
        let rect = viewport(in: bounds, skin: skin)
        return CGRect(x: rect.minX, y: bounds.maxY - (rect.maxY - bounds.minY), width: rect.width, height: rect.height)
    }

    static func sourceWindow(in frame: CGRect, framing: DashboardMapFraming, sidebarOnRight: Bool) -> CGRect {
        // Portrait and near-square CarPlay may put the dock below the map, not on the side.
        guard !frame.isEmpty, !isCompact(frame.size), framing != .full else { return frame }
        let trim = (frame.width * CGFloat(framing.sidebarPercent) / 100).rounded()
        return CGRect(x: frame.minX + (sidebarOnRight ? 0 : trim), y: frame.minY,
                      width: frame.width - trim, height: frame.height)
    }

    /// Both preview and instrument use this fit. No vertical crop or extra zoom, so the
    /// navigation instructions and arrival card retain their original coordinates.
    static func place(source frame: CGRect, in aperture: CGRect, framing: DashboardMapFraming,
                      sidebarOnRight: Bool) -> Placement? {
        let source = sourceWindow(in: frame, framing: framing, sidebarOnRight: sidebarOnRight)
        let picture = aspectFit(source.size, in: aperture)
        return picture.isEmpty ? nil : Placement(source: source, picture: picture)
    }

    static func aspectFit(_ size: CGSize, in bounds: CGRect) -> CGRect {
        guard size.width > 0, size.height > 0, !bounds.isEmpty else { return .zero }
        let scale = min(bounds.width / size.width, bounds.height / size.height)
        let width = size.width * scale, height = size.height * scale
        return CGRect(x: bounds.midX - width / 2, y: bounds.midY - height / 2, width: width, height: height)
    }
}

/// Part of the cached HUD bitmap, not a filter or a second pass on every decoded frame.
/// Called after filling the HUD background, with the exact fitted video rectangle.
enum DashboardMapMatte {
    private typealias Layout = DashboardMapLayout
    private static let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    static let background = color(alpha: 1)
    private static let side = gradient(stops: Layout.sideStops, opacity: Layout.sideOpacity)
    private static let vertical = gradient(stops: Layout.edgeStops, opacity: Layout.edgeOpacity)
    private static let vignette = gradient(stops: Layout.vignetteStops, opacity: Layout.vignetteOpacity)

    private static func color(alpha: CGFloat) -> CGColor {
        CGColor(colorSpace: space, components: [6.0 / 255, 10.0 / 255, 17.0 / 255, alpha])!
    }

    private static func gradient(stops: [CGFloat], opacity: [CGFloat]) -> CGGradient? {
        CGGradient(colorsSpace: space, colors: opacity.map { color(alpha: $0) } as CFArray, locations: stops)
    }

    static func draw(in map: CGRect, context: CGContext, sample: ((CGRect) -> Void)? = nil) {
        guard !map.isEmpty else { return }
        let opening = map.insetBy(dx: map.width * Layout.sideCover, dy: 0)
        // Never clear the side strips. Even a very bright source or fractional-pixel scaling
        // cannot show the raster's actual two vertical edges through this opaque rim.
        if let sample {
            context.saveGState(); context.clip(to: opening)
            sample(opening)
            context.restoreGState()
        } else {
            context.clear(opening)
        }
        context.saveGState()
        defer { context.restoreGState() }
        context.clip(to: map)
        if let vignette {
            context.saveGState()
            context.translateBy(x: map.midX, y: map.midY)
            context.scaleBy(x: map.width * Layout.vignetteRadii.width, y: map.height * Layout.vignetteRadii.height)
            context.drawRadialGradient(vignette, startCenter: .zero, startRadius: 0,
                                       endCenter: .zero, endRadius: 1, options: [.drawsAfterEndLocation])
            context.restoreGState()
        }
        if let side {
            let dx = map.width * Layout.sideFeather
            // Extend solid color across the rim so interpolation at the clear boundary cannot leave a seam.
            context.drawLinearGradient(side, start: CGPoint(x: opening.minX, y: map.midY),
                                       end: CGPoint(x: map.minX + dx, y: map.midY), options: [.drawsBeforeStartLocation])
            context.drawLinearGradient(side, start: CGPoint(x: opening.maxX, y: map.midY),
                                       end: CGPoint(x: map.maxX - dx, y: map.midY), options: [.drawsBeforeStartLocation])
        }
        if let vertical {
            let dy = map.height * Layout.verticalFeather
            context.drawLinearGradient(vertical, start: CGPoint(x: map.midX, y: map.minY),
                                       end: CGPoint(x: map.midX, y: map.minY + dy), options: [])
            context.drawLinearGradient(vertical, start: CGPoint(x: map.midX, y: map.maxY),
                                       end: CGPoint(x: map.midX, y: map.maxY - dy), options: [])
        }
    }
}

/// Display-only settings that may change without renegotiating CarPlay.
enum DashboardPresentation: Equatable {
    case off, panels, skin(DashboardSkinConfiguration)

    var isEnabled: Bool { self != .off }

    var logTitle: String {
        switch self {
        case .off: return "原始 CarPlay"
        case .panels: return "遥测面板"
        case .skin(let configuration):
            let title = configuration.skin.title
            return configuration.showsMap ? "\(title) · \(configuration.mapFraming.title)" : title
        }
    }
}

/// Guarded by the overlay's lock. Work is pulled by a consumer, not by a background timer,
/// and a pending snapshot from a previous presentation cannot repopulate the cache.
struct DashboardRefreshGate {
    private(set) var presentation: DashboardPresentation = .off
    var active: Bool { presentation.isEnabled }
    private(set) var epoch: UInt64 = 0
    private var pending = false
    private var next = 0.0

    @discardableResult
    mutating func select(_ presentation: DashboardPresentation, refreshSamePresentation: Bool = false) -> Bool {
        guard presentation != self.presentation || refreshSamePresentation else { return false }
        self.presentation = presentation
        epoch &+= 1
        pending = false; next = 0
        return true
    }

    mutating func request(at now: TimeInterval, interval: TimeInterval = 0.25) -> UInt64? {
        guard active, !pending, now >= next else { return nil }
        pending = true
        next = now + interval
        return epoch
    }

    mutating func complete(_ epoch: UInt64) -> Bool {
        guard active, pending, self.epoch == epoch else { return false }
        pending = false
        return true
    }
}
