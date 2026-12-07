import CoreImage
import UIKit

/// Renders a small, noninteractive telemetry panel once per changed text. The
/// same bitmap is shown locally and composited into Ninebot's encoded video.
final class BMSOverlayPresenter {
    private let imageView = UIImageView()
    private var cachedText: String?
    private var cachedImage: CGImage?
    private var cachedConfiguration: ANTBMSCardConfiguration?
    private var constraints: [NSLayoutConstraint] = []
    var onImage: ((CGImage?, ANTBMSCardConfiguration) -> Void)?

    func attach(to surface: UIView) {
        imageView.isUserInteractionEnabled = false
        imageView.isAccessibilityElement = true
        imageView.accessibilityLabel = "电池实时信息"
        imageView.contentMode = .scaleAspectFit
        imageView.translatesAutoresizingMaskIntoConstraints = false
        imageView.isHidden = true
        surface.addSubview(imageView)
        cachedConfiguration = nil // Layout must be rebuilt even if telemetry arrived before attachment.
    }

    func update(enabled: Bool, reading: ANTBMSReading?, status: String,
                configuration: ANTBMSCardConfiguration) {
        guard enabled else {
            let wasVisible = !imageView.isHidden
            imageView.isHidden = true
            cachedText = nil; cachedImage = nil; cachedConfiguration = nil
            if wasVisible { onImage?(nil, configuration) }
            return
        }
        let text: String
        if let reading {
            text = configuration.lines(for: reading).joined(separator: "\n")
        } else {
            text = "ANT BMS · 无实时数据\n" + (status.contains("过期") || status.contains("断开") || status.contains("重连")
                ? "连接失联，等待恢复" : "等待电池数据")
        }
        let previousLineCount = cachedText?.components(separatedBy: "\n").count
        let lineCount = min(2, text.components(separatedBy: "\n").count)
        let changed = text != cachedText || cachedConfiguration != configuration || imageView.isHidden
        let needsLayout = previousLineCount != lineCount || cachedConfiguration != configuration
        if text != cachedText || cachedConfiguration?.background != configuration.background {
            cachedImage = Self.render(text, alarm: reading?.hasAlarm == true, background: configuration.background)
            imageView.image = cachedImage.map { UIImage(cgImage: $0) }
            imageView.accessibilityValue = text.replacingOccurrences(of: "\n", with: "，")
        }
        cachedText = text; cachedConfiguration = configuration
        imageView.isHidden = false
        if let surface = imageView.superview, needsLayout {
            layout(on: surface, configuration: configuration, lineCount: lineCount)
        }
        if changed { onImage?(cachedImage, configuration) }
    }

    /// Used by settings only. A sample reading must never enter the live overlay.
    static func preview(_ reading: ANTBMSReading, configuration: ANTBMSCardConfiguration) -> CGImage? {
        render(configuration.lines(for: reading).joined(separator: "\n"),
               alarm: reading.hasAlarm, background: configuration.background)
    }

    private func layout(on surface: UIView, configuration: ANTBMSCardConfiguration, lineCount: Int) {
        NSLayoutConstraint.deactivate(constraints)
        constraints = [
            configuration.position.isAtRight
                ? imageView.trailingAnchor.constraint(equalTo: surface.trailingAnchor, constant: -6)
                : imageView.leadingAnchor.constraint(equalTo: surface.leadingAnchor, constant: 6),
            imageView.widthAnchor.constraint(equalTo: surface.widthAnchor, multiplier: CGFloat(configuration.size.widthFraction)),
            imageView.heightAnchor.constraint(equalTo: imageView.widthAnchor,
                multiplier: CGFloat(lineCount == 1 ? 72 : 122) / 640),
            configuration.position.isAtTop
                ? imageView.topAnchor.constraint(equalTo: surface.topAnchor, constant: 6)
                : imageView.bottomAnchor.constraint(equalTo: surface.bottomAnchor, constant: -6)
        ]
        NSLayoutConstraint.activate(constraints)
    }

