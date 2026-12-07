import UIKit

/// 遥测面板：四块可独立移动、显示或隐藏的仪表卡片。
/// 坐标统一使用 0–1 的归一化矩形，手机预览与 CarPlay 画面按各自尺寸等比映射。
enum TelemetryPanel: String, CaseIterable, Codable {
    case speed, lean, gravity, battery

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
            config.frame = config.frame.snappedAndClamped()
            copy.panels[panel.rawValue] = config
        }
        return copy
    }

    var hasVisiblePanel: Bool {
        TelemetryPanel.allCases.contains { config($0).visible }
    }
}

/// 告警阈值集中在这里，后续设置面板可直接读取/修改，不影响采样与存档。
struct TelemetryThresholds {
    var leanWarn: Double = 30
    var leanDanger: Double = 42
    /// 倾角刻度半程，默认 ±45°；可在布局设置里调整。
    var leanScale: Double = 45
    var socWarn: Int = 30
    var socDanger: Int = 15
    var gWarning: Double = 0.8
    var speedWarning: Double = 100
    var speedFullScale: Double = 120
    var gFullScale: Double = 1

    static let standard = TelemetryThresholds()
}

enum TelemetryAccent: String {
    case normal, warn, danger

    var color: UIColor {
        switch self {
        case .normal: return UIColor(red: 0.133, green: 0.827, blue: 0.933, alpha: 1)
        case .warn: return UIColor(red: 0.984, green: 0.749, blue: 0.141, alpha: 1)
        case .danger: return UIColor(red: 0.937, green: 0.267, blue: 0.267, alpha: 1)
        }
    }
}

/// 一次渲染所需的全部读数；格式化文本在此集中生成。
struct TelemetryReadout {
    let speed: Double
    let peakSpeed: Double
    /// 倾角幅度：阈值配色只用幅度。
    let lean: Double
    /// 有符号倾角：仅用于左右方向与刻度球；nil 表示尚未标定。
    let signedLean: Double?
    let gForce: Double
    /// 横向/纵向 G 分量；nil 表示尚未确定车头方向。
    let lateralG: Double?
    let longitudinalG: Double?
    let soc: Int?
    let voltage: Double?
    let current: Double?
    let units: RideUnitSystem
    let thresholds: TelemetryThresholds

    var speedText: String { units.formattedSpeed(max(0, speed), digits: 0) }
    var peakText: String { units.formattedSpeed(max(0, peakSpeed), digits: 0) }
    var speedUnit: String { units.speedUnit }
    var gearText: String { "—" }

    var signedLeanText: String {
        guard let signedLean else { return "\(String(format: "%.1f", lean))°" }
        return "\(signedLean >= 0 ? "+" : "")\(String(format: "%.1f", signedLean))°"
    }
    var leanDirectionText: String {
        guard let signedLean else { return "—" }
        // 按符号决定方向：接近零度的直道也落在负值左侧、正值右侧。
        if CarWithinLanguage.isEnglish { return signedLean < 0 ? "◀ Left" : "Right ▶" }
        return signedLean < 0 ? "◀ 左倾" : "右倾 ▶"
    }
    var leanLeftText: String { CarWithinLanguage.isEnglish ? "◀ Left" : "◀ 左倾" }
    var leanRightText: String { CarWithinLanguage.isEnglish ? "Right ▶" : "右倾 ▶" }
    var leanScaleTicks: [String] {
        let half = thresholds.leanScale
        let quarter = Double(Int(half * 0.5))
        return ["-\(Int(half))°", "-\(Int(quarter))°", "0", "+\(Int(quarter))°", "+\(Int(half))°"]
    }
    var leanPosition: Double {
        guard let signedLean else { return 0.5 }
        let scale = max(1, thresholds.leanScale)
        return min(1, max(0, (signedLean + scale) / (scale * 2)))
    }
    /// 进度条以 km/h 满刻度为基准，避免切换单位后量程含义变化。
    var speedRatio: Double {
        min(1, max(0, speed / max(1, thresholds.speedFullScale)))
    }
    var speedBarDanger: Bool { speed > thresholds.speedWarning }
    var socRatio: Double { Double(max(0, min(100, soc ?? 0))) / 100 }
    var socText: String { soc.map { "\($0)" } ?? "—" }

