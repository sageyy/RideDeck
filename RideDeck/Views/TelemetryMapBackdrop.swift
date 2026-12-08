import UIKit

/// A schematic for layout editing only. No location, network, MapKit session or second decoder.
final class TelemetryMapBackdrop: UIView {
    var rightHandDrive = false {
        didSet { if rightHandDrive != oldValue { setNeedsDisplay() } }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentMode = .redraw
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func draw(_ rect: CGRect) {
        guard let c = UIGraphicsGetCurrentContext(), bounds.width > 0, bounds.height > 0 else { return }
        // Draw in logical map coordinates with the same scale on both axes, including in portrait.
        let unit = min(bounds.width, bounds.height) / 320
        c.scaleBy(x: unit, y: unit)
        let width = bounds.width / unit, height = bounds.height / unit
        let dockWidth: CGFloat = width >= height * 1.22 ? 34 : 0
        let leading = rightHandDrive ? 0 : dockWidth
        let map = CGRect(x: leading, y: 0, width: width - dockWidth, height: height)
        func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
            UIColor(red: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
                    blue: CGFloat(hex & 255) / 255, alpha: alpha).cgColor
        }
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: map.minX + x * map.width, y: y * map.height)
        }
        func road(_ points: [CGPoint], _ hex: UInt32, width: CGFloat) {
            guard let first = points.first else { return }
            c.beginPath(); c.move(to: first)
            c.addLines(between: points)
            c.setStrokeColor(color(hex)); c.setLineWidth(width); c.strokePath()
        }
        func disk(_ center: CGPoint, _ radius: CGFloat, _ hex: UInt32, _ alpha: CGFloat = 1) {
            c.setFillColor(color(hex, alpha))
            c.fillEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius))
        }
        func plate(_ rect: CGRect, _ radius: CGFloat, _ hex: UInt32) {
            c.setFillColor(color(hex)); c.addPath(UIBezierPath(roundedRect: rect, cornerRadius: radius).cgPath); c.fillPath()
        }

        c.saveGState(); c.clip(to: map)
        c.setFillColor(color(0x17252c)); c.fill(map)
        c.setLineCap(.round); c.setLineJoin(.round)
        c.setFillColor(color(0x203b36))
        c.addLines(between: [point(0.05, 0.09), point(0.27, 0.07), point(0.33, 0.27), point(0.16, 0.32), point(0.07, 0.24)])
        c.closePath(); c.fillPath()
        c.addLines(between: [point(0.59, 0.71), point(0.77, 0.60), point(0.93, 0.80), point(0.90, 1.02), point(0.67, 1.02)])
        c.closePath(); c.fillPath()

        c.move(to: point(0.69, -0.1))
        c.addCurve(to: point(0.83, 0.45), control1: point(0.95, 0.15), control2: point(0.67, 0.28))
        c.addCurve(to: point(1.04, 0.76), control1: point(0.89, 0.57), control2: point(0.87, 0.70))
        c.setStrokeColor(color(0x16394e)); c.setLineWidth(31); c.strokePath()

        let streets: [[CGPoint]] = [
            [point(-0.04, 0.16), point(0.20, 0.21), point(0.40, 0.17), point(0.57, 0.24), point(0.69, 0.20)],
            [point(-0.03, 0.37), point(0.19, 0.33), point(0.43, 0.36), point(0.52, 0.25), point(0.68, 0.29)],
            [point(0.02, 0.63), point(0.25, 0.67), point(0.38, 0.57), point(0.61, 0.56), point(0.76, 0.64)],
            [point(-0.04, 0.77), point(0.27, 0.83), point(0.35, 0.76), point(0.54, 0.77), point(0.65, 0.64)],
            [point(-0.03, 0.93), point(0.19, 0.89), point(0.30, 0.94), point(0.58, 0.89), point(0.69, 0.97)],
            [point(0.14, -0.04), point(0.13, 0.35), point(0.21, 0.46), point(0.18, 0.71), point(0.24, 1.05)],
            [point(0.29, -0.05), point(0.33, 0.17), point(0.30, 0.39), point(0.32, 0.63), point(0.39, 1.05)],
            [point(0.49, -0.04), point(0.45, 0.19), point(0.48, 0.55), point(0.43, 0.77), point(0.47, 1.05)],
            [point(0.60, -0.04), point(0.62, 0.25), point(0.57, 0.48), point(0.65, 0.70), point(0.62, 0.91)],
            [point(0.83, 0.19), point(0.91, 0.31), point(0.91, 0.50), point(1.04, 0.64)],
            [point(0.90, 0.02), point(0.92, 0.27), point(1.04, 0.41)],
        ]
        for line in streets { road(line, 0x364650, width: 2.3) }
        road([point(-0.05, 0.51), point(0.20, 0.46), point(0.41, 0.48), point(0.58, 0.45), point(0.78, 0.49), point(1.03, 0.42)],
             0x5a6770, width: 6)
        road([point(0.72, 1.04), point(0.61, 0.82), point(0.49, 0.72), point(0.43, 0.61), point(0.41, 0.48),
              point(0.48, 0.31), point(0.56, 0.20), point(0.58, -0.06)], 0x647079, width: 6)
        let marker = point(0.49, 0.72)
        let route = [marker, point(0.43, 0.61), point(0.41, 0.48), point(0.58, 0.45), point(0.78, 0.49), point(0.98, 0.43)]
        road(route, 0x112130, width: 10)
        road(route, 0x4b9bff, width: 6)
        disk(marker, 12, 0x3a91ff, 0.3); disk(marker, 7.5, 0xf3f9ff); disk(marker, 5.5, 0x147bf5)
        c.restoreGState()

        c.setLineCap(.round); c.setLineJoin(.round)
        // A map control and an optional dock are non-interactive; neither obscures the sample route.
        let compass = CGPoint(x: rightHandDrive ? map.minX + 22 : map.maxX - 22, y: 22)
        disk(compass, 11, 0x101b23)
        c.setFillColor(color(0xd8e7ee))
        c.addLines(between: [CGPoint(x: compass.x, y: compass.y - 6), CGPoint(x: compass.x + 3, y: compass.y + 4),
                             CGPoint(x: compass.x, y: compass.y + 2), CGPoint(x: compass.x - 3, y: compass.y + 4)])
        c.closePath(); c.fillPath()
        if dockWidth > 0 {
            let dockX = rightHandDrive ? map.maxX : 0
            c.setFillColor(color(0x111920)); c.fill(CGRect(x: dockX, y: 0, width: dockWidth, height: height))
            let center = dockX + dockWidth / 2
            for (index, hex) in [UInt32(0x357eb7), 0x359a69, 0xa94b60].enumerated() {
                let y = height / 2 - 34 + CGFloat(index) * 25
                plate(CGRect(x: center - 8, y: y - 8, width: 16, height: 16), 4, hex)
                road([CGPoint(x: center - 3, y: y + 2), CGPoint(x: center, y: y - 3), CGPoint(x: center + 3, y: y + 1)],
                     0xe4f1fb, width: 1.4)
            }
            for row in 0..<2 {
                for column in 0..<2 {
                    disk(CGPoint(x: center - 3 + CGFloat(column) * 6, y: height - 18 + CGFloat(row) * 5), 1.5, 0xa8bac5)
                }
            }
        }
    }
}
