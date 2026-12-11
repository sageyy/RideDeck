import UIKit

/// 告警阈值集中在这里，后续设置面板可直接读取/修改，不影响采样与存档。
struct TelemetryThresholds {
    var leanWarn: Double = 30
    var leanDanger: Double = 42
    /// 倾角刻度半程，默认 ±45°；可在布局设置里调整。
    var leanScale: Double = 45
    var socWarn: Int = 30
    var socDanger: Int = 15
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
    func gravityDial(_ config: TelemetryPanelConfig, exampleIfMissing: Bool = false) -> GravityDialReading {
        let example = exampleIfMissing && lateralG == nil && longitudinalG == nil
        return GravityDialReading(lateral: example ? -0.24 : lateralG,
                                  longitudinal: example ? 0.36 : longitudinalG,
                                  showsLateral: config.shows(.lateralG), showsLongitudinal: config.shows(.longitudinalG))
    }

    var peakLabel: String { CarWithinLanguage.isEnglish ? "Peak" : "最高" }
    var gearLabel: String { CarWithinLanguage.isEnglish ? "Gear" : "档位" }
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

    /// The editor scales a cached bitmap during gestures. Only re-rasterize an individual
    /// tile when a displayed value, its settings or its final pixel size changes.
    func previewKey(for panel: TelemetryPanel, config: TelemetryPanelConfig, gravity: GravityDialReading? = nil) -> String {
        switch panel {
        case .speed:
            return "\(speedText)|\(peakText)|\(speedUnit)|\(Int((speedRatio * 200).rounded()))|\(speedBarDanger)"
        case .lean:
            return "\(signedLeanText)|\(leanDirectionText)|\(leanAccent)|\(Int((leanPosition * 400).rounded()))|\(thresholds.leanScale)"
        case .battery:
            return "\(socText)|\(voltage.map { String(format: "%.1f", $0) } ?? "—")|\(current.map { String(format: "%.1f", $0) } ?? "—")"
        case .gravity:
            let dial = gravity ?? gravityDial(config)
            return "\(dial.top ?? "")|\(dial.bottom ?? "")|\(dial.left ?? "")|\(dial.right ?? "")|\(dial.isWarning)"
        }
    }

    /// The animated dot is a separate layer. Its movement alone does not invalidate the dial bitmap.
    func panelsBitmapKey(layout: TelemetryLayout, gravity: GravityDialReading?) -> String {
        TelemetryPanel.renderingOrder.compactMap { panel in
            let config = layout.config(panel)
            return config.visible ? previewKey(for: panel, config: config, gravity: gravity) : nil
        }.joined(separator: ";")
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
    // #FF646C in both the native and browser dial. The dark edge keeps it legible over map tiles.
    private static let gravityNumberColor = UIColor(red: 1, green: 100.0 / 255, blue: 108.0 / 255, alpha: 1)
    private static let gravityNumberOutline = UIColor.black.withAlphaComponent(0.85)

    static func accent(for panel: TelemetryPanel, readout: TelemetryReadout) -> TelemetryAccent {
        switch panel {
        case .lean: return readout.leanAccent
        case .battery: return readout.batteryAccent
        case .speed, .gravity: return .normal
        }
    }

    static func draw(panel: TelemetryPanel, config: TelemetryPanelConfig, readout: TelemetryReadout,
                     in rect: CGRect, context: CGContext, gravity: GravityDialReading? = nil,
                     displaySpeed: DashboardSpeedArtwork? = nil) {
        guard rect.width > 6, rect.height > 6 else { return }
        UIGraphicsPushContext(context)
        defer { UIGraphicsPopContext() }

        if panel == .gravity {
            drawGravity(in: rect, dial: gravity ?? readout.gravityDial(config),
                        fillOpacity: config.gravityFillOpacity, context: context)
            return
        }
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
            drawSpeed(config: config, readout: readout, in: body, context: context, displaySpeed: displaySpeed)
        case .lean:
            drawLean(config: config, readout: readout, in: body, context: context)
        case .gravity: break // Drawn above without a rectangular card.
        case .battery:
            drawBattery(config: config, readout: readout, accent: tint, in: body, context: context)
        }
    }

    // MARK: - 各面板

