import CoreGraphics
import Foundation

/// 遥测面板：四块可独立移动、显示或隐藏的仪表卡片。
/// 坐标统一使用 0–1 的归一化矩形，手机预览与 CarPlay 画面按各自尺寸等比映射。
enum TelemetryPanel: String, CaseIterable, Codable {
    case speed, lean, gravity, battery

    // The live G dot is composited above its dial, so keep that panel in front in every renderer.
    static let renderingOrder: [TelemetryPanel] = [.speed, .lean, .battery, .gravity]

    var title: String {
        switch self {
        case .speed: return "SPEED · 车速"
        case .lean: return "LEAN · 车身倾角"
        case .gravity: return "G-FORCE · 加速度"
        case .battery: return "BMS · 电池"
        }
    }

    var displayName: String {
        switch self {
        case .speed: return "车速"
        case .lean: return "倾角"
        case .gravity: return "G 值"
        case .battery: return "BMS 电量"
        }
    }

    var browserTitle: String {
        guard CarWithinLanguage.isEnglish else { return title }
        switch self {
        case .speed: return "SPEED"
        case .lean: return "LEAN ANGLE"
        case .gravity: return "G-FORCE"
        case .battery: return "BATTERY"
        }
    }

    var defaultFrame: CGRect {
        switch self {
        case .speed: return CGRect(x: 0.03, y: 0.04, width: 0.31, height: 0.30)
        case .battery: return CGRect(x: 0.66, y: 0.04, width: 0.31, height: 0.26)
        case .gravity: return CGRect(x: 0.66, y: 0.34, width: 0.31, height: 0.30)
        case .lean: return CGRect(x: 0.26, y: 0.67, width: 0.48, height: 0.29)
        }
    }
}

/// 面板内可单独开关的读数项。
enum TelemetryContent: String, CaseIterable, Codable {
    case speedCurrent, speedPeak, gear
    case leanAngle, leanDirection, leanScale
    case lateralG, longitudinalG
    case soc, voltage, current

    var panel: TelemetryPanel {
        switch self {
        case .speedCurrent, .speedPeak, .gear: return .speed
        case .leanAngle, .leanDirection, .leanScale: return .lean
        case .lateralG, .longitudinalG: return .gravity
        case .soc, .voltage, .current: return .battery
        }
    }

    var title: String {
        switch self {
        case .speedCurrent: return "当前车速"
        case .speedPeak: return "最高车速"
        case .gear: return "挡位"
        case .leanAngle: return "倾角度数"
        case .leanDirection: return "左右方向"
        case .leanScale: return "倾角刻度"
        case .lateralG: return "横向 G（左/右）"
        case .longitudinalG: return "纵向 G（加速/制动）"
        case .soc: return "电量百分比"
        case .voltage: return "电压"
        case .current: return "电流"
        }
    }
}

struct TelemetryFrame: Codable, Equatable {
    var x: Double
    var y: Double
    var w: Double
    var h: Double

    init(x: Double, y: Double, w: Double, h: Double) {
        self.x = x; self.y = y; self.w = w; self.h = h
    }

    init(_ rect: CGRect) {
        self.init(x: Double(rect.minX), y: Double(rect.minY),
                  w: Double(rect.width), h: Double(rect.height))
    }

    var cgRect: CGRect { CGRect(x: x, y: y, width: w, height: h) }

    func rect(in size: CGSize) -> CGRect {
        CGRect(x: CGFloat(x) * size.width, y: CGFloat(y) * size.height,
               width: CGFloat(w) * size.width, height: CGFloat(h) * size.height)
    }

    /// 保持矩形完整落在画布内，并吸附到 2.5% 网格。
    func snappedAndClamped() -> TelemetryFrame {
        let step = 0.025
        let minSize = 0.12
        var width = min(max(w, minSize), 1)
        var height = min(max(h, minSize), 1)
        width = (width / step).rounded() * step
        height = (height / step).rounded() * step
        var originX = (x / step).rounded() * step
        var originY = (y / step).rounded() * step
        originX = min(max(0, originX), 1 - width)
        originY = min(max(0, originY), 1 - height)
        return TelemetryFrame(x: originX, y: originY, w: width, h: height)
    }
}

struct TelemetryPanelConfig: Codable, Equatable {
    var visible: Bool
    var frame: TelemetryFrame
    /// 存储关闭的读数项，后续新增读数项默认开启。
    var hiddenContents: [String]
    /// Missing in existing layouts; nil means the original default (100%).
    var gravityFillPercent: Int? = nil

    var gravityFill: Int { min(100, max(0, gravityFillPercent ?? 100)) }
    var gravityFillOpacity: CGFloat { CGFloat(gravityFill) / 100 }