    var lateralText: String { lateralG.map { String(format: "%+.2f g", $0) } ?? "—" }
    var longitudinalText: String { longitudinalG.map { String(format: "%+.2f g", $0) } ?? "—" }
    var lateralRatio: Double { min(1, max(-1, (lateralG ?? 0) / max(0.1, thresholds.gFullScale))) }
    var longitudinalRatio: Double { min(1, max(-1, (longitudinalG ?? 0) / max(0.1, thresholds.gFullScale))) }
    var lateralDanger: Bool { abs(lateralG ?? 0) > thresholds.gWarning }
    var longitudinalDanger: Bool { abs(longitudinalG ?? 0) > thresholds.gWarning }

    var peakLabel: String { CarWithinLanguage.isEnglish ? "Peak" : "最高" }
    var gearLabel: String { CarWithinLanguage.isEnglish ? "Gear" : "档位" }
    var lateralLabel: String { CarWithinLanguage.isEnglish ? "Lateral G (L/R)" : "横向 G（左/右）" }
    var longitudinalLabel: String { CarWithinLanguage.isEnglish ? "Long. G (accel/brake)" : "纵向 G（加速/制动）" }
    var voltageLabel: String { CarWithinLanguage.isEnglish ? "Voltage" : "电压" }
    var currentLabel: String { CarWithinLanguage.isEnglish ? "Current" : "电流" }

    var leanAccent: TelemetryAccent {
        let magnitude = abs(lean)
        if magnitude >= thresholds.leanDanger { return .danger }
        if magnitude >= thresholds.leanWarn { return .warn }
        return .normal
    }

    var batteryAccent: TelemetryAccent {
        guard let soc else { return .normal }
        if soc <= thresholds.socDanger { return .danger }
        if soc <= thresholds.socWarn { return .warn }
        return .normal
    }

    /// 只包含影响画面的值，避免视频每一帧都重新渲染位图。
    var cacheKey: String {
        let socPart = soc.map(String.init) ?? "nil"
        let voltagePart = voltage.map { String(format: "%.1f", $0) } ?? "nil"
        let currentPart = current.map { String(format: "%.1f", $0) } ?? "nil"
        let signedLeanPart = signedLean.map { String(format: "%.1f", $0) } ?? "nil"
        let lateralPart = lateralG.map { String(format: "%.2f", $0) } ?? "nil"
        let longitudinalPart = longitudinalG.map { String(format: "%.2f", $0) } ?? "nil"
        return "\(Int(speed.rounded()))|\(Int(peakSpeed.rounded()))|\(Int(lean.rounded()))|"
            + "\(signedLeanPart)|\(lateralPart)|\(longitudinalPart)|\(String(format: "%.2f", gForce))|"
            + "\(socPart)|\(voltagePart)|\(currentPart)|\(units.rawValue)|"
            + "\(thresholds.leanScale)|\(thresholds.speedFullScale)"
    }
}

/// 按车辆保存遥测面板布局；读取走内存缓存，视频队列无需每次解析 JSON。
final class TelemetryLayoutStore {
    static let shared = TelemetryLayoutStore()
    static let changed = Notification.Name("RideDeckTelemetryLayoutChanged")

    private let lock = NSLock()
    private var cachedVehicleID: UUID?
    private var cachedLayout = TelemetryLayout.standard
    private var currentGeneration = 0

    private init() {}

    var generation: Int {
        lock.lock(); defer { lock.unlock() }
        return currentGeneration
    }

    func layout(for vehicleID: UUID) -> TelemetryLayout {
        lock.lock()
        if cachedVehicleID == vehicleID {
            let layout = cachedLayout
            lock.unlock()
            return layout
        }
        lock.unlock()
        let loaded = Self.load(vehicleID)
        lock.lock()
        cachedVehicleID = vehicleID
        cachedLayout = loaded
        lock.unlock()
        return loaded
    }

