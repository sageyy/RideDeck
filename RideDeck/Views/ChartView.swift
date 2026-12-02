import UIKit

/// 骑行详情页的轻量曲线图：CoreGraphics 绘制折线 + 顶部到透明的面积渐变。
/// 纯 UIKit 实现，不依赖第三方库；数据来自 RideRecord 的 speeds / altitudes 序列。
final class ChartView: UIView {

    /// 待绘制的采样序列（km/h 或 m）。
    var values: [Double] = [] {
        didSet { setNeedsDisplay() }
    }

    /// 折线与渐变的主色（速度绿 / 海拔蓝，由页面从 Theme.shared 注入）。
    var lineColor: UIColor = Theme.shared.green {
        didSet { setNeedsDisplay() }
    }

    var lineWidth: CGFloat = 2 {
        didSet { setNeedsDisplay() }
    }

    /// 曲线上下留白，避免峰值贴边。
    private let verticalPadding: CGFloat = 10

    /// 长时间骑行采样点可能上千，绘制前等距降采样保证滚动流畅。
    private let maximumPointCount = 500

    override init(frame: CGRect) {
        super.init(frame: frame)
        commonInit()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        commonInit()
    }

    private func commonInit() {
        backgroundColor = .clear
        isOpaque = false
        contentMode = .redraw
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext(),
              rect.width > 1, rect.height > 1 else { return }

        let samples = sampledValues()
        guard !samples.isEmpty else { return }

        let minimum = samples.min() ?? 0
        let maximum = samples.max() ?? 0
        // 常量序列（例如全程 0 速）画在中线，避免除以 0。
        let isFlat = maximum - minimum < 0.000001
        let range = isFlat ? 1 : maximum - minimum

        let plotTop = rect.minY + verticalPadding
        let plotBottom = rect.maxY - verticalPadding
        let plotHeight = max(1, plotBottom - plotTop)

        let points: [CGPoint] = samples.enumerated().map { index, value in
            let x: CGFloat = samples.count == 1
                ? rect.midX
                : rect.minX + CGFloat(index) / CGFloat(samples.count - 1) * rect.width
            let normalized = isFlat ? 0.5 : min(1, max(0, (value - minimum) / range))
            let y = plotBottom - CGFloat(normalized) * plotHeight
            return CGPoint(x: x, y: y)
        }

        // 基线（很淡，仅作参考）。
        context.setStrokeColor(Theme.shared.border.cgColor)
        context.setLineWidth(1.0 / UIScreen.main.scale)
        context.move(to: CGPoint(x: rect.minX, y: plotBottom))
        context.addLine(to: CGPoint(x: rect.maxX, y: plotBottom))
        context.strokePath()

        if points.count == 1 {
            // 单点数据：画一个圆点，保证短途记录也有可视化输出。
            context.setFillColor(lineColor.cgColor)
            context.fillEllipse(in: CGRect(x: points[0].x - 3, y: points[0].y - 3,
                                           width: 6, height: 6))
            return
        }

        // 面积路径：沿折线走一遍，再沿底部基线闭合。
        let area = UIBezierPath()
        area.move(to: CGPoint(x: points[0].x, y: plotBottom))
        points.forEach { area.addLine(to: $0) }
        area.addLine(to: CGPoint(x: points[points.count - 1].x, y: plotBottom))
        area.close()

        context.saveGState()
        area.addClip()
        if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                     colors: [lineColor.withAlphaComponent(0.22).cgColor,
                                              lineColor.withAlphaComponent(0).cgColor] as CFArray,
                                     locations: [0, 1]) {
            context.drawLinearGradient(gradient,
                                       start: CGPoint(x: 0, y: plotTop),
                                       end: CGPoint(x: 0, y: plotBottom),
                                       options: [])
        }
        context.restoreGState()

        // 折线本体。
        let stroke = UIBezierPath()
        stroke.move(to: points[0])
        points.dropFirst().forEach { stroke.addLine(to: $0) }
        context.setStrokeColor(lineColor.cgColor)
        context.setLineWidth(lineWidth)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.addPath(stroke.cgPath)
        context.strokePath()
    }

    /// 等距降采样，保留最后一个点以反映最新读数。
    private func sampledValues() -> [Double] {
        guard values.count > maximumPointCount else { return values }
        let step = Int(ceil(Double(values.count) / Double(maximumPointCount)))
        var result = stride(from: 0, to: values.count, by: step).map { values[$0] }
        if let last = values.last, result.last != last { result.append(last) }
        return result
    }
}
