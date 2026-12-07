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

/// “大字仪表读数”：复用已有骑行快照与 ANT BMS 读数，生成小尺寸缓存位图后叠加到画面。
/// 不启动新传感器，不改变分辨率、帧率或“按车辆自动识别”的输出决策。
struct LargeReadout {
    let speed: String
    let speedUnit: String
    let lean: String
    let gravity: String
    let battery: String

    var cacheKey: String { "\(speed)|\(speedUnit)|\(lean)|\(gravity)|\(battery)" }

    var browserMessage: [String: Any] {
        ["type": "readout", "speed": speed, "speedUnit": speedUnit,
         "lean": lean, "gravity": gravity, "battery": battery]
    }
}

enum LargeReadoutOverlay {
    private static let canvas = CGSize(width: 720, height: 180)
    private static let cacheLock = NSLock()
    private static var cachedKey = ""
    private static var cachedImage: CGImage?

    static func current() -> LargeReadout {
        let units = SettingsStore.shared.unitSystem
        let snapshot = RideRecorder.shared.displaySnapshot
        let battery = CarPlayService.shared.bms.freshReading?.stateOfCharge
        return LargeReadout(
            speed: units.formattedSpeed(max(0, snapshot.speed), digits: 0),
            speedUnit: units.speedUnit,
            lean: "\(Int(snapshot.lean.rounded()))°",
            gravity: String(format: "%.2f", max(0, snapshot.gForce)),
            battery: battery.map { "\($0)%" } ?? "—"
        )
    }

    static func ciImage(in bounds: CGRect) -> CIImage? {
        guard bounds.width > 0, bounds.height > 0 else { return nil }
        let readout = current()
        guard let image = cachedImage(for: readout) else { return nil }
        let source = CIImage(cgImage: image)
        let scale = min(bounds.width / source.extent.width, bounds.height * 0.34 / source.extent.height)
        let scaled = source.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let x = bounds.midX - scaled.extent.width / 2
        let y = bounds.minY + max(6, bounds.height * 0.02)
        return scaled.transformed(by: CGAffineTransform(translationX: x, y: y))
    }

    private static func cachedImage(for readout: LargeReadout) -> CGImage? {
        let key = readout.cacheKey
        cacheLock.lock()
        if key == cachedKey, let cachedImage {
            cacheLock.unlock()
            return cachedImage
        }
        cacheLock.unlock()
        let rendered: CGImage?
        if Thread.isMainThread {
            rendered = render(readout)
        } else {
            var image: CGImage?
            DispatchQueue.main.sync { image = render(readout) }
            rendered = image
        }
        cacheLock.lock()
        cachedKey = key
        cachedImage = rendered
        cacheLock.unlock()
        return rendered
    }

    private static func render(_ readout: LargeReadout) -> CGImage? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        return UIGraphicsImageRenderer(size: canvas, format: format).image { _ in
            UIColor.black.withAlphaComponent(0.68).setFill()
            UIBezierPath(roundedRect: CGRect(origin: .zero, size: canvas), cornerRadius: 24).fill()
            UIColor.white.withAlphaComponent(0.24).setStroke()
            UIBezierPath(roundedRect: CGRect(x: 1, y: 1, width: canvas.width - 2, height: canvas.height - 2),
                         cornerRadius: 24).stroke()

            let cells: [(title: String, value: String, unit: String, width: CGFloat, size: CGFloat)] = [
                ("速度", readout.speed, readout.speedUnit, 300, 112),
                ("倾角", readout.lean, "", 140, 64),
                ("G 值", readout.gravity, "", 140, 64),
                ("电量", readout.battery, "", 140, 64)
            ]
            var x: CGFloat = 16
            for cell in cells {
                draw(cell.title, at: CGPoint(x: x + 8, y: 12), width: cell.width - 16,
                     size: 22, weight: .semibold, color: UIColor.white.withAlphaComponent(0.72))
                draw(cell.value, at: CGPoint(x: x + 8, y: 44), width: cell.width - 16,
                     size: cell.size, weight: .heavy, color: .white)
                if !cell.unit.isEmpty {
                    draw(cell.unit, at: CGPoint(x: x + 8, y: 150), width: cell.width - 16,
                         size: 24, weight: .semibold, color: UIColor.white.withAlphaComponent(0.72))
                }
                x += cell.width
            }
        }.cgImage
    }

    private static func draw(_ text: String, at point: CGPoint, width: CGFloat, size: CGFloat,
                             weight: UIFont.Weight, color: UIColor) {
        let font = UIFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
        let natural = (text as NSString).size(withAttributes: [.font: font]).width
        let fitted = natural > width ? font.withSize(size * width / natural) : font
        (text as NSString).draw(at: point, withAttributes: [.font: fitted, .foregroundColor: color])
    }
}
