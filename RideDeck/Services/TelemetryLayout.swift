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
    case combinedG, gBars
    case soc, voltage, current

    var panel: TelemetryPanel {
        switch self {
        case .speedCurrent, .speedPeak, .gear: return .speed
        case .leanAngle, .leanDirection, .leanScale: return .lean
        case .combinedG, .gBars: return .gravity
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
        case .combinedG: return "合成 G 值"
        case .gBars: return "G 值进度条"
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
        if abs(signedLean) < 1 { return CarWithinLanguage.isEnglish ? "Straight" : "直道" }
        if CarWithinLanguage.isEnglish { return signedLean < 0 ? "◀ Left" : "Right ▶" }
        return signedLean < 0 ? "◀ 左倾" : "右倾 ▶"
    }
    var leanPosition: Double {
        guard let signedLean else { return 0.5 }
        return min(1, max(0, (signedLean + 45) / 90))
    }
    /// 进度条按显示单位计算，英制下表盘满刻度同样是 120。
    var speedRatio: Double {
        min(1, max(0, units.speed(speed) / thresholds.speedFullScale))
    }
    var speedBarDanger: Bool { units.speed(speed) > thresholds.speedWarning }
    var socRatio: Double { Double(max(0, min(100, soc ?? 0))) / 100 }
    var socText: String { soc.map { "\($0)" } ?? "—" }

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
        return "\(Int(speed.rounded()))|\(Int(peakSpeed.rounded()))|\(Int(lean.rounded()))|"
            + "\(signedLeanPart)|\(String(format: "%.2f", gForce))|"
            + "\(socPart)|\(voltagePart)|\(currentPart)|\(units.rawValue)"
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
        let radius = min(rect.width, rect.height) * 0.09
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
                 size: max(7, rect.height * 0.078), weight: .semibold, color: muted)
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
        let barHeight = max(3, rect.height * 0.10)
        let metaHeight = max(8, rect.height * 0.18)
        let metaY = rect.maxY - metaHeight

        if showsValue {
            let valueHeight = max(10, rect.height - metaHeight - barHeight - rect.height * 0.10)
            let valueRect = CGRect(x: rect.minX, y: rect.minY, width: rect.width * 0.76, height: valueHeight)
            drawText(readout.speedText, in: valueRect, size: max(12, rect.height * 0.52),
                     weight: .heavy, color: .white)
            drawText(readout.speedUnit,
                     in: CGRect(x: rect.minX + rect.width * 0.78, y: rect.minY + valueHeight * 0.55,
                                width: rect.width * 0.22, height: valueHeight * 0.4),
                     size: max(7, rect.height * 0.13), weight: .semibold, color: muted)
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

        var meta: [String] = []
        if showsPeak { meta.append("最高 \(readout.peakText) \(readout.speedUnit)") }
        if showsGear { meta.append("挡位 \(readout.gearText)") }
        if !meta.isEmpty {
            drawText(meta.joined(separator: " · "),
                     in: CGRect(x: rect.minX, y: metaY, width: rect.width, height: metaHeight),
                     size: max(7, rect.height * 0.135), weight: .medium, color: muted)
        }
    }

    private static func drawLean(config: TelemetryPanelConfig, readout: TelemetryReadout,
                                 in rect: CGRect, context: CGContext) {
        let accent = readout.leanAccent.color
        let showsAngle = config.shows(.leanAngle)
        let showsDirection = config.shows(.leanDirection)
        let showsScale = config.shows(.leanScale)
        let scaleHeight = showsScale ? max(6, rect.height * 0.24) : 0
        let textHeight = max(10, rect.height - scaleHeight)

        if showsDirection {
            drawText(readout.leanDirectionText,
                     in: CGRect(x: rect.minX, y: rect.minY, width: rect.width * 0.34, height: textHeight),
                     size: max(7, rect.height * 0.20), weight: .bold, color: accent)
        }
        if showsAngle {
            drawText(readout.signedLeanText,
                     in: CGRect(x: showsDirection ? rect.minX + rect.width * 0.34 : rect.minX,
                                y: rect.minY, width: rect.width * (showsDirection ? 0.66 : 1),
                                height: textHeight),
                     size: max(12, rect.height * 0.42), weight: .heavy, color: accent,
                     alignment: showsDirection ? .left : .center)
        }

        guard showsScale else { return }
        let barY = rect.maxY - scaleHeight * 0.62
        let barHeight = max(4, rect.height * 0.07)
        let barRect = CGRect(x: rect.minX, y: barY, width: rect.width, height: barHeight)
        UIColor.white.withAlphaComponent(0.10).setFill()
        UIBezierPath(roundedRect: barRect, cornerRadius: barHeight / 2).fill()
        let centerX = barRect.midX
        UIColor.white.withAlphaComponent(0.35).setFill()
        UIBezierPath(rect: CGRect(x: centerX - 0.5, y: barRect.minY - 1,
                                  width: 1, height: barHeight + 2)).fill()
        let ballSize = max(6, min(rect.height * 0.13, rect.width * 0.10))
        let ballX = barRect.minX + barRect.width * CGFloat(readout.leanPosition)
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
        let showsValue = config.shows(.combinedG)
        let showBar = config.shows(.gBars)
        guard showsValue || showBar else { return }
        let danger = readout.gForce > readout.thresholds.gWarning
        if showsValue {
            drawText("合成 G",
                     in: CGRect(x: rect.minX, y: rect.minY, width: rect.width * 0.42, height: rect.height * 0.30),
                     size: max(7, rect.height * 0.12), weight: .medium, color: muted)
            drawText(String(format: "%.2f g", max(0, readout.gForce)),
                     in: CGRect(x: rect.minX, y: rect.minY + rect.height * 0.18,
                                width: rect.width, height: rect.height * 0.50),
                     size: max(12, rect.height * 0.40), weight: .heavy, color: .white)
        }
        guard showBar else { return }
        let barHeight = max(4, rect.height * 0.10)
        let track = CGRect(x: rect.minX, y: rect.maxY - barHeight, width: rect.width, height: barHeight)
        UIColor.white.withAlphaComponent(0.10).setFill()
        UIBezierPath(roundedRect: track, cornerRadius: barHeight / 2).fill()
        let ratio = min(1, max(0, readout.gForce / readout.thresholds.gFullScale))
        if ratio > 0.005 {
            let color = danger ? TelemetryAccent.danger.color : TelemetryAccent.normal.color
            color.setFill()
            UIBezierPath(roundedRect: CGRect(x: track.minX, y: track.minY,
                                             width: track.width * CGFloat(ratio), height: barHeight),
                         cornerRadius: barHeight / 2).fill()
        }
        UIColor.white.withAlphaComponent(0.30).setFill()
        UIBezierPath(rect: CGRect(x: track.midX - 0.5, y: track.minY,
                                  width: 1, height: barHeight)).fill()
    }

    private static func drawBattery(config: TelemetryPanelConfig, readout: TelemetryReadout,
                                    accent: TelemetryAccent, in rect: CGRect, context: CGContext) {
        let showsSoc = config.shows(.soc)
        let showsVoltage = config.shows(.voltage)
        let showsCurrent = config.shows(.current)
        let metaRows = (showsVoltage ? 1 : 0) + (showsCurrent ? 1 : 0)
        let metaHeight = CGFloat(metaRows) * max(8, rect.height * 0.16)
        let mainHeight = max(10, rect.height - metaHeight)

        if showsSoc {
            let iconWidth = min(rect.width * 0.34, mainHeight * 1.35)
            let iconHeight = min(mainHeight * 0.62, iconWidth * 0.52)
            let iconRect = CGRect(x: rect.minX, y: rect.minY + (mainHeight - iconHeight) / 2,
                                  width: iconWidth, height: iconHeight)
            let outline = UIBezierPath(roundedRect: iconRect, cornerRadius: iconHeight * 0.16)
            accent.color.setStroke(); outline.lineWidth = max(1.2, iconHeight * 0.09); outline.stroke()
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
            drawText(readout.socText,
                     in: CGRect(x: rect.minX + iconWidth + rect.width * 0.05, y: rect.minY,
                                width: rect.width - iconWidth - rect.width * 0.05, height: mainHeight),
                     size: max(12, mainHeight * 0.62), weight: .heavy, color: accent.color)
            drawText("%",
                     in: CGRect(x: rect.maxX - rect.width * 0.12, y: rect.minY + mainHeight * 0.30,
                                width: rect.width * 0.12, height: mainHeight * 0.42),
                     size: max(7, mainHeight * 0.20), weight: .semibold, color: muted,
                     alignment: .right)
        }

        var meta: [String] = []
        if showsVoltage {
            meta.append("电压 \(readout.voltage.map { String(format: "%.1f", $0) } ?? "—") V")
        }
        if showsCurrent {
            meta.append("电流 \(readout.current.map { String(format: "%.1f", $0) } ?? "—") A")
        }
        if !meta.isEmpty {
            drawText(meta.joined(separator: "   "),
                     in: CGRect(x: rect.minX, y: rect.maxY - metaHeight, width: rect.width, height: metaHeight),
                     size: max(7, rect.height * 0.12), weight: .medium,
                     color: UIColor.white.withAlphaComponent(0.72))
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
}

// MARK: - 浏览器数据

extension TelemetryReadout {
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
                    "showSpeed": config.shows(.speedCurrent),
                    "showPeak": config.shows(.speedPeak),
                    "showGear": config.shows(.gear),
                    "ratio": speedRatio,
                    "danger": speedBarDanger
                ]) { _, new in new }
            case .lean:
                panelData.merge([
                    "value": signedLeanText, "direction": leanDirectionText,
                    "position": leanPosition,
                    "showAngle": config.shows(.leanAngle),
                    "showDirection": config.shows(.leanDirection),
                    "showScale": config.shows(.leanScale)
                ]) { _, new in new }
            case .gravity:
                panelData.merge([
                    "g": String(format: "%.2f g", max(0, gForce)),
                    "gRatio": min(1, max(0, gForce) / thresholds.gFullScale),
                    "danger": gForce > thresholds.gWarning,
                    "showG": config.shows(.combinedG),
                    "showBars": config.shows(.gBars)
                ]) { _, new in new }
            case .battery:
                panelData.merge([
                    "soc": socText, "socRatio": socRatio,
                    "voltage": voltage.map { String(format: "%.1f", $0) } ?? "—",
                    "current": current.map { String(format: "%.1f", $0) } ?? "—",
                    "showSoc": config.shows(.soc),
                    "showVoltage": config.shows(.voltage),
                    "showCurrent": config.shows(.current)
                ]) { _, new in new }
            }
            return panelData
        }
    }
}
