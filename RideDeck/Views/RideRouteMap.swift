import UIKit
import MapKit

/// 共用苹果地图快照的取景和轨迹叠加。保留暂停/断线，不遮挡地图归属。
@MainActor
enum RideRouteMap {
    static func options(for segments: [[TrackPoint]], size: CGSize, style: UIUserInterfaceStyle,
                        scale: CGFloat) -> MKMapSnapshotter.Options? {
        guard size.width >= 80, size.height >= 80, let first = segments.first?.first else { return nil }
        let origin = MKMapPoint(coordinate(first))
        let world = MKMapRect.world
        // 按快照尺寸留边并保持长宽比，整条路线不挤到地图角落的归属标志上。
        var left = origin.x, right = origin.x, top = origin.y, bottom = origin.y
        for segment in segments {
            for point in segment {
                let mapped = MKMapPoint(coordinate(point))
                let delta = RideRoute.longitudeDelta(point.longitude, relativeTo: first.longitude)
                let x = origin.x + delta * world.width / 360
                left = min(left, x); right = max(right, x)
                top = min(top, mapped.y); bottom = max(bottom, mapped.y)
            }
        }
        let w = Double(size.width), h = Double(size.height)
        let minimum = 380 * MKMapPointsPerMeterAtLatitude(coordinate(first).latitude)
        let horizontalPadding = min(88, w * 0.45)
        let verticalPadding = min(92, max(56, h * 0.33))
        let ratio = max((right - left) / (w - horizontalPadding), (bottom - top) / (h - verticalPadding), minimum / h)
        let width = min(world.width, ratio * w)
        let height = min(world.height, ratio * h)
        let x = (left + right - width) / 2
        let y = max(0, min(world.height - height, (top + bottom - height) / 2))
        let options = MKMapSnapshotter.Options()
        options.mapRect = MKMapRect(x: x, y: y, width: width, height: height)
        options.size = size
        options.traitCollection = UITraitCollection(traitsFrom: [UITraitCollection(userInterfaceStyle: style),
                                                                 UITraitCollection(displayScale: scale)])
        if #available(iOS 17.0, *) {
            options.preferredConfiguration = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .default)
        } else {
            options.mapType = .standard
        }
        return options
    }

    static func drawRoute(_ segments: [[TrackPoint]], on map: MKMapSnapshotter.Snapshot, in mapFrame: CGRect,
                          context: CGContext, color: UIColor, lineWidth: CGFloat = 4.8, dotRadius: CGFloat = 5.5) {
        context.saveGState()
        defer { context.restoreGState() }
        // 保护快照四边的归属标记，且保留轨迹断点。
        context.clip(to: mapFrame.insetBy(dx: 17, dy: 22))
        let scaleX = mapFrame.width / max(1, map.image.size.width)
        let scaleY = mapFrame.height / max(1, map.image.size.height)
        func project(_ point: TrackPoint) -> CGPoint {
            let pixel = map.point(for: coordinate(point))
            return CGPoint(x: mapFrame.minX + pixel.x * scaleX, y: mapFrame.minY + pixel.y * scaleY)
        }
        let route = CGMutablePath()
        for segment in segments {
            guard let first = segment.first else { continue }
            var previous = project(first)
            route.move(to: previous)
            for point in segment.dropFirst() {
                let projected = project(point)
                if abs(projected.x - previous.x) > mapFrame.width * 1.5 { route.move(to: projected) }
                else { route.addLine(to: projected) }
                previous = projected
            }
        }
        context.setLineCap(.round)
        context.setLineJoin(.round)
        for (stroke, width) in [(UIColor.white, lineWidth + 3), (color, lineWidth)] {
            context.setStrokeColor(stroke.cgColor)
            context.setLineWidth(width)
            context.addPath(route)
            context.strokePath()
        }
        func dot(_ point: TrackPoint?, color: UIColor) {
            guard let point else { return }
            let center = project(point)
            let ellipse = CGRect(x: center.x - dotRadius, y: center.y - dotRadius, width: dotRadius * 2, height: dotRadius * 2)
            context.setFillColor(color.cgColor)
            context.fillEllipse(in: ellipse)
            context.setStrokeColor(UIColor.white.cgColor)
            context.setLineWidth(2)
            context.strokeEllipse(in: ellipse)
        }
        dot(segments.first?.first, color: UIColor(red: 0.08, green: 0.64, blue: 0.39, alpha: 1))
        dot(segments.last?.last, color: color)
    }

    private static func coordinate(_ point: TrackPoint) -> CLLocationCoordinate2D {
        let display = RideRoute.gcj02(latitude: point.latitude, longitude: point.longitude)
        return CLLocationCoordinate2D(latitude: min(85, max(-85, display.latitude)), longitude: display.longitude)
    }
}

