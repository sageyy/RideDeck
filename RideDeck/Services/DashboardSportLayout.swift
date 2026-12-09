import CoreGraphics

/// Normalized geometry for both the native renderer and the browser. The gauges move along
/// the same folded rail (bottom → elbow → top), with a fixed physical stroke width per layout.
enum DashboardSportLayout {
    static let wideWing = CGRect(x: 0.025, y: 0.135, width: 0.242, height: 0.66)
    static let compactWing = CGRect(x: 0.038, y: 0.070, width: 0.442, height: 0.244)
    static let wideCenter = CGRect(x: 0.27, y: 0.145, width: 0.46, height: 0.64)
    static let compactCenter = CGRect(x: 0.045, y: 0.340, width: 0.91, height: 0.464)
    static let footer = CGRect(x: 0.060, y: 0.846, width: 0.88, height: 0.113)

    static let bottom = CGPoint(x: 0.445, y: 0.946)
    static let elbow = CGPoint(x: 0.247, y: 0.500)
    static let top = CGPoint(x: 0.445, y: 0.054)
    static let widthByWing: CGFloat = 0.14
    static let widthByHeight: CGFloat = 0.108
    static let divisions = 6

    static func resolve(_ rect: CGRect, in bounds: CGRect) -> CGRect {
        CGRect(x: bounds.minX + rect.minX * bounds.width, y: bounds.minY + rect.minY * bounds.height,
               width: rect.width * bounds.width, height: rect.height * bounds.height)
    }

    static func wing(in bounds: CGRect, mirrored: Bool) -> CGRect {
        let rect = DashboardMapLayout.isCompact(bounds.size) ? compactWing : wideWing
        let x = mirrored ? 1 - rect.maxX : rect.minX
        return resolve(CGRect(x: x, y: rect.minY, width: rect.width, height: rect.height), in: bounds)
    }

    static func trackWidth(in wing: CGRect) -> CGFloat { min(wing.width * widthByWing, wing.height * widthByHeight) }

    static func fraction(_ value: Double) -> CGFloat { value.isFinite ? CGFloat(min(1, max(0, value))) : 0 }

    static func point(at value: Double, in wing: CGRect, mirrored: Bool) -> CGPoint {
        let fraction = fraction(value)
        let (start, end) = fraction <= 0.5 ? (bottom, elbow) : (elbow, top)
        let t = fraction <= 0.5 ? 2 * fraction : 2 * fraction - 1
        let x = start.x + (end.x - start.x) * t
        let y = start.y + (end.y - start.y) * t
        return CGPoint(x: wing.minX + (mirrored ? 1 - x : x) * wing.width, y: wing.minY + y * wing.height)
    }

    static let browserSpec: [String: Any] = [
        "wideWing": coordinates(wideWing), "compactWing": coordinates(compactWing),
        "wideCenter": coordinates(wideCenter), "compactCenter": coordinates(compactCenter),
        "footer": coordinates(footer), "minAspect": DashboardMapLayout.minimumWideAspect,
        "rail": [bottom, elbow, top].map { [Double($0.x), Double($0.y)] },
        "stroke": [Double(widthByWing), Double(widthByHeight)],
    ]

    static func coordinates(_ rect: CGRect) -> [Double] {
        [rect.minX, rect.minY, rect.width, rect.height].map { Double($0) }
    }
}