    static func standard(_ panel: TelemetryPanel) -> TelemetryPanelConfig {
        TelemetryPanelConfig(visible: true, frame: TelemetryFrame(panel.defaultFrame), hiddenContents: [])
    }

    func shows(_ content: TelemetryContent) -> Bool {
        !hiddenContents.contains(content.rawValue)
    }

    mutating func setShown(_ shown: Bool, for content: TelemetryContent) {
        if shown {
            hiddenContents.removeAll { $0 == content.rawValue }
        } else if !hiddenContents.contains(content.rawValue) {
            hiddenContents.append(content.rawValue)
        }
    }
}

struct TelemetryLayout: Codable, Equatable {
    var panels: [String: TelemetryPanelConfig]
    /// 倾角刻度半程最大值（°），面板显示 -max…+max。
    var leanScale: Double
    /// 车速进度条满刻度（km/h）。
    var speedFullScaleKPH: Double

    init(panels: [String: TelemetryPanelConfig], leanScale: Double = 45, speedFullScaleKPH: Double = 120) {
        self.panels = panels
        self.leanScale = leanScale
        self.speedFullScaleKPH = speedFullScaleKPH
    }

    private enum CodingKeys: String, CodingKey { case panels, leanScale, speedFullScaleKPH }

    /// 旧存档没有刻度字段，按默认值补齐，避免整份布局被丢弃。
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        panels = try container.decodeIfPresent([String: TelemetryPanelConfig].self, forKey: .panels) ?? [:]
        leanScale = try container.decodeIfPresent(Double.self, forKey: .leanScale) ?? 45
        speedFullScaleKPH = try container.decodeIfPresent(Double.self, forKey: .speedFullScaleKPH) ?? 120
    }

    static let standard: TelemetryLayout = {
        var panels: [String: TelemetryPanelConfig] = [:]
        for panel in TelemetryPanel.allCases {
            panels[panel.rawValue] = TelemetryPanelConfig.standard(panel)
        }
        return TelemetryLayout(panels: panels)
    }()

    func config(_ panel: TelemetryPanel) -> TelemetryPanelConfig {
        panels[panel.rawValue] ?? .standard(panel)
    }

    mutating func set(_ config: TelemetryPanelConfig, for panel: TelemetryPanel) {
        panels[panel.rawValue] = config
    }

    /// 旧版本或损坏的存档缺少面板时补齐默认值，并保证矩形不会跑出画布。
    func normalized() -> TelemetryLayout {
        var copy = self
        copy.leanScale = min(90, max(10, copy.leanScale))
        copy.speedFullScaleKPH = min(300, max(30, copy.speedFullScaleKPH))
        for panel in TelemetryPanel.allCases {
            var config = copy.panels[panel.rawValue] ?? .standard(panel)
            // Square sizes are stored as exact width/height fractions for the edited canvas.
            config.frame = panel == .gravity ? config.frame.clampedInside() : config.frame.snappedAndClamped()
            if config.gravityFillPercent != nil { config.gravityFillPercent = config.gravityFill }
            copy.panels[panel.rawValue] = config
        }
        return copy
    }

    var hasVisiblePanel: Bool {
        TelemetryPanel.allCases.contains { config($0).visible }
    }
}

/// Shared by the native compositor and editor. The saved rectangle is normalized to the full
/// output canvas, but the G panel's aspect ratio is measured in pixels, not fractions.
extension TelemetryPanel {
    func rect(for frame: TelemetryFrame, in canvas: CGSize) -> CGRect {
        let rect = frame.rect(in: canvas)
        guard self == .gravity else { return rect }
        let side = min(rect.width, rect.height)
        return CGRect(origin: rect.origin, size: CGSize(width: side, height: side))
    }

    func resized(_ start: CGRect, by delta: CGPoint, in canvas: CGSize) -> CGRect {
        let maxWidth = max(0, canvas.width - start.minX)
        let maxHeight = max(0, canvas.height - start.minY)
        if self == .gravity {
            // Project a diagonal drag onto the square's equal-width/equal-height constraint.
            let maxSide = min(maxWidth, maxHeight)
            let minSide = min(maxSide, min(canvas.width, canvas.height) * 0.14)
            let side = min(maxSide, max(minSide, start.width + (delta.x + delta.y) / 2))
            return CGRect(origin: start.origin, size: CGSize(width: side, height: side))
        }
        let w = min(maxWidth, max(canvas.width * 0.12, start.width + delta.x))
        let h = min(maxHeight, max(canvas.height * 0.12, start.height + delta.y))
        return CGRect(origin: start.origin, size: CGSize(width: w, height: h))
    }

