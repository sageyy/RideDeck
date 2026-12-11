import CoreImage
import CoreText
import Foundation

/// Read-only card for instrument outputs that already composite uncompressed frames.
/// The normal video path uses no extra render pass. During setup, one text bitmap
/// is cached and progress is composited at the existing encoder cadence.
final class LeanCalibrationInstrumentOverlay: @unchecked Sendable {
    static let shared = LeanCalibrationInstrumentOverlay()
    private static let size = CGSize(width: 680, height: 144)
    private static let track = CGRect(x: 40, y: 25, width: 600, height: 8)

    fileprivate struct Label: Equatable {
        let phase: LeanCalibrationPhase
        let text: String
    }

    struct Presentation: Equatable {
        fileprivate let label: Label
        let progress: Double
        let reduceMotion: Bool

        var showsSweep: Bool { label.phase == .left && progress == 0 && !reduceMotion }
    }

    private let lock = NSLock()
    private var presentation: Presentation?
    private var cachedCard: CIImage?

    private init() {}

    var isActive: Bool { lock.withLock { presentation != nil } }

    func update(_ status: LeanCalibrationStatus?, reduceMotion: Bool) {
        let next = status.map {
            Presentation(label: Label(phase: $0.phase, text: $0.projectionText(english: CarWithinLanguage.isEnglish)),
                         progress: $0.progress, reduceMotion: reduceMotion)
        }
        lock.withLock {
            if next?.label != presentation?.label { cachedCard = nil }
            presentation = next
        }
    }

    func snapshot() -> Snapshot? {
        let (presentation, cachedCard) = lock.withLock { (self.presentation, self.cachedCard) }
        guard let presentation else { return nil }
        let card: CIImage
        if let cachedCard {
            card = cachedCard
        } else {
            // Slow-path only on a text/phase change, on the encoder's queue. Do not
            // render text on main or keep a frame-sized cache.
            guard let image = Self.makeCard(for: presentation.label) else { return nil }
            card = CIImage(cgImage: image)
            let stillCurrent = lock.withLock {
                guard self.presentation?.label == presentation.label else { return false }
                self.cachedCard = card
                return true
            }
            guard stillCurrent else { return nil }
        }
        return Snapshot(card: card, presentation: presentation)
    }

    struct Snapshot {
        fileprivate let card: CIImage
        let presentation: Presentation

        func composited(over canvas: CIImage, in bounds: CGRect) -> CIImage {
            let size = LeanCalibrationInstrumentOverlay.size
            let scale = min(bounds.width * 0.88 / size.width, bounds.height * 0.46 / size.height)
            guard scale.isFinite, scale > 0 else { return canvas }
            let origin = CGPoint(x: bounds.midX - size.width * scale / 2, y: bounds.midY - size.height * scale / 2)
            let transform = CGAffineTransform(a: scale, b: 0, c: 0, d: scale, tx: origin.x, ty: origin.y)
            var badge = card.transformed(by: transform)
            var fill = LeanCalibrationInstrumentOverlay.track
            if presentation.showsSweep {
                // One bounded sweep, drawn only while a composed video frame is requested.
                let t = ProcessInfo.processInfo.systemUptime.truncatingRemainder(dividingBy: 3) / 1.5
                fill.origin.x += fill.width * 0.82 * CGFloat(1 - abs(t - 1))
                fill.size.width *= 0.18
            } else {
                fill.size.width *= CGFloat(presentation.progress)
            }
            if fill.width > 0 {
                let highlight = presentation.label.phase == .finished ? CIColor(red: 0.44, green: 0.86, blue: 0.65)
                    : CIColor(red: 1, green: 0.69, blue: 0.50)
                let bar = CIImage(color: highlight).cropped(to: fill.applying(transform))
                badge = bar.composited(over: badge)
            }
            return badge.composited(over: canvas)
        }
    }

    private static func makeCard(for label: Label) -> CGImage? {
        guard let context = CGContext(data: nil, width: Int(size.width), height: Int(size.height),
                                      bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let bezel = CGRect(origin: .zero, size: size).insetBy(dx: 1, dy: 1)
        context.addPath(CGPath(roundedRect: bezel, cornerWidth: 24, cornerHeight: 24, transform: nil))
        context.setFillColor(CGColor(red: 0.07, green: 0.09, blue: 0.14, alpha: 0.94))
        context.setStrokeColor(label.phase == .failed
            ? CGColor(red: 1, green: 0.54, blue: 0.57, alpha: 1)
            : CGColor(red: 1, green: 1, blue: 1, alpha: 0.42))
        context.setLineWidth(2)
        context.drawPath(using: .fillStroke)
        context.addPath(CGPath(roundedRect: track, cornerWidth: 4, cornerHeight: 4, transform: nil))
        context.setFillColor(CGColor(red: 0.29, green: 0.34, blue: 0.41, alpha: 1))
        context.fillPath()

        func makeLine(size: CGFloat) -> CTLine {
            let font = CTFontCreateWithName("PingFangSC-Semibold" as CFString, size, nil)
            let text = NSAttributedString(string: label.text, attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(red: 1, green: 1, blue: 1, alpha: 1)
            ])
            return CTLineCreateWithAttributedString(text as CFAttributedString)
        }
        let line = makeLine(size: 42)
        let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        let fitted = width > track.width ? makeLine(size: 42 * track.width / width) : line
        var ascent: CGFloat = 0, descent: CGFloat = 0
        let fittedWidth = CGFloat(CTLineGetTypographicBounds(fitted, &ascent, &descent, nil))
        context.textPosition = CGPoint(x: (size.width - fittedWidth) / 2, y: 88 - (ascent - descent) / 2)
        CTLineDraw(fitted, context)
        return context.makeImage()
    }
}