    func save(_ layout: TelemetryLayout, for vehicleID: UUID) {
        let normalized = layout.normalized()
        if let data = try? JSONEncoder().encode(normalized) {
            UserDefaults.standard.set(data, forKey: Self.key(vehicleID))
        }
        lock.lock()
        cachedVehicleID = vehicleID
        cachedLayout = normalized
        currentGeneration += 1
        lock.unlock()
        NotificationCenter.default.post(name: Self.changed, object: vehicleID)
    }

    func reset(for vehicleID: UUID) {
        save(.standard, for: vehicleID)
    }

    private static func key(_ vehicleID: UUID) -> String {
        "ridedeck.telemetry.layout.\(vehicleID.uuidString)"
    }

    private static func load(_ vehicleID: UUID) -> TelemetryLayout {
        guard let data = UserDefaults.standard.data(forKey: key(vehicleID)),
              let layout = try? JSONDecoder().decode(TelemetryLayout.self, from: data) else {
            return .standard
        }
        return layout.normalized()
    }
}

/// 手机预览与 CarPlay 共用同一套绘制逻辑，保证版式和配色一致。
enum TelemetryPanelRenderer {
    private static let muted = UIColor.white.withAlphaComponent(0.72)
    private static let panelTitle = UIColor(red: 0.56, green: 0.70, blue: 0.75, alpha: 1)

    static func accent(for panel: TelemetryPanel, readout: TelemetryReadout) -> TelemetryAccent {
        switch panel {
        case .lean: return readout.leanAccent
        case .battery: return readout.batteryAccent
        case .speed, .gravity: return .normal
        }
    }

    static func draw(panel: TelemetryPanel, config: TelemetryPanelConfig, readout: TelemetryReadout,
                     in rect: CGRect, context: CGContext) {
        guard rect.width > 6, rect.height > 6 else { return }
        UIGraphicsPushContext(context)
        defer { UIGraphicsPopContext() }

        let tint = accent(for: panel, readout: readout)
        let radius = min(rect.width, rect.height) * 0.07
        let border = max(1.2, min(rect.width, rect.height) * 0.012)
        let shape = UIBezierPath(roundedRect: rect.insetBy(dx: border / 2, dy: border / 2),
                                 cornerRadius: radius)
        UIColor.black.withAlphaComponent(0.62).setFill()
        shape.fill()

        context.saveGState()
        context.setShadow(offset: .zero, blur: min(rect.width, rect.height) * 0.16,
                          color: tint.color.withAlphaComponent(0.55).cgColor)
        tint.color.setStroke()
        shape.lineWidth = border
        shape.stroke()
        context.restoreGState()

        let pad = max(5, min(rect.width, rect.height) * 0.07)
        let content = rect.insetBy(dx: pad, dy: pad * 0.6)
        let titleHeight = max(9, rect.height * 0.16)
        let dot = max(4, min(rect.width, rect.height) * 0.045)
        tint.color.setFill()
        UIBezierPath(ovalIn: CGRect(x: content.minX, y: content.minY + titleHeight * 0.45,
                                    width: dot, height: dot)).fill()
        drawText(panel.title,
                 in: CGRect(x: content.minX + dot + pad * 0.4, y: content.minY,
                            width: content.width - dot - pad * 0.4, height: titleHeight),
                 size: max(7, rect.height * 0.078), weight: .semibold, color: panelTitle)
        let body = CGRect(x: content.minX, y: content.minY + titleHeight + pad * 0.25,
                          width: content.width,
                          height: max(1, content.maxY - (content.minY + titleHeight + pad * 0.25)))

        switch panel {
        case .speed:
            drawSpeed(config: config, readout: readout, in: body, context: context)
        case .lean:
            drawLean(config: config, readout: readout, in: body, context: context)
        case .gravity:
            drawGravity(config: config, readout: readout, in: body, context: context)
        case .battery:
            drawBattery(config: config, readout: readout, accent: tint, in: body, context: context)
        }
    }