    private static func render(_ text: String, alarm: Bool, background: ANTBMSCardConfiguration.Background) -> CGImage? {
        let lineCount = min(2, text.components(separatedBy: "\n").count)
        let size = CGSize(width: 640, height: lineCount == 1 ? 72 : 122)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            UIColor.black.withAlphaComponent(background.opacity).setFill()
            UIBezierPath(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 16).fill()
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineBreakMode = .byTruncatingTail
            let color: UIColor = alarm ? .systemOrange : .white
            for (index, line) in text.components(separatedBy: "\n").prefix(2).enumerated() {
                let baseFont = UIFont.monospacedDigitSystemFont(ofSize: 36, weight: .semibold)
                let width = (line as NSString).size(withAttributes: [.font: baseFont]).width
                let font = UIFont.monospacedDigitSystemFont(ofSize: min(36, max(18, 36 * 604 / max(1, width))), weight: .semibold)
                (line as NSString).draw(in: CGRect(x: 18, y: CGFloat(12 + index * 50), width: 604, height: 48), withAttributes: [
                    .font: font, .foregroundColor: color, .paragraphStyle: paragraph
                ])
            }
        }.cgImage
    }
}

/// 遥测面板与虚拟仪表：复用已有骑行快照与 ANT BMS 读数，按车辆布局生成缓存位图。
/// 不启动新传感器，不改变分辨率、帧率或“按车辆自动识别”的输出决策。
struct LargeReadout {
    let readout: TelemetryReadout
    let layout: TelemetryLayout
    let mode: TelemetryDisplayMode
    let skin: DashboardSkin

    var browserMessage: [String: Any] {
        switch mode {
        case .dashboard:
            return readout.browserDashboard(skin: skin)
        case .panels:
            return ["type": "readout", "panels": readout.browserPanels(layout: layout)]
        case .off:
            return ["type": "readout", "panels": []]
        }
    }
}

enum LargeReadoutOverlay {
    private static let cacheLock = NSLock()
    private static var cachedKey = ""
    private static var cachedImage: CGImage?

    static func current() -> LargeReadout {
        let vehicle = VehicleStore.shared.selectedVehicle
        let vehicleID = vehicle.id
        let layout = TelemetryLayoutStore.shared.layout(for: vehicleID)
        let settings = VehicleOutputSettings(vehicle: vehicle)
        let snapshot = RideRecorder.shared.displaySnapshot
        let reading = CarPlayService.shared.bms.freshReading
        var thresholds = TelemetryThresholds.standard
        thresholds.leanScale = layout.leanScale
        thresholds.speedFullScale = layout.speedFullScaleKPH
        let readout = TelemetryReadout(
            speed: max(0, snapshot.speed),
            peakSpeed: max(0, snapshot.maxSpeed),
            lean: snapshot.lean,
            signedLean: snapshot.hasSignedLean ? snapshot.signedLean : nil,
            gForce: max(0, snapshot.gForce),
            lateralG: snapshot.hasDirectionalG ? snapshot.lateralG : nil,
            longitudinalG: snapshot.hasDirectionalG ? snapshot.longitudinalG : nil,
            soc: reading?.stateOfCharge,
            voltage: reading?.voltage,
            current: reading?.current,
            units: SettingsStore.shared.unitSystem,
            thresholds: thresholds
        )
        return LargeReadout(readout: readout, layout: layout,
                            mode: settings.telemetryDisplayMode, skin: settings.dashboardSkin)
    }

