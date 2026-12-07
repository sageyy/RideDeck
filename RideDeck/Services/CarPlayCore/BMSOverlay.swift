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

/// 遥测面板：复用已有骑行快照与 ANT BMS 读数，按车辆布局生成缓存位图。
/// 不启动新传感器，不改变分辨率、帧率或“按车辆自动识别”的输出决策。
struct LargeReadout {
    let readout: TelemetryReadout
    let layout: TelemetryLayout

    var browserMessage: [String: Any] {
        ["type": "readout", "panels": readout.browserPanels(layout: layout)]
    }
}

enum LargeReadoutOverlay {
    private static let cacheLock = NSLock()
    private static var cachedKey = ""
    private static var cachedImage: CGImage?

    static func current() -> LargeReadout {
        let vehicleID = VehicleStore.shared.selectedVehicle.id
        let layout = TelemetryLayoutStore.shared.layout(for: vehicleID)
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
        return LargeReadout(readout: readout, layout: layout)
    }

    static func ciImage(in bounds: CGRect) -> CIImage? {
        guard bounds.width > 8, bounds.height > 8 else { return nil }
        let model = current()
        guard model.layout.hasVisiblePanel else { return nil }
        // 布局按归一化坐标绘制；位图最长限制在约 200 万像素，避免 4K 画布缓存过大。
        let maximumPixels: CGFloat = 2_000_000
        let totalPixels = bounds.width * bounds.height
        let renderScale = totalPixels > maximumPixels ? sqrt(maximumPixels / totalPixels) : 1
        let size = CGSize(width: max(8, (bounds.width * renderScale).rounded()),
                          height: max(8, (bounds.height * renderScale).rounded()))
        let key = "\(Int(size.width))x\(Int(size.height))|"
            + "\(TelemetryLayoutStore.shared.generation)|\(model.readout.cacheKey)"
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
        format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).image { output in
            for panel in TelemetryPanel.allCases {
                let config = model.layout.config(panel)
                guard config.visible else { continue }
                TelemetryPanelRenderer.draw(panel: panel, config: config, readout: model.readout,
                                            in: config.frame.rect(in: size), context: output.cgContext)
            }
        }.cgImage
    }
}