    // MARK: - 各面板

    private static func drawSpeed(config: TelemetryPanelConfig, readout: TelemetryReadout,
                                  in rect: CGRect, context: CGContext) {
        let showsValue = config.shows(.speedCurrent)
        let showsPeak = config.shows(.speedPeak)
        let showsGear = config.shows(.gear)
        let barHeight = max(3, rect.height * 0.09)
        let metaHeight = max(8, rect.height * 0.17)
        let metaY = rect.maxY - metaHeight

        if showsValue {
            let valueHeight = max(10, rect.height - metaHeight - barHeight - rect.height * 0.12)
            let valueRect = CGRect(x: rect.minX, y: rect.minY, width: rect.width * 0.74, height: valueHeight)
            drawText(readout.speedText, in: valueRect, size: max(12, rect.height * 0.56),
                     weight: .heavy, color: TelemetryAccent.normal.color)
            drawText(readout.speedUnit,
                     in: CGRect(x: rect.minX + rect.width * 0.76, y: rect.minY + valueHeight * 0.60,
                                width: rect.width * 0.24, height: valueHeight * 0.34),
                     size: max(6, rect.height * 0.11), weight: .semibold, color: muted)
            let barY = rect.minY + valueHeight + rect.height * 0.06
            let barRect = CGRect(x: rect.minX, y: barY, width: rect.width, height: barHeight)
            context.setFillColor(UIColor.white.withAlphaComponent(0.10).cgColor)
            UIBezierPath(roundedRect: barRect, cornerRadius: barHeight / 2).fill()
            let fillWidth = max(0, barRect.width * CGFloat(readout.speedRatio))
            if fillWidth > 0.5 {
                let fillColor = readout.speedBarDanger ? TelemetryAccent.danger.color : TelemetryAccent.normal.color
                fillColor.setFill()
                UIBezierPath(roundedRect: CGRect(x: barRect.minX, y: barRect.minY,
                                                 width: fillWidth, height: barHeight),
                             cornerRadius: barHeight / 2).fill()
            }
        }

        let metaRect = CGRect(x: rect.minX, y: metaY, width: rect.width, height: metaHeight)
        let size = max(7, rect.height * 0.115)
        if showsPeak {
            drawParts([(readout.peakLabel + " ", muted, size, .medium),
                       (readout.peakText, .white, size * 1.15, .bold),
                       (" " + readout.speedUnit, muted, size, .medium)],
                      in: CGRect(x: metaRect.minX, y: metaRect.minY,
                                 width: metaRect.width * 0.62, height: metaRect.height))
        }
        if showsGear {
            drawParts([(readout.gearLabel + " ", muted, size, .medium),
                       (readout.gearText, .white, size * 1.15, .bold)],
                      in: CGRect(x: metaRect.minX + metaRect.width * 0.62, y: metaRect.minY,
                                 width: metaRect.width * 0.38, height: metaRect.height),
                      alignment: .right)
        }
    }

