import UIKit

/// Live output and settings previews share the same vector renderer.
enum DashboardSkinRenderer {
    enum MapExample: CaseIterable, Equatable {
        case browse, route

        var title: String { self == .browse ? CWL("深色地图") : CWL("浅色导航") }
    }

    struct NavigationPreview: Equatable {
        let canvasSize: CGSize
        let sourceSize: CGSize
        let videoInsets: UIEdgeInsets
        let sidebarOnRight: Bool
        let example: MapExample

        var imageSize: CGSize {
            let scale = min(1, 900 / canvasSize.width, 600 / canvasSize.height)
            return CGSize(width: canvasSize.width * scale, height: canvasSize.height * scale)
        }
    }

    static func draw(_ readout: DashboardReadout, in rect: CGRect, context: CGContext,
                     mapPicture: CGRect? = nil, drawExample: ((CGRect) -> Void)? = nil) {
        guard rect.width > 8, rect.height > 8 else { return }
        UIGraphicsPushContext(context)
        defer { UIGraphicsPopContext() }
        switch readout.skin {
        case .neon: drawNeon(readout, in: rect, context: context)
        case .race: drawRace(readout, in: rect, context: context)
        case .minimal: drawMinimal(readout, in: rect, context: context)
        case .track: drawTrack(readout, in: rect, context: context)
        case .sport: drawSport(readout, in: rect, context: context, mapPicture: mapPicture, drawExample: drawExample)
        case .navigation: drawNavigation(readout, in: rect, context: context, mapPicture: mapPicture, drawExample: drawExample)
        }
    }

    /// Sample telemetry and a schematic, offline map; never attach to a live CarPlay session.
    static func previewImage(configuration: DashboardSkinConfiguration, size: CGSize, units: RideUnitSystem,
                             navigation: NavigationPreview? = nil) -> UIImage {
        let telemetry = TelemetryReadout(speed: 68, peakSpeed: 92, lean: 12.4, signedLean: 12.4, gForce: 0.31,
                                         lateralG: 0.27, longitudinalG: -0.15, soc: 78, voltage: 48.2, current: 5.1,
                                         units: units, thresholds: .standard)
        let readout = DashboardReadout(configuration: configuration, telemetry: telemetry, altitude: 428,
                                       weather: CurrentRideWeather(temperature: 27, code: 2, isDay: 1),
                                       timeText: "10:09", sidebarOnRight: navigation?.sidebarOnRight ?? false)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.preferredRange = .standard
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { output in
            let canvas = CGRect(origin: .zero, size: size)
            let context = output.cgContext
            guard configuration.showsMap else { draw(readout, in: canvas, context: context); return }
            let source = CGRect(origin: .zero, size: navigation?.sourceSize ?? size)
            let safe = navigation.map { geometry -> CGRect in
                let scale = size.height / geometry.canvasSize.height
                let i = geometry.videoInsets
                return canvas.inset(by: UIEdgeInsets(top: i.top * scale, left: i.left * scale,
                                                     bottom: i.bottom * scale, right: i.right * scale))
            } ?? canvas
            guard let map = DashboardMapLayout.place(source: source, in: DashboardMapLayout.viewport(in: canvas, skin: readout.skin).intersection(safe),
                                                     framing: configuration.mapFraming, sidebarOnRight: readout.sidebarOnRight) else {
                draw(readout, in: canvas, context: context); return
            }
            let scale = map.picture.width / map.source.width
            let full = CGRect(x: map.picture.minX - map.source.minX * scale, y: map.picture.minY,
                              width: source.width * scale, height: source.height * scale)
            let normal = DashboardMapLayout.sourceWindow(in: source, framing: .standard, sidebarOnRight: readout.sidebarOnRight)
            let dock = (source.width - normal.width) * scale
            draw(readout, in: canvas, context: context, mapPicture: map.picture) { _ in
                sampleMap(in: full, dock: dock, sidebarOnRight: readout.sidebarOnRight,
                          example: navigation?.example ?? .browse, context: context)
            }
        }
    }

    // MARK: 皮肤