    static func ciImage(in bounds: CGRect) -> CIImage? {
        guard bounds.width > 8, bounds.height > 8 else { return nil }
        let model = current()
        guard model.mode != .off else { return nil }
        guard model.mode == .dashboard || model.layout.hasVisiblePanel else { return nil }
        // 布局按归一化坐标绘制；位图最长限制在约 200 万像素，避免 4K 画布缓存过大。
        let maximumPixels: CGFloat = 2_000_000
        let totalPixels = bounds.width * bounds.height
        let renderScale = totalPixels > maximumPixels ? sqrt(maximumPixels / totalPixels) : 1
        let size = CGSize(width: max(8, (bounds.width * renderScale).rounded()),
                          height: max(8, (bounds.height * renderScale).rounded()))
        let key = "\(Int(size.width))x\(Int(size.height))|"
            + "\(TelemetryLayoutStore.shared.generation)|\(model.mode.rawValue)|"
            + "\(model.skin.rawValue)|\(model.readout.cacheKey)"
        guard let image = cachedImage(for: key, model: model, size: size) else { return nil }
        let scale = bounds.width / size.width
        return CIImage(cgImage: image)
            .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            .transformed(by: CGAffineTransform(translationX: bounds.minX, y: bounds.minY))
    }

    private static func cachedImage(for key: String, model: LargeReadout, size: CGSize) -> CGImage? {
        cacheLock.lock()
        if key == cachedKey, let cachedImage {
            cacheLock.unlock()
            return cachedImage
        }
        cacheLock.unlock()
        let rendered: CGImage?
        if Thread.isMainThread {
            rendered = render(model, size: size)
        } else {
            var image: CGImage?
            DispatchQueue.main.sync { image = render(model, size: size) }
            rendered = image
        }
        cacheLock.lock()
        cachedKey = key
        cachedImage = rendered
        cacheLock.unlock()
        return rendered
    }

    private static func render(_ model: LargeReadout, size: CGSize) -> CGImage? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = model.mode == .dashboard
        return UIGraphicsImageRenderer(size: size, format: format).image { output in
            let canvas = CGRect(origin: .zero, size: size)
            switch model.mode {
            case .dashboard:
                DashboardSkinRenderer.draw(skin: model.skin, readout: model.readout,
                                           in: canvas, context: output.cgContext)
            case .panels:
                for panel in TelemetryPanel.allCases {
                    let config = model.layout.config(panel)
                    guard config.visible else { continue }
                    TelemetryPanelRenderer.draw(panel: panel, config: config, readout: model.readout,
                                                in: config.frame.rect(in: size), context: output.cgContext)
                }
            case .off:
                break
            }
        }.cgImage
    }
}

/// 虚拟仪表：全屏自绘皮肤，盖住地图重画；只读已有读数与 BMS 数据，不新建采集任务。
enum DashboardSkinRenderer {
    static func draw(skin: DashboardSkin, readout: TelemetryReadout,
                     in rect: CGRect, context: CGContext) {
        guard rect.width > 8, rect.height > 8 else { return }
        UIGraphicsPushContext(context)
        defer { UIGraphicsPopContext() }
        switch skin {
        case .neon: drawNeon(readout, in: rect, context: context)
        case .race: drawRace(readout, in: rect, context: context)
        case .minimal: drawMinimal(readout, in: rect, context: context)
        case .track: drawTrack(readout, in: rect, context: context)
        }
    }