    private static func drawLean(config: TelemetryPanelConfig, readout: TelemetryReadout,
                                 in rect: CGRect, context: CGContext) {
        let accent = readout.leanAccent.color
        let showsAngle = config.shows(.leanAngle)
        let showsDirection = config.shows(.leanDirection)
        let showsScale = config.shows(.leanScale)

        let tickHeight = showsScale ? max(7, rect.height * 0.12) : 0
        let barHeight = showsScale ? max(4, rect.height * 0.06) : 0
        let gap = max(2, rect.height * 0.02)
        let scaleBlock = showsScale ? barHeight + tickHeight + gap * 2 : 0
        let valueRect = CGRect(x: rect.minX, y: rect.minY, width: rect.width,
                               height: max(10, rect.height - scaleBlock - gap))
        let directionSize = max(8, min(valueRect.height * 0.30, rect.height * 0.18))
        let angleSize = max(12, min(valueRect.height * 0.78, rect.height * 0.38))
        // 度数固定居中，左右方向文字各占一侧；正负只决定哪一侧高亮。
        let labelWidth = valueRect.width * 0.22
        let centerRect = CGRect(x: valueRect.minX + labelWidth, y: valueRect.minY,
                                width: max(10, valueRect.width - labelWidth * 2),
                                height: valueRect.height)
        let leftRect = CGRect(x: valueRect.minX, y: valueRect.minY,
                              width: labelWidth, height: valueRect.height)
        let rightRect = CGRect(x: valueRect.maxX - labelWidth, y: valueRect.minY,
                               width: labelWidth, height: valueRect.height)
        let inactive = UIColor.white.withAlphaComponent(0.42)
        let signedLeanValue = readout.signedLean ?? 0

        if showsAngle {
            // 方向文字固定贴在两侧：负值高亮左侧，正值高亮右侧，近零直道也按符号落边。
            if showsDirection {
                drawText(readout.leanLeftText, in: leftRect, size: directionSize,
                         weight: .bold, color: signedLeanValue < 0 ? accent : inactive,
                         alignment: .left)
                drawText(readout.leanRightText, in: rightRect, size: directionSize,
                         weight: .bold, color: signedLeanValue > 0 ? accent : inactive,
                         alignment: .right)
            }
            drawText(readout.signedLeanText, in: centerRect, size: angleSize,
                     weight: .heavy, color: accent, alignment: .center)
        } else if showsDirection {
            drawText(readout.leanDirectionText, in: valueRect, size: directionSize,
                     weight: .bold, color: accent, alignment: .center)
        }

        guard showsScale else { return }
        let tickY = rect.maxY - tickHeight
        let barY = tickY - gap - barHeight
        let barRect = CGRect(x: rect.minX, y: barY, width: rect.width, height: barHeight)
        UIColor.white.withAlphaComponent(0.10).setFill()
        UIBezierPath(roundedRect: barRect, cornerRadius: barHeight / 2).fill()
        UIColor.white.withAlphaComponent(0.35).setFill()
        UIBezierPath(rect: CGRect(x: barRect.midX - 0.5, y: barRect.minY - 1,
                                  width: 1, height: barHeight + 2)).fill()

        let ticks = readout.leanScaleTicks
        let tickSize = max(6, tickHeight * 0.78)
        for (index, tick) in ticks.enumerated() {
            let slotWidth = rect.width * 0.25
            let x: CGFloat
            let alignment: NSTextAlignment
            switch index {
            case 0:
                x = rect.minX; alignment = .left
            case 1:
                x = rect.minX + rect.width * 0.25 - slotWidth / 2; alignment = .center
            case 2:
                x = rect.midX - slotWidth / 2; alignment = .center
            case 3:
                x = rect.minX + rect.width * 0.75 - slotWidth / 2; alignment = .center
            default:
                x = rect.maxX - slotWidth; alignment = .right
            }
            drawText(tick, in: CGRect(x: x, y: tickY, width: slotWidth, height: tickHeight),
                     size: tickSize, weight: .medium, color: UIColor.white.withAlphaComponent(0.55),
                     alignment: alignment)
        }

        let ballSize = max(5, min(rect.height * 0.09, rect.width * 0.09))
        let rawX = barRect.minX + barRect.width * CGFloat(readout.leanPosition)
        let ballX = min(barRect.maxX - ballSize / 2, max(barRect.minX + ballSize / 2, rawX))
        let ballRect = CGRect(x: ballX - ballSize / 2, y: barRect.midY - ballSize / 2,
                              width: ballSize, height: ballSize)
        context.saveGState()
        context.setShadow(offset: .zero, blur: ballSize * 0.8, color: accent.withAlphaComponent(0.9).cgColor)
        accent.setFill()
        UIBezierPath(ovalIn: ballRect).fill()
        context.restoreGState()
    }