    private static func drawNeon(_ readout: DashboardReadout, in rect: CGRect, context: CGContext) {
        let accent = UIColor(red: 0.13, green: 0.83, blue: 0.93, alpha: 1)
        fill(UIColor(red: 0.016, green: 0.027, blue: 0.043, alpha: 1), in: rect)
        glow(center: CGPoint(x: rect.midX, y: rect.midY * 0.96), radius: rect.height * 0.72,
             color: accent, alpha: 0.18, context: context)
        speedBlock(readout, in: rect, accent: accent, text: UIColor(white: 0.97, alpha: 1),
                   dim: UIColor(red: 0.52, green: 0.68, blue: 0.73, alpha: 1),
                   glowColor: accent, barFill: accent)
    }

    private static func drawTrack(_ readout: DashboardReadout, in rect: CGRect, context: CGContext) {
        let accent = UIColor(red: 0.96, green: 0.62, blue: 0.09, alpha: 1)
        fill(UIColor(red: 0.043, green: 0.024, blue: 0.012, alpha: 1), in: rect)
        glow(center: CGPoint(x: rect.midX, y: rect.midY * 0.96), radius: rect.height * 0.66,
             color: accent, alpha: 0.20, context: context)
        speedBlock(readout, in: rect, accent: accent, text: UIColor(red: 1, green: 0.96, blue: 0.90, alpha: 1),
                   dim: UIColor(red: 0.72, green: 0.58, blue: 0.38, alpha: 1),
                   glowColor: accent, barFill: accent)
    }

    private static func drawMinimal(_ readout: DashboardReadout, in rect: CGRect, context: CGContext) {
        let accent = UIColor(red: 0.07, green: 0.09, blue: 0.13, alpha: 1)
        fill(UIColor(red: 0.95, green: 0.96, blue: 0.98, alpha: 1), in: rect)
        speedBlock(readout, in: rect, accent: accent, text: accent,
                   dim: UIColor(red: 0.42, green: 0.45, blue: 0.50, alpha: 1),
                   glowColor: nil,
                   barFill: accent,
                   barTrack: UIColor(red: 0.07, green: 0.09, blue: 0.13, alpha: 0.12))
    }

    private static func drawRace(_ readout: DashboardReadout, in rect: CGRect, context: CGContext) {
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
        if let metric = readout.secondary {
            text("\(metric.label)  \(metric.value)",
                 in: CGRect(x: rect.midX - rect.width * 0.4, y: rect.height * 0.08,
                            width: rect.width * 0.8, height: rect.height * 0.07),
                 size: max(7, rect.height * 0.04), weight: .medium,
                 color: UIColor(red: 0.79, green: 0.62, blue: 0.62, alpha: 1))
        }
        statRow(readout, in: rect,
                valueColor: UIColor(red: 0.95, green: 0.90, blue: 0.90, alpha: 1),
                labelColor: UIColor(red: 0.66, green: 0.47, blue: 0.47, alpha: 1),
                top: rect.height * 0.86)
    }

    private static let navigationBackground = UIColor(cgColor: DashboardMapMatte.background)

    // MARK: 竞速双翼