/// 爱车页显示不可交互的地图缩略图；失败时保留本地轨迹，不拦截卡片点击。
final class RideRoutePreview: UIView {
    private struct MapKey: Equatable {
        let size: CGSize
        let dark: Bool
        let scale: CGFloat
    }

    private let trace = RideTraceView()
    private let mapImage = UIImageView()
    private let mapUnavailable = UIView.rd_label("  仅轨迹 · 底图不可用  ", size: 10, weight: .medium)
    private var rideID: UUID?
    private var key: MapKey?
    private var requestID: UUID?
    private var snapshotter: MKMapSnapshotter?
    private var timeout: DispatchWorkItem?
    private var active = false
    var hasRoute: Bool { !trace.segments.isEmpty }

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.cornerRadius = Theme.mediumRadius
        clipsToBounds = true
        isUserInteractionEnabled = false
        isHidden = true
        trace.drawingInsets = UIEdgeInsets(top: 12, left: 20, bottom: 12, right: 20)
        rd_fill(with: trace)
        mapImage.isHidden = true
        rd_fill(with: mapImage)
        mapUnavailable.isHidden = true
        mapUnavailable.layer.cornerRadius = 5
        mapUnavailable.clipsToBounds = true
        mapUnavailable.translatesAutoresizingMaskIntoConstraints = false
        addSubview(mapUnavailable)
        NSLayoutConstraint.activate([
            mapUnavailable.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            mapUnavailable.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
            mapUnavailable.heightAnchor.constraint(greaterThanOrEqualToConstant: 16)
        ])
        applyTheme()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func setRide(_ ride: RideRecord?) {
        guard ride?.id != rideID else { return }
        rideID = ride?.id
        resetMap()
        trace.segments = ride.map { RideRoute.segments($0.track).filter { $0.count >= 2 } } ?? []
        isHidden = !hasRoute
        setNeedsLayout()
    }

    func setActive(_ active: Bool) {
        self.active = active
        if active { retryMap() }
        else if snapshotter != nil { resetMap() }
    }

    func retryMap() {
        guard active, hasRoute, snapshotter == nil, mapImage.image == nil else { return }
        key = nil
        setNeedsLayout()
    }

    func applyTheme() {
        let theme = Theme.shared
        trace.backgroundColor = theme.background
        trace.lineColor = theme.orange
        trace.guideColor = theme.border
        mapUnavailable.textColor = theme.secondaryText
        mapUnavailable.backgroundColor = theme.card.withAlphaComponent(0.9)
        if let key, key.dark != theme.isDark { resetMap(); setNeedsLayout() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard active, hasRoute, let screen = window?.screen else { return }
        let size = CGSize(width: bounds.width.rounded(.down), height: bounds.height.rounded(.down))
        let dark = Theme.shared.isDark
        let key = MapKey(size: size, dark: dark, scale: min(screen.scale, 2))
        guard key != self.key,
              let options = RideRouteMap.options(for: trace.segments, size: size, style: dark ? .dark : .light,
                                                scale: key.scale) else { return }
        resetMap()
        self.key = key
        let id = UUID()
        requestID = id
        let snapshotter = MKMapSnapshotter(options: options)
        self.snapshotter = snapshotter
        let timeout = DispatchWorkItem { [weak self] in self?.finish(nil, id: id) }
        self.timeout = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + 8, execute: timeout)
        snapshotter.start(with: .main) { [weak self] snapshot, _ in
            Task { @MainActor in self?.finish(snapshot, id: id) }
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { setNeedsLayout() }
        else if snapshotter != nil { resetMap() }
    }

    private func resetMap() {
        requestID = nil
        timeout?.cancel(); timeout = nil
        snapshotter?.cancel(); snapshotter = nil
        key = nil
        mapImage.image = nil
        mapImage.isHidden = true
        mapUnavailable.isHidden = true
    }

    private func finish(_ snapshot: MKMapSnapshotter.Snapshot?, id: UUID) {
        guard requestID == id else { return } // 切车或记录刷新后不接收旧地图。
        requestID = nil
        timeout?.cancel(); timeout = nil
        if snapshot == nil { snapshotter?.cancel() }
        snapshotter = nil
        guard let snapshot else { mapUnavailable.isHidden = false; return }
        let frame = CGRect(origin: .zero, size: snapshot.image.size)
        let format = UIGraphicsImageRendererFormat()
        format.scale = snapshot.image.scale
        format.opaque = true
        mapImage.image = UIGraphicsImageRenderer(size: frame.size, format: format).image { output in
            snapshot.image.draw(in: frame)
            RideRouteMap.drawRoute(trace.segments, on: snapshot, in: frame, context: output.cgContext,
                                  color: Theme.shared.orange, lineWidth: 3.2, dotRadius: 4)
        }
        mapUnavailable.isHidden = true
        mapImage.isHidden = false
    }
}