    private static func drawGravity(config: TelemetryPanelConfig, readout: TelemetryReadout,
                                    in rect: CGRect, context: CGContext) {
        var items: [(label: String, text: String, ratio: Double, danger: Bool)] = []
        if config.shows(.lateralG) {
            items.append((readout.lateralLabel, readout.lateralText,
                          readout.lateralRatio, readout.lateralDanger))
        }
        if config.shows(.longitudinalG) {
            items.append((readout.longitudinalLabel, readout.longitudinalText,
                          readout.longitudinalRatio, readout.longitudinalDanger))
        }
        guard !items.isEmpty else { return }
        let slotHeight = rect.height / CGFloat(items.count)
        let size = max(7, rect.height * 0.10)
        let barHeight = max(3, rect.height * 0.07)
        for (index, item) in items.enumerated() {
            let top = rect.minY + slotHeight * CGFloat(index)
            let rowHeight = max(8, slotHeight * 0.52)
            drawGRow(label: item.label, text: item.text, ratio: item.ratio, danger: item.danger,
                     in: CGRect(x: rect.minX, y: top, width: rect.width, height: rowHeight),
                     barY: top + rowHeight + slotHeight * 0.08,
                     barHeight: barHeight, size: size)
        }
    }

    private static func drawGRow(label: String, text: String, ratio: Double, danger: Bool,
                                 in row: CGRect, barY: CGFloat, barHeight: CGFloat, size: CGFloat) {
        drawParts([(label, muted, size, .medium)],
                  in: CGRect(x: row.minX, y: row.minY, width: row.width * 0.62, height: row.height))
        drawParts([(text, .white, size * 1.2, .bold)],
                  in: CGRect(x: row.minX + row.width * 0.62, y: row.minY,
                             width: row.width * 0.38, height: row.height),
                  alignment: .right)

        let track = CGRect(x: row.minX, y: barY, width: row.width, height: barHeight)
        UIColor.white.withAlphaComponent(0.10).setFill()
        UIBezierPath(roundedRect: track, cornerRadius: barHeight / 2).fill()
        UIColor.white.withAlphaComponent(0.30).setFill()
        UIBezierPath(rect: CGRect(x: track.midX - 0.5, y: track.minY,
                                  width: 1, height: barHeight)).fill()

        let clamped = min(1, max(-1, ratio))
        let fillWidth = track.width / 2 * CGFloat(abs(clamped))
        guard fillWidth > 0.5 else { return }
        let color = danger ? TelemetryAccent.danger.color : TelemetryAccent.normal.color
        color.setFill()
        let x = clamped >= 0 ? track.midX : track.midX - fillWidth
        UIBezierPath(roundedRect: CGRect(x: x, y: track.minY, width: fillWidth, height: barHeight),
                     cornerRadius: barHeight / 2).fill()
    }

