import UIKit

/// 骑行详情页曲线。横向滑动或轻点选取采样点，纵向手势仍交给详情页。
final class ChartView: UIView {
    var values: [Double] = [] {
        didSet {
            series = RideChartSeries(values)
            selected = nil
            scrubGesture.isEnabled = series.samples.count > 1
            tapGesture.isEnabled = !series.samples.isEmpty
            accessibilityTraits = series.samples.isEmpty ? .staticText : .adjustable
            updateReading()
            setNeedsDisplay()
        }
    }

    var lineColor: UIColor = Theme.shared.green { didSet { setNeedsDisplay() } }
    var unit = "" { didSet { updateReading() } }
    var fractionDigits = 0 { didSet { updateReading() } }
    var onReadingChanged: ((String?) -> Void)?
    let scrubGesture = UIPanGestureRecognizer()
    private let tapGesture = UITapGestureRecognizer()
    private var series = RideChartSeries([])
    private var selected: Int?
    private var plotRect: CGRect { bounds.insetBy(dx: 4, dy: 10) }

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
        isAccessibilityElement = true
        accessibilityHint = "上下轻扫切换采样点"
        scrubGesture.maximumNumberOfTouches = 1
        scrubGesture.isEnabled = false
        scrubGesture.addTarget(self, action: #selector(scrub(_:)))
        addGestureRecognizer(scrubGesture)
        tapGesture.isEnabled = false
        tapGesture.addTarget(self, action: #selector(tap(_:)))
        tapGesture.require(toFail: scrubGesture)
        addGestureRecognizer(tapGesture)
    }

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === scrubGesture else { return super.gestureRecognizerShouldBegin(gestureRecognizer) }
        let velocity = scrubGesture.velocity(in: self)
        let direction = velocity == .zero ? scrubGesture.translation(in: self) : velocity
        return abs(direction.x) > abs(direction.y)
    }

    @objc private func scrub(_ gesture: UIPanGestureRecognizer) {
        switch gesture.state {
        case .began, .changed, .ended: select(at: gesture.location(in: self).x)
        default: break
        }
    }

    @objc private func tap(_ gesture: UITapGestureRecognizer) {
        select(at: gesture.location(in: self).x)
    }

    private func select(at x: CGFloat) {
        let plot = plotRect
        guard plot.width > 0, let index = series.nearest(to: Double((x - plot.minX) / plot.width)) else { return }
        select(index)
    }

    private func select(_ index: Int) {
        guard series.samples.indices.contains(index), selected != index else { return }
        selected = index
        updateReading()
        setNeedsDisplay()
    }

    private func updateReading() {
        let reading = selected.map { index in
            let amount = String(format: "%.*f", fractionDigits, series.samples[index].value)
            return unit.isEmpty ? amount : "\(amount) \(unit)"
        }
        onReadingChanged?(reading)
        accessibilityValue = reading ?? (series.samples.isEmpty ? "无采样数据" : "尚未选择采样点")
    }

    override func accessibilityIncrement() {
        select(min((selected ?? -1) + 1, series.samples.count - 1))
    }

    override func accessibilityDecrement() {
        select(max(0, (selected ?? series.samples.count) - 1))
    }

    override func draw(_ rect: CGRect) {
        let plot = plotRect
        guard let context = UIGraphicsGetCurrentContext(), plot.width > 1, plot.height > 1 else { return }
        let samples = series.drawingSamples(including: selected)
        guard !samples.isEmpty else { return }
        let range = series.maximum - series.minimum
        // 常量序列（例如全程 0 速）画在中线；选中点和折线共用坐标。
        func position(_ sample: RideChartSeries.Sample) -> CGPoint {
            let normalized = range < 0.000001 || !range.isFinite ? 0.5 : (sample.value - series.minimum) / range
            return CGPoint(x: plot.minX + CGFloat(series.progress(for: sample)) * plot.width,
                           y: plot.maxY - CGFloat(normalized) * plot.height)
        }
        let points = samples.map(position)
        let theme = Theme.shared
        context.setStrokeColor(theme.border.cgColor)
        context.setLineWidth(1.0 / UIScreen.main.scale)
        context.move(to: CGPoint(x: plot.minX, y: plot.maxY))
        context.addLine(to: CGPoint(x: plot.maxX, y: plot.maxY))
        context.strokePath()

        if points.count == 1 {
            let point = points[0]
            context.setFillColor(lineColor.cgColor)
            context.fillEllipse(in: CGRect(x: point.x - 3, y: point.y - 3, width: 6, height: 6))
        } else {
            let area = UIBezierPath()
            area.move(to: CGPoint(x: points[0].x, y: plot.maxY))
            points.forEach { area.addLine(to: $0) }
            area.addLine(to: CGPoint(x: points[points.count - 1].x, y: plot.maxY))
            area.close()
            context.saveGState()
            area.addClip()
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                         colors: [lineColor.withAlphaComponent(0.22).cgColor,
                                                  lineColor.withAlphaComponent(0).cgColor] as CFArray,
                                         locations: [0, 1]) {
                context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: plot.minY),
                                           end: CGPoint(x: 0, y: plot.maxY), options: [])
            }
            context.restoreGState()
            context.move(to: points[0])
            points.dropFirst().forEach { context.addLine(to: $0) }
            context.setStrokeColor(lineColor.cgColor)
            context.setLineWidth(2)
            context.setLineCap(.round)
            context.setLineJoin(.round)
            context.strokePath()
        }

        if let selected {
            let point = position(series.samples[selected])
            context.setStrokeColor(lineColor.withAlphaComponent(0.8).cgColor)
            context.setLineWidth(1)
            context.move(to: CGPoint(x: point.x, y: plot.minY))
            context.addLine(to: CGPoint(x: point.x, y: plot.maxY))
            context.strokePath()
            let marker = CGRect(x: point.x - 4, y: point.y - 4, width: 8, height: 8)
            context.setFillColor(lineColor.cgColor)
            context.fillEllipse(in: marker)
            context.setStrokeColor(theme.card.cgColor)
            context.setLineWidth(1.5)
            context.strokeEllipse(in: marker)
        }
    }
}