    private static func drawSpeed(config: TelemetryPanelConfig, readout: TelemetryReadout,
                                  in rect: CGRect, context: CGContext, displaySpeed: DashboardSpeedArtwork?) {
        let showsValue = config.shows(.speedCurrent)
        let showsPeak = config.shows(.speedPeak)
        let showsGear = config.shows(.gear)
        let barHeight = max(3, rect.height * 0.09)
        let metaHeight = max(8, rect.height * 0.17)
        let metaY = rect.maxY - metaHeight

        if showsValue {
            let valueHeight = max(10, rect.height - metaHeight - barHeight - rect.height * 0.12)
            let valueRect = CGRect(x: rect.minX, y: rect.minY, width: rect.width * 0.74, height: valueHeight)
            let fields = displaySpeed.map {
                SpeedDisplayGauge(units: readout.units, maximumKPH: max(1, readout.thresholds.speedFullScale)).displayFields(for: $0)
            }
            let speedText = fields?.text ?? readout.speedText
            drawText(speedText, in: valueRect, size: max(12, rect.height * 0.56),
                     weight: .heavy, color: TelemetryAccent.normal.color)
            drawText(readout.speedUnit,
                     in: CGRect(x: rect.minX + rect.width * 0.76, y: rect.minY + valueHeight * 0.60,
                                width: rect.width * 0.24, height: valueHeight * 0.34),
                     size: max(6, rect.height * 0.11), weight: .semibold, color: muted)
            let barY = rect.minY + valueHeight + rect.height * 0.06
            let barRect = CGRect(x: rect.minX, y: barY, width: rect.width, height: barHeight)
            context.setFillColor(UIColor.white.withAlphaComponent(0.10).cgColor)
            UIBezierPath(roundedRect: barRect, cornerRadius: barHeight / 2).fill()
            let ratio = fields?.ratio ?? readout.speedRatio
            let fillWidth = max(0, barRect.width * CGFloat(ratio))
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

    /// Static dial artwork. The small dot is a separate cached sprite for cheap motion.
    private static func drawGravity(in rect: CGRect, dial: GravityDialReading, fillOpacity: CGFloat, context: CGContext) {
        let u = min(rect.width, rect.height) / GravityDialReading.logicalSize
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let color = dial.isWarning ? TelemetryAccent.danger.color : TelemetryAccent.normal.color
        let ghost = dial.isWarning ? color : UIColor(red: 160/255, green: 210/255, blue: 225/255, alpha: 1)
        let r = GravityDialReading.rim * u
        func ring(_ radius: CGFloat) -> CGRect {
            CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius)
        }
        context.saveGState()
        defer { context.restoreGState() }
        if fillOpacity > 0 {
            context.setFillColor(UIColor(red: 4/255, green: 16/255, blue: 20/255, alpha: fillOpacity).cgColor)
            context.fillEllipse(in: ring(r))
        }
        context.setLineWidth(1.55 * u)
        context.setStrokeColor(color.withAlphaComponent(dial.isWarning ? 0.60 : 0.28).cgColor)
        context.saveGState()
        context.setShadow(offset: .zero, blur: 7 * u, color: color.withAlphaComponent(0.29).cgColor)
        context.strokeEllipse(in: ring(r))
        context.restoreGState()
        context.setLineWidth(1 * u)
        context.setStrokeColor(ghost.withAlphaComponent(dial.isWarning ? 0.38 : 0.16).cgColor)
        for level in [CGFloat(0.5), CGFloat(0.75)] { context.strokeEllipse(in: ring(r * level)) }

        func cross(_ extent: CGFloat) {
            context.move(to: CGPoint(x: center.x - extent, y: center.y))
            context.addLine(to: CGPoint(x: center.x + extent, y: center.y))
            context.move(to: CGPoint(x: center.x, y: center.y - extent))
            context.addLine(to: CGPoint(x: center.x, y: center.y + extent))
            context.strokePath()
        }
        let tick = 6 * u
        context.setStrokeColor(color.withAlphaComponent(dial.isWarning ? 0.46 : 0.16).cgColor)
        cross(r + tick)
        let gap = 3 * u
        let labelEdge = r + tick + gap
        func number(_ text: String?, at point: CGPoint, edge: CGFloat, alignment: NSTextAlignment = .center) {
            guard let text else { return }
            let font = UIFont.monospacedSystemFont(ofSize: 20 * u, weight: .heavy)
            let measured = (text as NSString).size(withAttributes: [.font: font]).width
            let fitted = measured > edge ? font.withSize(font.pointSize * edge / measured) : font
            let left: CGFloat
            switch alignment {
            case .right: left = point.x - edge
            case .left: left = point.x
            default: left = point.x - edge / 2
            }
            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = alignment
            (text as NSString).draw(in: CGRect(x: left, y: point.y - fitted.lineHeight / 2,
                                               width: edge, height: fitted.lineHeight), withAttributes: [
                .font: fitted, .foregroundColor: gravityNumberColor, .paragraphStyle: paragraph,
                .strokeColor: gravityNumberOutline, .strokeWidth: -7,
            ])
        }
        number(dial.top, at: CGPoint(x: center.x, y: center.y - labelEdge - 10 * u), edge: 95 * u)
        number(dial.bottom, at: CGPoint(x: center.x, y: center.y + labelEdge + 10 * u), edge: 95 * u)
        number(dial.left, at: CGPoint(x: center.x - labelEdge, y: center.y), edge: 51 * u, alignment: .right)
        number(dial.right, at: CGPoint(x: center.x + labelEdge, y: center.y), edge: 51 * u, alignment: .left)
    }

    static let gravityMarkerImage: CGImage? = {
        let size = CGSize(width: 80, height: 80)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: size, format: format).image { output in
            let context = output.cgContext
            let center = CGPoint(x: 40, y: 40)
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                         colors: [UIColor.white.withAlphaComponent(0.86).cgColor,
                                                  UIColor.white.withAlphaComponent(0.30).cgColor,
                                                  UIColor.white.withAlphaComponent(0).cgColor] as CFArray,
                                         locations: [0, 0.36, 1]) {
                context.drawRadialGradient(gradient, startCenter: center, startRadius: 0,
                                           endCenter: center, endRadius: 38, options: [])
            }
            context.setFillColor(UIColor.white.cgColor)
            context.fillEllipse(in: CGRect(x: 29, y: 29, width: 22, height: 22))
        }.cgImage
    }()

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
    func browserPanels(layout: TelemetryLayout, gravity: GravityDialReading?) -> [[String: Any]] {
        TelemetryPanel.renderingOrder.map { panel in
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
                if let gravity {
                    panelData.merge([
                        "gTop": gravity.top ?? "", "gBottom": gravity.bottom ?? "",
                        "gLeft": gravity.left ?? "", "gRight": gravity.right ?? "",
                        "gFill": Double(config.gravityFillOpacity), "gLimit": gravity.isWarning
                    ]) { _, new in new }
                    if let position = gravity.position {
                        panelData["gX"] = Double(position.x)
                        panelData["gY"] = Double(position.y)
                    }
                }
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