    private static func drawBattery(config: TelemetryPanelConfig, readout: TelemetryReadout,
                                    accent: TelemetryAccent, in rect: CGRect, context: CGContext) {
        let showsSoc = config.shows(.soc)
        let showsVoltage = config.shows(.voltage)
        let showsCurrent = config.shows(.current)
        let metaHeight = (showsVoltage || showsCurrent) ? max(8, rect.height * 0.16) : 0
        let mainHeight = max(10, rect.height - metaHeight)

        if showsSoc {
            let iconWidth = min(rect.width * 0.20, mainHeight * 1.05)
            let iconHeight = min(mainHeight * 0.50, iconWidth * 0.48)
            let iconRect = CGRect(x: rect.minX, y: rect.minY + (mainHeight - iconHeight) / 2,
                                  width: iconWidth, height: iconHeight)
            let outline = UIBezierPath(roundedRect: iconRect, cornerRadius: iconHeight * 0.16)
            accent.color.setStroke(); outline.lineWidth = max(1.2, iconHeight * 0.10); outline.stroke()
            let tip = CGRect(x: iconRect.maxX + 1, y: iconRect.midY - iconHeight * 0.18,
                             width: max(2, iconHeight * 0.10), height: iconHeight * 0.36)
            accent.color.setFill()
            UIBezierPath(roundedRect: tip, cornerRadius: 1).fill()
            let inset = max(2, iconHeight * 0.12)
            let fillRect = CGRect(x: iconRect.minX + inset, y: iconRect.minY + inset,
                                  width: max(0, (iconRect.width - inset * 2) * CGFloat(readout.socRatio)),
                                  height: max(0, iconRect.height - inset * 2))
            if fillRect.width > 0.5 {
                accent.color.setFill()
                UIBezierPath(roundedRect: fillRect, cornerRadius: inset * 0.6).fill()
            }
            let numberColor = accent.rawValue == TelemetryAccent.normal.rawValue ? UIColor.white : accent.color
            drawParts([(readout.socText, numberColor, max(12, mainHeight * 0.60), .heavy),
                       ("%", muted, max(7, mainHeight * 0.24), .semibold)],
                      in: CGRect(x: rect.minX + iconWidth + rect.width * 0.05, y: rect.minY,
                                 width: rect.width - iconWidth - rect.width * 0.05, height: mainHeight))
        }

        let size = max(7, rect.height * 0.105)
        let metaY = rect.maxY - metaHeight
        if showsVoltage {
            drawParts([(readout.voltageLabel + " ", muted, size, .medium),
                       (readout.voltage.map { String(format: "%.1f", $0) } ?? "—", .white, size * 1.15, .bold),
                       (" V", muted, size, .medium)],
                      in: CGRect(x: rect.minX, y: metaY, width: rect.width * 0.5, height: metaHeight))
        }
        if showsCurrent {
            drawParts([(readout.currentLabel + " ", muted, size, .medium),
                       (readout.current.map { String(format: "%.1f", $0) } ?? "—", .white, size * 1.15, .bold),
                       (" A", muted, size, .medium)],
                      in: CGRect(x: rect.midX, y: metaY, width: rect.width * 0.5, height: metaHeight),
                      alignment: .right)
        }
    }

    private static func drawText(_ text: String, in rect: CGRect, size: CGFloat, weight: UIFont.Weight,
                                 color: UIColor, alignment: NSTextAlignment = .left) {
        guard rect.width > 1, rect.height > 1, !text.isEmpty else { return }
        let minimum = max(5, min(rect.height, rect.width) * 0.10)
        let base = UIFont.monospacedDigitSystemFont(ofSize: max(minimum, size), weight: weight)
        let measured = (text as NSString).size(withAttributes: [.font: base]).width
        let font = measured > rect.width ? base.withSize(max(minimum, size * rect.width / measured)) : base
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = alignment
        paragraph.lineBreakMode = .byTruncatingTail
        let lineHeight = font.lineHeight
        let drawRect = CGRect(x: rect.minX, y: rect.midY - lineHeight / 2,
                              width: rect.width, height: lineHeight)
        (text as NSString).draw(in: drawRect, withAttributes: [
            .font: font, .foregroundColor: color, .paragraphStyle: paragraph
        ])
    }

    /// 一段文字里混排不同字号/颜色（标签 + 数值 + 单位），并整体缩放到行宽。
    private static func drawParts(_ parts: [(text: String, color: UIColor, size: CGFloat, weight: UIFont.Weight)],
                                  in rect: CGRect, alignment: NSTextAlignment = .left) {
        guard rect.width > 1, rect.height > 1, !parts.isEmpty else { return }
        let minimum = max(4, min(rect.height, rect.width) * 0.08)
        func makeFont(_ size: CGFloat, _ weight: UIFont.Weight) -> UIFont {
            UIFont.monospacedDigitSystemFont(ofSize: max(minimum, size), weight: weight)
        }
        var fonts = parts.map { makeFont($0.size, $0.weight) }
        let total = zip(parts, fonts).reduce(CGFloat(0)) {
            $0 + ($1.0.text as NSString).size(withAttributes: [.font: $1.1]).width
        }
        if total > rect.width, total > 0 {
            let scale = rect.width / total
            fonts = parts.map { makeFont($0.size * scale, $0.weight) }
        }
        let string = NSMutableAttributedString()
        for (part, font) in zip(parts, fonts) {
            string.append(NSAttributedString(string: part.text,
                                             attributes: [.font: font, .foregroundColor: part.color]))
        }
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = alignment
        paragraph.lineBreakMode = .byTruncatingTail
        string.addAttribute(.paragraphStyle, value: paragraph,
                            range: NSRange(location: 0, length: string.length))
        let lineHeight = fonts.map(\.lineHeight).max() ?? 0
        string.draw(in: CGRect(x: rect.minX, y: rect.midY - lineHeight / 2,
                               width: rect.width, height: lineHeight))
    }
}