    private static let sportBlue = UIColor(red: 0.19, green: 0.60, blue: 1, alpha: 1)
    private static let sportRed = UIColor(red: 1, green: 0.22, blue: 0.33, alpha: 1)
    private static let sportDim = UIColor(red: 0.68, green: 0.79, blue: 0.91, alpha: 1)
    private static let sportGradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
        UIColor(red: 0.035, green: 0.09, blue: 0.19, alpha: 1).cgColor,
        UIColor(red: 0.08, green: 0.26, blue: 0.48, alpha: 1).cgColor,
        UIColor(red: 0.024, green: 0.064, blue: 0.13, alpha: 1).cgColor,
    ] as CFArray, locations: [0, 0.52, 1])

    private static func drawSport(_ readout: DashboardReadout, in rect: CGRect, context: CGContext,
                                  mapPicture: CGRect?, drawExample: ((CGRect) -> Void)?) {
        fill(navigationBackground, in: rect)
        let compact = DashboardMapLayout.isCompact(rect.size)
        let unit = min(rect.height, rect.width * 0.9)
        let center = DashboardMapLayout.viewport(in: rect, skin: .sport)
        let plate = sportShape([(0.15, 0), (0.92, 0), (1, 0.28), (0.85, 1), (0.08, 1), (0, 0.72)], in: center)
        if let mapPicture {
            DashboardMapMatte.draw(in: mapPicture, context: context, sample: drawExample)
        } else {
            context.saveGState()
            context.addPath(plate.cgPath); context.clip()
            if let sportGradient {
                context.drawLinearGradient(sportGradient, start: CGPoint(x: center.minX, y: center.maxY),
                                           end: CGPoint(x: center.maxX, y: center.minY), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            }
            let stripes: [([(CGFloat, CGFloat)], UIColor)] = [
                ([(0.53, 0), (0.65, 0), (0.35, 1), (0.23, 1)], sportBlue.withAlphaComponent(0.44)),
                ([(0.68, 0), (0.75, 0), (0.45, 1), (0.38, 1)], sportRed.withAlphaComponent(0.67)),
                ([(0.85, 0), (1.10, 0), (0.80, 1), (0.55, 1)], UIColor.black.withAlphaComponent(0.22)),
            ]
            for (points, color) in stripes { color.setFill(); sportShape(points, in: center).fill() }
            context.restoreGState()
            sportStroke(plate, width: max(1, unit * 0.004), color: sportBlue.withAlphaComponent(0.40))
        }

        let speed = DashboardMetric(label: readout.speedUnit, value: readout.speedText, level: readout.speedRatio)
        sportWing(speed, ticks: readout.speedTicks, in: DashboardSportLayout.wing(in: rect, mirrored: false),
                  mirrored: false, compact: compact, danger: readout.speedBarDanger)
        sportWing(readout.secondary, ticks: readout.secondaryTicks, in: DashboardSportLayout.wing(in: rect, mirrored: true),
                  mirrored: true, compact: compact, danger: false)

        let footer = DashboardSportLayout.resolve(DashboardSportLayout.footer, in: rect)
        let tileWidth = footer.width / CGFloat(readout.footer.count)
        let gap = max(2, min(tileWidth * 0.036, footer.height * 0.20))
        let colors = [sportBlue, UIColor(red: 0.50, green: 0.58, blue: 1, alpha: 1), sportRed]
        for (index, metric) in readout.footer.enumerated() {
            let tile = CGRect(x: footer.minX + tileWidth * CGFloat(index) + gap / 2, y: footer.minY,
                              width: tileWidth - gap, height: footer.height)
            let slant = min(0.085, tile.height * 0.27 / tile.width)
            let outline = sportShape([(slant, 0), (1, 0), (1 - slant, 1), (0, 1)], in: tile)
            let accent = colors[index]
            accent.withAlphaComponent(0.14).setFill(); outline.fill()
            sportStroke(outline, width: max(0.75, unit * 0.002), color: accent.withAlphaComponent(0.47))
            let rim = sportShape([(slant, 0), (1, 0), (1 - slant * 0.09, 0.09), (slant * 0.91, 0.09)], in: tile)
            accent.withAlphaComponent(0.76).setFill(); rim.fill()
            guard let metric else { continue }
            let name = DashboardSportLayout.resolve(CGRect(x: 0.085, y: 0.13, width: 0.83, height: 0.34), in: tile)
            let value = DashboardSportLayout.resolve(CGRect(x: 0.085, y: 0.48, width: 0.83, height: 0.46), in: tile)
            text(metric.label, in: name, size: min(unit * 0.029, name.height * 0.87), weight: .medium, color: sportDim)
            text(metric.value, in: value, size: min(unit * 0.057, value.height * 0.88), weight: .bold, color: .white)
        }
    }

    private static func sportWing(_ metric: DashboardMetric?, ticks: [String], in wing: CGRect,
                                  mirrored: Bool, compact: Bool, danger: Bool) {
        let layout = DashboardSportLayout.self
        let accent = mirrored ? sportRed : sportBlue
        let width = layout.trackWidth(in: wing)
        let height = wing.height
        func point(_ fraction: Double) -> CGPoint { layout.point(at: fraction, in: wing, mirrored: mirrored) }
        // Decorative rails do not contribute to the measured progress distance.
        let panel = sportShape([(0.47, 0), (1, 0), (0.90, 0.36), (1, 0.72), (1, 1),
                                (0.47, 1), (0.18, 0.50)], in: wing, mirrored: mirrored)
        accent.withAlphaComponent(0.075).setFill(); panel.fill()
        sportStroke(panel, width: max(1, height * 0.004), color: accent.withAlphaComponent(0.29))
        let track = UIBezierPath()
        track.move(to: point(0)); track.addLine(to: point(0.5)); track.addLine(to: point(1))
        sportStroke(track, width: width * 1.19, color: accent.withAlphaComponent(0.16))
        sportStroke(track, width: width * 1.06, color: accent.withAlphaComponent(0.54))
        sportStroke(track, width: width, color: UIColor(red: 0.064, green: 0.10, blue: 0.16, alpha: 1))
        sportStroke(track, width: width, color: accent.withAlphaComponent(0.11))

        let fraction = layout.fraction(metric?.level ?? 0)
        if fraction > 0 {
            let tip = point(Double(fraction))
            let active = UIBezierPath(); active.move(to: point(0))
            if fraction > 0.5 { active.addLine(to: point(0.5)) }
            active.addLine(to: tip)
            sportStroke(active, width: width * 1.26, color: accent.withAlphaComponent(0.28))
            sportStroke(active, width: width, color: accent)
            let tipLine = UIBezierPath()
            tipLine.move(to: CGPoint(x: tip.x - width * 0.49, y: tip.y))
            tipLine.addLine(to: CGPoint(x: tip.x + width * 0.49, y: tip.y))
            sportStroke(tipLine, width: max(1, width * 0.11), color: .white)
        }

        let sign: CGFloat = mirrored ? 1 : -1
        let step = wing.width * 0.027
        for (index, label) in ticks.enumerated() {
            let mark = point(Double(index) / Double(layout.divisions))
            let x = mark.x + sign * (width * 0.64 + step * 0.40)
            let line = UIBezierPath(); line.move(to: CGPoint(x: x, y: mark.y))
            line.addLine(to: CGPoint(x: x + sign * step, y: mark.y))
            sportStroke(line, width: max(1, height * 0.005), color: accent.withAlphaComponent(0.77))
            guard !compact || index.isMultiple(of: layout.divisions / 2) else { continue }
            let anchor = x + sign * (step * 1.55)
            let room = min(wing.width * 0.26, mirrored ? wing.maxX - anchor : anchor - wing.minX)
            let font = min(height * 0.051, wing.width * 0.074)
            let box = CGRect(x: mirrored ? anchor : anchor - room, y: mark.y - font,
                             width: room, height: font * 2)
            text(label, in: box, size: font, weight: .semibold, color: sportDim, alignment: mirrored ? .left : .right)
        }
        guard let metric else { return }
        let dx: CGFloat = mirrored ? 0.018 : 0.518
        let value = layout.resolve(CGRect(x: dx, y: 0.29, width: 0.464, height: 0.35), in: wing)
        let caption = layout.resolve(CGRect(x: dx, y: 0.65, width: 0.464, height: 0.18), in: wing)
        text(metric.value, in: value, size: height * (mirrored ? 0.173 : 0.25), weight: .heavy,
             color: danger ? sportRed : .white, glow: accent)
        text(metric.label, in: caption, size: min(height * 0.070, wing.width * 0.072), weight: .medium, color: sportDim)
    }

    private static func sportShape(_ points: [(CGFloat, CGFloat)], in rect: CGRect, mirrored: Bool = false) -> UIBezierPath {
        let path = UIBezierPath()
        for (index, point) in points.enumerated() {
            let (x, y) = point
            let position = CGPoint(x: rect.minX + (mirrored ? 1 - x : x) * rect.width, y: rect.minY + y * rect.height)
            if index == 0 { path.move(to: position) } else { path.addLine(to: position) }
        }
        path.close()
        return path
    }

    private static func sportStroke(_ path: UIBezierPath, width: CGFloat, color: UIColor) {
        path.lineWidth = width
        path.lineJoinStyle = .round
        path.lineCapStyle = .butt
        color.setStroke(); path.stroke()
    }

    private static func drawNavigation(_ readout: DashboardReadout, in rect: CGRect, context: CGContext,
                                       mapPicture: CGRect?, drawExample: ((CGRect) -> Void)?) {
        let blue = UIColor(red: 0.31, green: 0.66, blue: 1, alpha: 1)
        let red = UIColor(red: 1, green: 0.24, blue: 0.31, alpha: 1)
        let dark = navigationBackground
        let dim = UIColor(red: 0.64, green: 0.73, blue: 0.83, alpha: 1)
        fill(dark, in: rect)
        let compact = DashboardMapLayout.isCompact(rect.size)
        let unit = min(rect.height, rect.width * (compact ? 0.85 : 1))
        if let map = mapPicture {
            DashboardMapMatte.draw(in: map, context: context, sample: drawExample)
        }
        let left = compact ? DashboardMapLayout.compactWing : DashboardMapLayout.wideWing
        let right = CGRect(x: 1 - left.maxX, y: left.minY, width: left.width, height: left.height)
        let speed = DashboardMetric(label: readout.speedUnit, value: readout.speedText, level: readout.speedRatio)
        navigationWing(speed, ticks: readout.speedTicks, frame: denormalize(left, in: rect), mirrored: false,
                       compact: compact, accent: readout.speedBarDanger ? red : blue, unit: unit, context: context)
        navigationWing(readout.secondary, ticks: [], frame: denormalize(right, in: rect), mirrored: true,
                       compact: compact, accent: red, unit: unit, context: context)

        if !compact {
            let leftFrame = denormalize(left, in: rect), rightFrame = denormalize(right, in: rect)
            let reach = rect.width * DashboardMapLayout.railReach
            for y in [leftFrame.minY, leftFrame.maxY] {
                navigationRail(from: leftFrame.maxX, to: leftFrame.maxX + reach, y: y, unit: unit,
                               color: readout.speedBarDanger ? red : blue, context: context)
                navigationRail(from: rightFrame.minX, to: rightFrame.minX - reach, y: y, unit: unit,
                               color: red, context: context)
            }
        }
        let footer = denormalize(CGRect(x: 0.055, y: 0.864, width: 0.89, height: 0.109), in: rect)
        let columns = CGFloat(readout.footer.count)
        for (index, metric) in readout.footer.enumerated() {
            let w = footer.width / columns
            let x = footer.minX + CGFloat(index) * w
            let item = CGRect(x: x + 3, y: footer.minY, width: w - 6, height: footer.height)
            let tint = index == 0 ? blue : (index == 2 ? red : UIColor(red: 0.33, green: 0.54, blue: 0.74, alpha: 1))
            let slant = min(item.width * 0.07, item.height * 0.28)
            let chip = UIBezierPath()
            chip.move(to: CGPoint(x: item.minX + slant, y: item.minY)); chip.addLine(to: CGPoint(x: item.maxX, y: item.minY))
            chip.addLine(to: CGPoint(x: item.maxX - slant, y: item.maxY)); chip.addLine(to: CGPoint(x: item.minX, y: item.maxY))
            chip.close()
            tint.withAlphaComponent(0.14).setFill(); chip.fill()
            guard let metric else { continue }
            let name = CGRect(x: item.minX + 6, y: item.minY, width: item.width - 12, height: item.height * 0.41)
            let value = CGRect(x: name.minX, y: name.maxY, width: name.width, height: item.height * 0.59)
            text(metric.label, in: name, size: min(unit * 0.033, name.height * 0.83), weight: .medium, color: dim)
            text(metric.value, in: value, size: min(unit * 0.06, value.height * 0.90), weight: .bold, color: .white)
        }
    }

    private static func navigationRail(from start: CGFloat, to end: CGFloat, y: CGFloat, unit: CGFloat,
                                       color: UIColor, context: CGContext) {
        let strokes: [(width: CGFloat, opacity: CGFloat)] = [(max(3, unit * 0.016), 0.20), (max(1, unit * 0.006), 0.88)]
        for (width, opacity) in strokes {
            guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                            colors: [color.withAlphaComponent(opacity).cgColor,
                                                     color.withAlphaComponent(opacity * 0.55).cgColor,
                                                     color.withAlphaComponent(0).cgColor] as CFArray,
                                            locations: [0, 0.34, 1]) else { continue }
            context.saveGState()
            context.clip(to: CGRect(x: min(start, end), y: y - width / 2, width: abs(end - start), height: width))
            context.drawLinearGradient(gradient, start: CGPoint(x: start, y: y), end: CGPoint(x: end, y: y), options: [])
            context.restoreGState()
        }
    }

    private static func navigationWing(_ metric: DashboardMetric?, ticks: [String], frame: CGRect,
                                       mirrored: Bool, compact: Bool, accent: UIColor, unit: CGFloat,
                                       context: CGContext) {
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: frame.minX + (mirrored ? 1 - x : x) * frame.width, y: frame.minY + y * frame.height)
        }
        let points = [point(1, 1), point(0.47, 1), point(0.05, 0.50), point(0.49, 0), point(1, 0)]
        let edge = UIBezierPath(); edge.move(to: points[0]); points.dropFirst().forEach { edge.addLine(to: $0) }
        let wing = UIBezierPath(cgPath: edge.cgPath)
        wing.close()
        if let tint = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                 colors: [accent.withAlphaComponent(0.12).cgColor,
                                          accent.withAlphaComponent(0.06).cgColor,
                                          accent.withAlphaComponent(0).cgColor] as CFArray,
                                 locations: [0, 0.45, 1]) {
            context.saveGState()
            context.addPath(wing.cgPath); context.clip()
            context.drawLinearGradient(tint, start: point(0.05, 0.5), end: point(1, 0.5), options: [])
            context.restoreGState()
        }
        glow(center: point(0.52, 0.61), radius: frame.width * 0.68, color: accent, alpha: 0.13, context: context)
        edge.lineJoinStyle = .round; edge.lineCapStyle = .round
        edge.lineWidth = max(2, unit * 0.015)
        accent.withAlphaComponent(0.24).setStroke(); edge.stroke()
        edge.lineWidth = max(1, unit * 0.006)
        accent.withAlphaComponent(0.86).setStroke(); edge.stroke()
        let length = zip(points, points.dropFirst()).reduce(CGFloat.zero) { sum, pair in
            sum + hypot(pair.1.x - pair.0.x, pair.1.y - pair.0.y)
        }
        if let level = metric?.level, level > 0 {
            var remaining = length * CGFloat(level)
            let progress = UIBezierPath(); progress.move(to: points[0])
            for (a, b) in zip(points, points.dropFirst()) {
                let segment = hypot(b.x - a.x, b.y - a.y)
                let ratio = min(remaining / segment, 1)
                progress.addLine(to: CGPoint(x: a.x + (b.x - a.x) * ratio, y: a.y + (b.y - a.y) * ratio))
                remaining -= segment
                if remaining <= 0 { break }
            }
            progress.lineJoinStyle = .round; progress.lineCapStyle = .round
            progress.lineWidth = max(2, unit * 0.012); accent.setStroke(); progress.stroke()
        }
        if !compact {
            let count = 8
            for i in 0...count {
                let y = CGFloat(i) / CGFloat(count)
                let edgeX = 0.05 + (y < 0.5 ? 0.44 : 0.42) * abs(y - 0.5) * 2
                let mark = UIBezierPath(); mark.move(to: point(edgeX, y)); mark.addLine(to: point(edgeX + 0.08, y))
                accent.withAlphaComponent(0.62).setStroke(); mark.lineWidth = max(1, unit * 0.003); mark.stroke()
                if i.isMultiple(of: 2), ticks.indices.contains(count / 2 - i / 2) {
                    let p = point(edgeX, y)
                    let box = CGRect(x: p.x - frame.width * 0.31 - 3, y: p.y - unit * 0.023,
                                     width: frame.width * 0.31, height: unit * 0.046)
                    text(ticks[count / 2 - i / 2], in: box, size: unit * 0.031, weight: .semibold,
                         color: accent.withAlphaComponent(0.9), alignment: .right)
                }
            }
        }
        guard let metric else { return }
        // Keep the readouts outboard of the brightest map area; do not mask navigation cards with a solid panel.
        let digits = CGRect(x: frame.minX + frame.width * 0.15,
                            y: frame.minY + frame.height * (compact ? 0.10 : 0.36),
                            width: frame.width * 0.70, height: frame.height * (compact ? 0.55 : 0.24))
        text(metric.value, in: digits, size: min(digits.height * 0.85, unit * (mirrored ? 0.105 : 0.17)),
             weight: .heavy, color: .white, glow: navigationBackground)
        let caption = CGRect(x: digits.minX, y: digits.maxY, width: digits.width, height: frame.height * 0.22)
        text(metric.label, in: caption, size: unit * 0.037, weight: .semibold, color: accent, glow: navigationBackground)
    }

    private static func denormalize(_ frame: CGRect, in rect: CGRect) -> CGRect {
        CGRect(x: rect.minX + frame.minX * rect.width, y: rect.minY + frame.minY * rect.height,
               width: frame.width * rect.width, height: frame.height * rect.height)
    }

    private static func sampleMap(in source: CGRect, dock: CGFloat, sidebarOnRight: Bool, example: MapExample, context: CGContext) {
        let compact = DashboardMapLayout.isCompact(source.size)
        // Model a normal dock before applying the selected crop, just like the incoming frame.
        let map = CGRect(x: source.minX + (sidebarOnRight ? 0 : dock), y: source.minY,
                         width: source.width - dock, height: source.height)
        if dock > 0 {
            fill(navigationBackground, in: source)
            let x = sidebarOnRight ? source.maxX - dock / 2 : source.minX + dock / 2
            for (index, color) in [UIColor.systemBlue, .systemGreen, .systemPink].enumerated() {
                let side = min(dock * 0.54, map.height * 0.09)
                let icon = UIBezierPath(roundedRect: CGRect(x: x - side / 2, y: map.minY + map.height * (0.30 + CGFloat(index) * 0.14),
                                                            width: side, height: side), cornerRadius: side * 0.24)
                color.setFill(); icon.fill()
            }
        }
        context.saveGState(); context.clip(to: map)
        defer { context.restoreGState() }
        let light = example == .route
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: map.minX + x * map.width, y: map.minY + y * map.height) }
        func stroke(_ points: [CGPoint], color: UIColor, width: CGFloat) {
            guard let first = points.first else { return }
            let street = UIBezierPath(); street.move(to: first); points.dropFirst().forEach { street.addLine(to: $0) }
            street.lineCapStyle = .round; street.lineJoinStyle = .round; street.lineWidth = width
            color.setStroke(); street.stroke()
        }
        fill(light ? UIColor(red: 0.88, green: 0.92, blue: 0.90, alpha: 1)
                   : UIColor(red: 0.045, green: 0.09, blue: 0.14, alpha: 1), in: map)
        let water = light ? UIColor(red: 0.70, green: 0.85, blue: 0.90, alpha: 1)
                          : UIColor(red: 0.04, green: 0.20, blue: 0.25, alpha: 1)
        let road = light ? UIColor(white: 0.99, alpha: 0.88) : UIColor(red: 0.27, green: 0.37, blue: 0.49, alpha: 1)
        stroke([p(-0.03, 0.18), p(0.36, 0.30), p(0.67, 0.32), p(1.02, 0.55)], color: water, width: map.height * 0.21)
        for i in 0..<6 {
            let x = CGFloat(i) * 0.21
            stroke([p(x - 0.17, 0.01), p(x - 0.03, 0.32), p(x + 0.095, 0.53), p(x + 0.015, 1.03)],
                   color: road, width: max(1, map.height * (light ? 0.019 : 0.008)))
        }
        stroke([p(-0.01, 0.48), p(0.35, 0.58), p(0.66, 0.78), p(1.03, 0.85)], color: road, width: map.height * 0.036)
        let guide = [p(0.52, 1.03), p(0.64, 0.73), p(0.70, 0.37), p(0.81, 0.23), p(1.02, 0.22)]
        let route = UIColor(red: 0.12, green: 0.68, blue: 0.47, alpha: 1)
        if light {
            stroke(guide, color: UIColor(white: 0.26, alpha: 1), width: map.height * 0.082)
            stroke(guide, color: route, width: map.height * 0.035)
        } else {
            stroke(guide, color: road, width: map.height * 0.032)
        }
        let marker = p(0.64, 0.73), radius = map.height * 0.041
        UIColor.white.setFill()
        UIBezierPath(ovalIn: CGRect(x: marker.x - radius, y: marker.y - radius, width: radius * 2, height: radius * 2)).fill()
        let arrow = UIBezierPath()
        arrow.move(to: CGPoint(x: marker.x, y: marker.y - radius * 0.74))
        arrow.addLine(to: CGPoint(x: marker.x + radius * 0.60, y: marker.y + radius * 0.54))
        arrow.addLine(to: CGPoint(x: marker.x, y: marker.y + radius * 0.27))
        arrow.addLine(to: CGPoint(x: marker.x - radius * 0.60, y: marker.y + radius * 0.54)); arrow.close()
        (light ? route : UIColor.systemBlue).setFill(); arrow.fill()
        if light {
            func card(_ frame: CGRect) {
                UIColor(red: 0.11, green: 0.16, blue: 0.21, alpha: 0.93).setFill()
                UIBezierPath(roundedRect: frame, cornerRadius: map.height * 0.027).fill()
            }
            let width = compact ? 0.53 : 0.36
            let turn = denormalize(CGRect(x: 0.055, y: 0.075, width: width, height: 0.21), in: map)
            card(turn)
            let headline = CGRect(x: turn.minX, y: turn.minY + turn.height * 0.08, width: turn.width, height: turn.height * 0.53)
            text("↱ 350 m", in: headline, size: map.height * 0.073, weight: .heavy, color: .white)
            let hint = CGRect(x: turn.minX, y: headline.maxY, width: turn.width, height: turn.height * 0.30)
            text(CWL("前方路口右转"), in: hint, size: map.height * 0.042, weight: .semibold, color: .white)
            let eta = denormalize(CGRect(x: 0.055, y: 0.81, width: width, height: 0.12), in: map)
            card(eta)
            text("10:22  ·  13.6 km", in: eta, size: map.height * 0.043, weight: .semibold, color: .white)
        }
    }

    // MARK: 公共绘制

    private static func speedBlock(_ readout: DashboardReadout, in rect: CGRect,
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
        statRow(readout, in: rect,
                valueColor: textColor, labelColor: dim, top: rect.height * 0.76)
    }

    private static func statRow(_ readout: DashboardReadout, in rect: CGRect,
                                valueColor: UIColor, labelColor: UIColor,
                                top: CGFloat) {
        let height = min(rect.height * 0.16, rect.height - top - rect.height * 0.02)
        guard height > 6 else { return }
        let width = rect.width / CGFloat(readout.footer.count)
        for (index, column) in readout.footer.enumerated() {
            guard let column else { continue }
            let frame = CGRect(x: rect.minX + width * CGFloat(index), y: top,
                               width: width, height: height)
            text(column.label, in: CGRect(x: frame.minX + 3, y: frame.minY, width: frame.width - 6, height: height * 0.42),
                 size: max(6, height * 0.32), weight: .medium, color: labelColor)
            text(column.value, in: CGRect(x: frame.minX + 3, y: frame.midY, width: frame.width - 6, height: height * 0.55),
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
        // A small inset avoids "0.00…" when glyph rounding lands just over the slot width.
        let usable = max(1, rect.width - 2)
        let font = measured > usable ? base.withSize(max(minimum, base.pointSize * usable / measured)) : base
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