    func committedFrame(_ rect: CGRect, in canvas: CGSize, resizing: Bool) -> TelemetryFrame {
        guard canvas.width > 0, canvas.height > 0 else { return TelemetryFrame(defaultFrame) }
        var frame = TelemetryFrame(x: Double(rect.minX / canvas.width), y: Double(rect.minY / canvas.height),
                                   w: Double(rect.width / canvas.width), h: Double(rect.height / canvas.height))
        guard self == .gravity else { return frame.snappedAndClamped() }
        let step = 0.025
        if resizing {
            let shortEdge = min(canvas.width, canvas.height)
            let grid = shortEdge * CGFloat(step)
            let limit = max(0, min(canvas.width - rect.minX, canvas.height - rect.minY))
            let side = min(limit, max(shortEdge * 0.14, (rect.width / grid).rounded() * grid))
            frame.w = Double(side / canvas.width)
            frame.h = Double(side / canvas.height)
        } else {
            frame.x = (frame.x / step).rounded() * step
            frame.y = (frame.y / step).rounded() * step
        }
        return frame.clampedInside()
    }
}

extension TelemetryFrame {
    fileprivate func clampedInside() -> TelemetryFrame {
        let width = w.isFinite ? min(max(w, 0.01), 1) : 0.30
        let height = h.isFinite ? min(max(h, 0.01), 1) : 0.30
        return TelemetryFrame(x: x.isFinite ? min(max(x, 0), 1 - width) : 0,
                              y: y.isFinite ? min(max(y, 0), 1 - height) : 0,
                              w: width, h: height)
    }
}

/// Signed display coordinates only; this never alters the RideRecorder's samples or peaks.
struct GravityDialReading: Equatable {
    static let logicalSize: CGFloat = 248
    static let rim: CGFloat = 61
    static let dotTravel: CGFloat = 55.5
    static let dotArtworkSize: CGFloat = 40
    static let duration: TimeInterval = 0.1
    static let warningG: Double = 0.95

    let top: String?
    let bottom: String?
    let left: String?
    let right: String?
    let position: CGPoint?
    let isWarning: Bool

    init(lateral: Double?, longitudinal: Double?, showsLateral: Bool, showsLongitudinal: Bool) {
        let sideways: Double? = showsLateral ? lateral.flatMap { $0.isFinite ? $0 : nil } : nil
        let forward: Double? = showsLongitudinal ? longitudinal.flatMap { $0.isFinite ? $0 : nil } : nil
        top = showsLongitudinal ? Self.value(forward, sign: 1) : nil
        bottom = showsLongitudinal ? Self.value(forward, sign: -1) : nil
        left = showsLateral ? Self.value(sideways, sign: -1) : nil
        right = showsLateral ? Self.value(sideways, sign: 1) : nil
        let x = sideways ?? 0, y = -(forward ?? 0)
        let magnitude = hypot(x, y)
        isWarning = magnitude >= Self.warningG
        if sideways == nil && forward == nil {
            position = nil
        } else if magnitude.isFinite {
            let scale = max(1, magnitude)
            position = CGPoint(x: x / scale, y: y / scale)
        } else {
            let largest = max(abs(x), abs(y)) // Preserve direction even on an overflowing input vector.
            let normalized = hypot(x / largest, y / largest)
            position = CGPoint(x: x / largest / normalized, y: y / largest / normalized)
        }
    }

    private static func value(_ reading: Double?, sign: Double) -> String {
        reading.map { String(format: "%.2f", $0 * sign > 0 ? $0 * sign : 0.0) } ?? "—"
    }

    static func markerRect(at point: CGPoint, in panel: CGRect) -> CGRect {
        let unit = min(panel.width, panel.height) / logicalSize
        let half = dotArtworkSize * unit / 2
        return CGRect(x: panel.midX + point.x * dotTravel * unit - half,
                      y: panel.midY + point.y * dotTravel * unit - half, width: 2 * half, height: 2 * half)
    }
}

struct GravityDialMotion {
    let from: CGPoint
    let target: CGPoint
    let start: TimeInterval

    func position(at now: TimeInterval) -> CGPoint {
        let t = CGFloat(min(1, max(0, (now - start) / GravityDialReading.duration)))
        return CGPoint(x: from.x + (target.x - from.x) * t, y: from.y + (target.y - from.y) * t)
    }
}

/// Nothing is formatted or rendered for an off-screen editor or during a drag.
struct TelemetryPreviewRefreshGate {
    var isVisible = false
    var isEditing = false
    private var next = 0.0

    mutating func allow(at now: TimeInterval, force: Bool = false) -> Bool {
        guard isVisible, !isEditing, force || now >= next else { return false }
        next = now + 0.1
        return true
    }
}