// MARK: - 浏览器数据

extension TelemetryReadout {
    /// 虚拟仪表占满整块画面，浏览器只需一套字段，皮肤样式在页面内用 CSS 区分。
    func browserDashboard(skin: DashboardSkin) -> [String: Any] {
        [
            "type": "dashboard",
            "skin": skin.rawValue,
            "speed": speedText, "unit": speedUnit,
            "peak": peakText, "peakLabel": peakLabel,
            "ratio": speedRatio, "danger": speedBarDanger,
            "lean": signedLeanText, "direction": leanDirectionText,
            "lateral": lateralText, "longitudinal": longitudinalText,
            "soc": socText, "hasSoc": soc != nil,
            "leanLabel": CWL("倾角"), "lateralLabel": CWL("横向 G"), "socLabel": CWL("电量"),
            "voltage": voltage.map { String(format: "%.1f", $0) } ?? "—",
            "current": current.map { String(format: "%.1f", $0) } ?? "—"
        ]
    }

    /// 浏览器没有视频合成能力，按同一坐标模型生成 DOM 面板数据。
    func browserPanels(layout: TelemetryLayout) -> [[String: Any]] {
        TelemetryPanel.allCases.map { panel in
            let config = layout.config(panel)
            let accent = TelemetryPanelRenderer.accent(for: panel, readout: self)
            var panelData: [String: Any] = [
                "kind": panel.rawValue,
                "title": panel.browserTitle,
                "x": config.frame.x, "y": config.frame.y,
                "w": config.frame.w, "h": config.frame.h,
                "visible": config.visible,
                "accent": accent.rawValue
            ]
            switch panel {
            case .speed:
                panelData.merge([
                    "speed": speedText, "unit": speedUnit,
                    "peak": peakText, "gear": gearText,
                    "peakLabel": peakLabel, "gearLabel": gearLabel,
                    "showSpeed": config.shows(.speedCurrent),
                    "showPeak": config.shows(.speedPeak),
                    "showGear": config.shows(.gear),
                    "ratio": speedRatio,
                    "danger": speedBarDanger
                ]) { _, new in new }
            case .lean:
                panelData.merge([
                    "value": signedLeanText, "direction": leanDirectionText,
                    "leftWord": leanLeftText, "rightWord": leanRightText,
                    "left": (signedLean ?? 0) < 0,
                    "right": (signedLean ?? 0) > 0,
                    "position": leanPosition,
                    "ticks": leanScaleTicks,
                    "showAngle": config.shows(.leanAngle),
                    "showDirection": config.shows(.leanDirection),
                    "showScale": config.shows(.leanScale)
                ]) { _, new in new }
            case .gravity:
                panelData.merge([
                    "latLabel": lateralLabel, "lonLabel": longitudinalLabel,
                    "latText": lateralText, "lonText": longitudinalText,
                    "latRatio": lateralRatio, "lonRatio": longitudinalRatio,
                    "latDanger": lateralDanger, "lonDanger": longitudinalDanger,
                    "showLateral": config.shows(.lateralG),
                    "showLongitudinal": config.shows(.longitudinalG)
                ]) { _, new in new }
            case .battery:
                panelData.merge([
                    "soc": socText, "socRatio": socRatio,
                    "voltage": voltage.map { String(format: "%.1f", $0) } ?? "—",
                    "current": current.map { String(format: "%.1f", $0) } ?? "—",
                    "voltageLabel": voltageLabel, "currentLabel": currentLabel,
                    "showSoc": config.shows(.soc),
                    "showVoltage": config.shows(.voltage),
                    "showCurrent": config.shows(.current)
                ]) { _, new in new }
            }
            return panelData
        }
    }
}
