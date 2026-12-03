import UIKit

/// 使用纯坐标几何绘制，不请求任何地图瓦片。骑行、首页缩略图和分享图共用。
final class RideTraceView: UIView {
    var segments: [[TrackPoint]] = [] { didSet { setNeedsDisplay() } }
    var position: TrackPoint? { didSet { setNeedsDisplay() } }
    var followsPosition = false { didSet { setNeedsDisplay() } }
    var lineColor: UIColor = .systemOrange { didSet { setNeedsDisplay() } }
    var guideColor: UIColor = UIColor.gray.withAlphaComponent(0.23) { didSet { setNeedsDisplay() } }
    var showsGrid = true { didSet { setNeedsDisplay() } }
    var drawingInsets = UIEdgeInsets(top: 22, left: 20, bottom: 22, right: 20) { didSet { setNeedsDisplay() } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentMode = .redraw
        isOpaque = false
        isUserInteractionEnabled = false
        isAccessibilityElement = true
        accessibilityLabel = "骑行轨迹示意，不含道路底图"
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func draw(_ rect: CGRect) {
        Self.draw(segments: segments, position: position, followsPosition: followsPosition,
                  in: bounds, insets: drawingInsets, line: lineColor, guide: guideColor, grid: showsGrid)
    }

    static func draw(segments: [[TrackPoint]], position: TrackPoint? = nil, followsPosition: Bool = false,
                     in bounds: CGRect, insets: UIEdgeInsets, line: UIColor, guide: UIColor, grid: Bool = true) {
        let area = bounds.inset(by: insets)
        guard area.width > 0, area.height > 0, let context = UIGraphicsGetCurrentContext() else { return }
        context.saveGState()
        defer { context.restoreGState() }
        context.clip(to: bounds)
        if grid {
            context.setStrokeColor(guide.cgColor)
            context.setLineWidth(1 / UIScreen.main.scale)
            let gridSize: CGFloat = 28
            for x in stride(from: bounds.midX.truncatingRemainder(dividingBy: gridSize), to: bounds.maxX, by: gridSize) {
                context.move(to: CGPoint(x: x, y: bounds.minY)); context.addLine(to: CGPoint(x: x, y: bounds.maxY))
            }
            for y in stride(from: bounds.midY.truncatingRemainder(dividingBy: gridSize), to: bounds.maxY, by: gridSize) {
                context.move(to: CGPoint(x: bounds.minX, y: y)); context.addLine(to: CGPoint(x: bounds.maxX, y: y))
            }
            context.strokePath()
        }
        guard let reference = position ?? segments.first?.first else { return }
        let cosine = max(0.01, cos(reference.latitude * .pi / 180))
        func geo(_ point: TrackPoint) -> CGPoint {
            CGPoint(x: RideRoute.longitudeDelta(point.longitude, relativeTo: reference.longitude) * cosine,
                    y: reference.latitude - point.latitude)
        }
        var minX: CGFloat = 0, maxX: CGFloat = 0, minY: CGFloat = 0, maxY: CGFloat = 0
        for segment in segments {
            for point in segment {
                let p = geo(point)
                minX = min(minX, p.x); maxX = max(maxX, p.x)
                minY = min(minY, p.y); maxY = max(maxY, p.y)
            }
        }
        let visibleBounds = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        let fitting = min(area.width / max(0.001, visibleBounds.width), area.height / max(0.001, visibleBounds.height))
        let scale = followsPosition && position != nil ? max(fitting, min(area.width, area.height) / 0.007) : fitting
        let center = followsPosition && position != nil ? CGPoint.zero : CGPoint(x: visibleBounds.midX, y: visibleBounds.midY)
        func screen(_ point: TrackPoint) -> CGPoint {
            let p = geo(point)
            return CGPoint(x: area.midX + (p.x - center.x) * scale, y: area.midY + (p.y - center.y) * scale)
        }
        context.setStrokeColor(line.cgColor)
        context.setLineWidth(3.5)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        let pointCount = segments.reduce(0) { $0 + $1.count }
        let step = max(1, pointCount / 2200)
        for segment in segments where segment.count >= 2 {
            context.move(to: screen(segment[0]))
            for index in stride(from: 1, to: segment.count - 1, by: step) {
                context.addLine(to: screen(segment[index]))
            }
            context.addLine(to: screen(segment[segment.count - 1]))
        }
        context.strokePath()
        func dot(_ point: TrackPoint?, color: UIColor, radius: CGFloat) {
            guard let point else { return }
            let p = screen(point)
            let circle = CGRect(x: p.x - radius, y: p.y - radius, width: radius * 2, height: radius * 2)
            context.setFillColor(color.cgColor)
            context.fillEllipse(in: circle)
            context.setStrokeColor(UIColor.white.cgColor)
            context.setLineWidth(1.5)
            context.strokeEllipse(in: circle)
        }
        dot(segments.first?.first, color: .systemGreen, radius: 4.5)
        dot(position ?? segments.last?.last, color: position == nil ? line : .systemBlue, radius: 5.5)
    }
}