    static func image(skin: DashboardSkin, readout: TelemetryReadout, size: CGSize) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { output in
            draw(skin: skin, readout: readout, in: CGRect(origin: .zero, size: size),
                 context: output.cgContext)
        }
    }

    /// 设置页皮肤卡片预览：示例读数固定，不读取实时骑行状态；同一尺寸与单位复用位图。
    static func previewImage(skin: DashboardSkin, size: CGSize, units: RideUnitSystem) -> UIImage {
        let key = "\(skin.rawValue)|\(units.rawValue)|\(Int(size.width))x\(Int(size.height))"
        if let cached = previewCache[key] { return cached }
        let image = image(skin: skin, readout: previewReadout(units: units), size: size)
        if previewCache.count > 16 { previewCache.removeAll() }
        previewCache[key] = image
        return image
    }

    private static var previewCache: [String: UIImage] = [:]

    static func previewReadout(units: RideUnitSystem) -> TelemetryReadout {
        TelemetryReadout(speed: 68, peakSpeed: 92, lean: 12.4, signedLean: 12.4, gForce: 0.12,
                         lateralG: 0.12, longitudinalG: 0.04, soc: 78, voltage: 48.2, current: 5.1,
                         units: units, thresholds: .standard)
    }

    // MARK: 皮肤

    private static func drawNeon(_ readout: TelemetryReadout, in rect: CGRect, context: CGContext) {
        let accent = UIColor(red: 0.13, green: 0.83, blue: 0.93, alpha: 1)
        fill(UIColor(red: 0.016, green: 0.027, blue: 0.043, alpha: 1), in: rect)
        glow(center: CGPoint(x: rect.midX, y: rect.midY * 0.96), radius: rect.height * 0.72,
             color: accent, alpha: 0.18, context: context)
        speedBlock(readout, in: rect, accent: accent, text: UIColor(white: 0.97, alpha: 1),
                   dim: UIColor(red: 0.52, green: 0.68, blue: 0.73, alpha: 1),
                   glowColor: accent, barFill: accent)
    }

    private static func drawTrack(_ readout: TelemetryReadout, in rect: CGRect, context: CGContext) {
        let accent = UIColor(red: 0.96, green: 0.62, blue: 0.09, alpha: 1)
        fill(UIColor(red: 0.043, green: 0.024, blue: 0.012, alpha: 1), in: rect)
        glow(center: CGPoint(x: rect.midX, y: rect.midY * 0.96), radius: rect.height * 0.66,
             color: accent, alpha: 0.20, context: context)
        speedBlock(readout, in: rect, accent: accent, text: UIColor(red: 1, green: 0.96, blue: 0.90, alpha: 1),
                   dim: UIColor(red: 0.72, green: 0.58, blue: 0.38, alpha: 1),
                   glowColor: accent, barFill: accent)
    }

    private static func drawMinimal(_ readout: TelemetryReadout, in rect: CGRect, context: CGContext) {
        let accent = UIColor(red: 0.07, green: 0.09, blue: 0.13, alpha: 1)
        fill(UIColor(red: 0.95, green: 0.96, blue: 0.98, alpha: 1), in: rect)
        speedBlock(readout, in: rect, accent: accent, text: accent,
                   dim: UIColor(red: 0.42, green: 0.45, blue: 0.50, alpha: 1),
                   glowColor: nil,
                   barFill: accent,
                   barTrack: UIColor(red: 0.07, green: 0.09, blue: 0.13, alpha: 0.12))
    }

    private static func drawRace(_ readout: TelemetryReadout, in rect: CGRect, context: CGContext) {
        let accent = UIColor(red: 0.94, green: 0.27, blue: 0.27, alpha: 1)
        fill(UIColor(red: 0.043, green: 0.02, blue: 0.025, alpha: 1), in: rect)
        glow(center: CGPoint(x: rect.midX, y: rect.height * 0.52), radius: rect.height * 0.62,
             color: accent, alpha: 0.20, context: context)
        let center = CGPoint(x: rect.midX, y: rect.height * 0.55)
        let radius = min(rect.height * 0.34, rect.width * 0.29)
        gauge(center: center, radius: radius, ratio: readout.speedRatio,
              track: UIColor.white.withAlphaComponent(0.12), accent: accent, context: context)
        text(readout.speedText,
             in: CGRect(x: center.x - radius * 0.9, y: center.y - radius * 0.26,
                        width: radius * 1.8, height: radius * 0.52),
             size: radius * 0.48, weight: .heavy, color: UIColor(white: 0.98, alpha: 1))
        text(readout.speedUnit,
             in: CGRect(x: center.x - radius * 0.9, y: center.y + radius * 0.22,
                        width: radius * 1.8, height: radius * 0.20),
             size: max(7, radius * 0.16), weight: .semibold,
             color: UIColor(red: 0.79, green: 0.62, blue: 0.62, alpha: 1))
        text("\(readout.peakLabel) \(readout.peakText) \(readout.speedUnit)",
             in: CGRect(x: rect.midX - rect.width * 0.2, y: rect.height * 0.08,
                        width: rect.width * 0.4, height: rect.height * 0.07),
             size: max(7, rect.height * 0.032), weight: .medium,
             color: UIColor(red: 0.79, green: 0.62, blue: 0.62, alpha: 1))
        statRow(readout, in: rect, accent: accent,
                valueColor: UIColor(red: 0.95, green: 0.90, blue: 0.90, alpha: 1),
                labelColor: UIColor(red: 0.66, green: 0.47, blue: 0.47, alpha: 1),
                top: rect.height * 0.86)
    }

    // MARK: 公共绘制

    private static func speedBlock(_ readout: TelemetryReadout, in rect: CGRect,
                                   accent: UIColor, text textColor: UIColor, dim: UIColor,
                                   glowColor: UIColor?, barFill: UIColor,
                                   barTrack: UIColor? = nil) {
        let speedSize = min(rect.height * 0.40, rect.width * 0.30)
        let digits = CGRect(x: rect.minX + rect.width * 0.04, y: rect.height * 0.14,
                            width: rect.width * 0.92, height: rect.height * 0.40)
        text(readout.speedText, in: digits, size: speedSize, weight: .heavy,
             color: textColor, glow: glowColor)
        text(readout.speedUnit,
             in: CGRect(x: rect.midX - rect.width * 0.2, y: rect.height * 0.55,
                        width: rect.width * 0.4, height: rect.height * 0.07),
             size: max(8, rect.height * 0.035), weight: .semibold, color: dim)

        let barRect = CGRect(x: rect.width * 0.16, y: rect.height * 0.64,
                             width: rect.width * 0.68, height: max(3, rect.height * 0.018))
        bar(in: barRect, ratio: readout.speedRatio,
            track: barTrack ?? UIColor.white.withAlphaComponent(0.12),
            fill: readout.speedBarDanger ? TelemetryAccent.danger.color : barFill,
            height: barRect.height)
        statRow(readout, in: rect, accent: accent,
                valueColor: textColor, labelColor: dim, top: rect.height * 0.76)
    }

    private static func statRow(_ readout: TelemetryReadout, in rect: CGRect,
                                accent: UIColor, valueColor: UIColor, labelColor: UIColor,
                                top: CGFloat) {
        let height = min(rect.height * 0.16, rect.height - top - rect.height * 0.02)
        guard height > 6 else { return }
        let columns: [(String, String)] = [
            (CWL("倾角"), readout.signedLeanText),
            (CWL("横向 G"), readout.lateralText),
            (CWL("电量"), readout.soc.map { "\($0)%" } ?? "—")
        ]
        let width = rect.width / 3
        for (index, column) in columns.enumerated() {
            let frame = CGRect(x: rect.minX + width * CGFloat(index), y: top,
                               width: width, height: height)
            text(column.0, in: CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: height * 0.42),
                 size: max(6, height * 0.32), weight: .medium, color: labelColor)
            text(column.1, in: CGRect(x: frame.minX, y: frame.midY, width: frame.width, height: height * 0.55),
                 size: max(8, height * 0.52), weight: .bold, color: valueColor)
        }
    }

    private static func gauge(center: CGPoint, radius: CGFloat, ratio: Double,
                              track: UIColor, accent: UIColor, context: CGContext) {
        let start = CGFloat.pi * 0.75
        let sweep = CGFloat.pi * 1.5
        let clamped = CGFloat(min(1, max(0, ratio)))
        let lineWidth = max(4, radius * 0.11)

        let base = UIBezierPath(arcCenter: center, radius: radius, startAngle: start,
                                endAngle: start + sweep, clockwise: true)
        track.setStroke(); base.lineWidth = lineWidth; base.lineCapStyle = .round; base.stroke()

        if clamped > 0.004 {
            let progress = UIBezierPath(arcCenter: center, radius: radius, startAngle: start,
                                        endAngle: start + sweep * clamped, clockwise: true)
            context.saveGState()
            context.setShadow(offset: .zero, blur: radius * 0.16, color: accent.withAlphaComponent(0.85).cgColor)
            accent.setStroke(); progress.lineWidth = lineWidth; progress.lineCapStyle = .round; progress.stroke()
            context.restoreGState()
        }

        for index in 0...10 {
            let angle = start + sweep * CGFloat(index) / 10
            let outer = CGPoint(x: center.x + cos(angle) * (radius + lineWidth * 0.9),
                                y: center.y + sin(angle) * (radius + lineWidth * 0.9))
            let inner = CGPoint(x: center.x + cos(angle) * (radius + lineWidth * 0.2),
                                y: center.y + sin(angle) * (radius + lineWidth * 0.2))
            let tick = UIBezierPath()
            tick.move(to: inner); tick.addLine(to: outer)
            UIColor.white.withAlphaComponent(index % 5 == 0 ? 0.55 : 0.25).setStroke()
            tick.lineWidth = max(1, lineWidth * 0.16); tick.lineCapStyle = .round; tick.stroke()
        }

    }

    private static func bar(in rect: CGRect, ratio: Double, track: UIColor, fill: UIColor, height: CGFloat) {
        track.setFill()
        UIBezierPath(roundedRect: CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: height),
                     cornerRadius: height / 2).fill()
        let width = rect.width * CGFloat(min(1, max(0, ratio)))
        guard width > 0.5 else { return }
        fill.setFill()
        UIBezierPath(roundedRect: CGRect(x: rect.minX, y: rect.minY, width: width, height: height),
                     cornerRadius: height / 2).fill()
    }

    private static func fill(_ color: UIColor, in rect: CGRect) {
        color.setFill()
        UIBezierPath(rect: rect).fill()
    }

    private static func glow(center: CGPoint, radius: CGFloat, color: UIColor,
                             alpha: CGFloat, context: CGContext) {
        guard radius > 1 else { return }
        let colors = [color.withAlphaComponent(alpha).cgColor,
                      color.withAlphaComponent(0).cgColor] as CFArray
        guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                        colors: colors, locations: [0, 1]) else { return }
        context.saveGState()
        context.drawRadialGradient(gradient, startCenter: center, startRadius: 0,
                                   endCenter: center, endRadius: radius, options: [])
        context.restoreGState()
    }

    private static func text(_ string: String, in rect: CGRect, size: CGFloat, weight: UIFont.Weight,
                             color: UIColor, alignment: NSTextAlignment = .center,
                             glow: UIColor? = nil) {
        guard rect.width > 1, rect.height > 1, !string.isEmpty else { return }
        let minimum = max(6, min(rect.height, rect.width) * 0.08)
        let base = UIFont.monospacedDigitSystemFont(ofSize: max(minimum, size), weight: weight)
        let measured = (string as NSString).size(withAttributes: [.font: base]).width
        let font = measured > rect.width ? base.withSize(max(minimum, size * rect.width / measured)) : base
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = alignment
        paragraph.lineBreakMode = .byTruncatingTail
        let drawRect = CGRect(x: rect.minX, y: rect.midY - font.lineHeight / 2,
                              width: rect.width, height: font.lineHeight)
        let context = UIGraphicsGetCurrentContext()
        if let glow {
            context?.saveGState()
            context?.setShadow(offset: .zero, blur: max(4, size * 0.09),
                               color: glow.withAlphaComponent(0.9).cgColor)
        }
        (string as NSString).draw(in: drawRect, withAttributes: [
            .font: font, .foregroundColor: color, .paragraphStyle: paragraph
        ])
        if glow != nil { context?.restoreGState() }
    }
}
