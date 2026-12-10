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
    /// Conservative bounds for just the current digits/progress (including strokes and glow).
    /// Painting the same scene into this tile also preserves map alpha and ordering.
    static func speedRegion(of readout: DashboardReadout, in rect: CGRect) -> CGRect {
        switch readout.skin {
        case .navigation:
            let compact = DashboardMapLayout.isCompact(rect.size)
            let wing = denormalize(compact ? DashboardMapLayout.compactWing : DashboardMapLayout.wideWing, in: rect)
            let pad = max(8, min(rect.height, rect.width) * 0.07)
            return wing.insetBy(dx: -pad, dy: -pad)
        case .sport:
            if let art = DashboardSportArtwork.bundled, let wing = art.wings.first {
                let stage = DashboardSportLayout.stage(in: rect, showsMap: readout.showsMap)
                let meter = (wing.outer + wing.inner).reduce(CGRect.null) { bounds, point in
                    bounds.union(CGRect(x: point[0], y: point[1], width: 1, height: 1))
                }
                let label = CGRect(x: wing.readout[0], y: wing.readout[1], width: wing.readout[2], height: wing.readout[3])
                let tile = meter.union(label).insetBy(dx: -9, dy: -9)
                let x = stage.width / art.canvas.width, y = stage.height / art.canvas.height
                return CGRect(x: stage.minX + (tile.minX - art.canvas.minX) * x,
                              y: stage.minY + (tile.minY - art.canvas.minY) * y,
                              width: tile.width * x, height: tile.height * y).insetBy(dx: -2, dy: -2)
            }
            fallthrough // Missing artwork is drawn with the track layout.
        case .neon, .track, .minimal:
            return CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height * 0.72)
        case .race:
            let radius = min(rect.height * 0.34, rect.width * 0.29)
            let extent = radius * 1.45 + 3
            return CGRect(x: rect.midX - extent, y: rect.height * 0.55 - extent,
                          width: 2 * extent, height: 2 * extent)
        }
    }

    static func previewImage(configuration: DashboardSkinConfiguration, size: CGSize, units: RideUnitSystem,
                             navigation: NavigationPreview? = nil) -> UIImage {
        let telemetry = TelemetryReadout(speed: configuration.skin == .sport ? 0 : 68, peakSpeed: 92, lean: 12.4, signedLean: 12.4, gForce: 0.31,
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

    private static let sportBlue = sportColor(0x2e9dff)
    private static let sportRed = sportColor(0xff273a)
    private static let sportDim = sportColor(0xb6d1eb)
    private static let sportGlass = sportGradient([0x0c1729, 0x070e1a, 0x091321], stops: [0, 0.48, 1])
    private static let sportFacets = sportGradient([0x184582, 0x133b73, 0x125da6, 0x15447d], stops: [0, 0.42, 0.77, 1])
    private static let sportStripes = [sportGradient([0x3e9fff, 0x1b80e7, 0x1b80e7], alphas: [0.8, 0.62, 0], stops: [0, 0.43, 0.89]),
                                       sportGradient([0xe42d71, 0xec254c, 0xec254c], alphas: [0.71, 0.76, 0], stops: [0, 0.44, 0.85])]
    private static let sportFills = [sportGradient([0x1b53a1, 0x1085e8, 0x57d9ff], stops: [0, 0.56, 1]),
                                     sportGradient([0xa50921, 0xf42b38, 0xff3040], stops: [0, 0.53, 1])]
    private static let sportGrooves = [sportGradient([0x143056, 0x122746, 0x114f83], stops: [0, 0.45, 1]),
                                       sportGradient([0x4a101e, 0x2e1021, 0x6e1422], stops: [0, 0.45, 1])]
    private static let sportFooterGradients = [sportGradient([0x184671, 0x10243d], stops: [0, 1]),
                                               sportGradient([0x364864, 0x1a263b], stops: [0, 1]),
                                               sportGradient([0x672737, 0x311620], stops: [0, 1])]
    private static let sportFooterAccents = [sportColor(0x64caff), sportColor(0xc4d7ed), sportColor(0xff6875)]

    private static func sportColor(_ rgb: UInt32, alpha: CGFloat = 1) -> UIColor {
        UIColor(red: CGFloat((rgb >> 16) & 255) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
                blue: CGFloat(rgb & 255) / 255, alpha: alpha)
    }

    private static func sportGradient(_ colors: [UInt32], alphas: [CGFloat]? = nil, stops: [CGFloat]) -> CGGradient? {
        let stopsColors = colors.enumerated().map { sportColor($0.element, alpha: alphas?[$0.offset] ?? 1).cgColor }
        return CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: stopsColors as CFArray, locations: stops)
    }

    private static func drawSport(_ readout: DashboardReadout, in rect: CGRect, context: CGContext,
                                  mapPicture: CGRect?, drawExample: ((CGRect) -> Void)?) {
        fill(navigationBackground, in: rect)
        guard let art = DashboardSportArtwork.bundled else {
            drawTrack(readout, in: rect, context: context)
            return
        }
        let compact = DashboardMapLayout.isCompact(rect.size)
        let stage = DashboardSportLayout.stage(in: rect, showsMap: readout.showsMap)
        let canvas = art.canvas
        func insideStage(_ draw: () -> Void) {
            context.saveGState()
            context.translateBy(x: stage.minX, y: stage.minY)
            context.scaleBy(x: stage.width / canvas.width, y: stage.height / canvas.height)
            context.translateBy(x: -canvas.minX, y: -canvas.minY)
            draw()
            context.restoreGState()
        }
        let mapBehindWings = mapPicture != nil && !compact
        if let mapPicture {
            DashboardSportMapBackdrop.draw(in: mapPicture, context: context,
                                           gauges: mapBehindWings ? (stage, art) : nil, sample: drawExample)
        } else {
            insideStage { drawSportFace(art, context: context) }
        }
        insideStage {
            let speed = DashboardMetric(label: readout.speedUnit, value: readout.speedText, level: readout.speedRatio)
            sportWing(art.wings[0], art: art, metric: speed, ticks: readout.speedTicks, side: 0, danger: readout.speedBarDanger,
                      compact: compact, mapBehindWings: mapBehindWings, context: context)
            sportWing(art.wings[1], art: art, metric: readout.secondary, ticks: readout.secondaryTicks, side: 1, danger: false,
                      compact: compact, mapBehindWings: mapBehindWings, context: context)
        }

        let footer = DashboardSportLayout.footer(in: rect, showsMap: readout.showsMap)
        for (index, metric) in readout.footer.enumerated() {
            let tile = DashboardSportLayout.footerTile(at: index, in: footer), height = tile.height
            let outline = sportPath(art.footerShapes[index].map {
                CGPoint(x: tile.minX + tile.width * $0[0], y: tile.minY + height * $0[1])
            }, closed: true)
            sportFill(outline, gradient: sportFooterGradients[index], color: navigationBackground,
                      start: CGPoint(x: tile.midX, y: tile.minY), end: CGPoint(x: tile.midX, y: tile.maxY), context: context)
            let accentY = tile.minY + height * 0.068
            let accent = sportPath([CGPoint(x: tile.minX + tile.width * 0.30, y: accentY),
                                    CGPoint(x: tile.maxX - tile.width * 0.30, y: accentY)])
            sportStroke(accent, width: max(1, height * 0.04), color: sportFooterAccents[index])
            guard let metric else { continue }
            let textX = tile.minX + tile.width * 0.13, textWidth = tile.width * 0.74
            let label = CGRect(x: textX, y: tile.minY + height * 0.14, width: textWidth, height: height * 0.29)
            let value = CGRect(x: textX, y: tile.minY + height * 0.42, width: textWidth, height: height * 0.53)
            text(metric.label, in: label, size: min(height * 0.27, textWidth * 0.20), weight: .semibold, color: sportDim)
            text(metric.value, in: value, size: min(height * 0.46, textWidth * 0.31), weight: .heavy, color: .white)
        }
    }

    private static func drawSportFace(_ art: DashboardSportArtwork, context: CGContext) {
        let vertStart = CGPoint(x: 0, y: 42), vertEnd = CGPoint(x: 0, y: 400)
        sportFill(sportPath(DashboardSportLayout.vertices(art.shell), closed: true), gradient: sportGlass, color: navigationBackground,
                  start: vertStart, end: vertEnd, context: context)
        for contour in art.facets {
            let tile = sportPath(DashboardSportLayout.vertices(contour), closed: true)
            sportFill(tile, gradient: sportFacets, color: sportColor(0x154883),
                      start: CGPoint(x: 480, y: 77), end: CGPoint(x: 537, y: 370), context: context)
        }
        for contour in art.slivers {
            sportColor(0x091632, alpha: 0.20).setFill()
            sportPath(DashboardSportLayout.vertices(contour), closed: true).fill()
        }
        for (index, contour) in art.stripes.enumerated() {
            sportFill(sportPath(DashboardSportLayout.vertices(contour), closed: true), gradient: sportStripes[index],
                      color: index == 0 ? sportBlue : sportRed, start: CGPoint(x: 0, y: 80), end: CGPoint(x: 0, y: 355), context: context)
        }
        for contour in art.etching {
            sportStroke(sportPath(DashboardSportLayout.vertices(contour)), width: 1.35, color: sportColor(0x69acdf, alpha: 0.25))
        }
    }

    private static func sportWing(_ wing: DashboardSportArtwork.Wing, art: DashboardSportArtwork,
                                  metric: DashboardMetric?, ticks: [String], side: Int, danger: Bool, compact: Bool,
                                  mapBehindWings: Bool, context: CGContext) {
        let layout = DashboardSportLayout.self
        let outer = layout.vertices(wing.outer), inner = layout.vertices(wing.inner)
        let left = side == 0
        let accent = left ? sportBlue : sportRed
        let light = left ? sportColor(0x79dfff) : sportColor(0xff6370)
        let axisTop = CGPoint(x: 0, y: outer[2].y), axisBottom = CGPoint(x: 0, y: outer[0].y)
        let endX = mapBehindWings ? layout.mapFloorX(in: art.canvas, left: left) : wing.floor[0]
        let spill = layout.vertices(wing.spill)
        let spillShape = mapBehindWings ? spill.map { point in
            CGPoint(x: left ? min(point.x, endX) : max(point.x, endX), y: point.y)
        } : spill
        accent.withAlphaComponent(0.20).setFill()
        sportPath(spillShape, closed: true).fill()
        let groove = sportPath(outer + inner.reversed(), closed: true)
        sportFill(groove, gradient: sportGrooves[side], color: accent.withAlphaComponent(0.23),
                  start: axisTop, end: axisBottom, context: context)

        let level = layout.fraction(metric?.level ?? 0)
        if level > 0 {
            let face = layout.edge(to: level, along: outer) + layout.edge(to: level, along: inner).reversed()
            sportFill(sportPath(face, closed: true), gradient: sportFills[side], color: accent,
                      start: axisTop, end: axisBottom, context: context)
        }
        let roof = CGPoint(x: wing.roof[0], y: wing.roof[1]), floor = CGPoint(x: endX, y: wing.floor[1])
        let outerRail = sportPath([roof] + outer.reversed() + [floor])
        let innerRail = sportPath([roof] + inner.reversed() + [floor])
        sportStroke(outerRail, width: 15, color: accent.withAlphaComponent(0.07))
        sportStroke(outerRail, width: 9, color: accent.withAlphaComponent(0.23))
        sportStroke(outerRail, width: 5, color: accent)
        sportStroke(outerRail, width: 2, color: light.withAlphaComponent(0.76))
        sportStroke(innerRail, width: 2.6, color: light.withAlphaComponent(0.79))

        let tickWidth: CGFloat = 7, rightEdge = art.canvas.maxX
        for (index, tick) in ticks.enumerated() {
            let position = layout.point(at: CGFloat(index) / CGFloat(max(1, ticks.count - 1)), along: outer)
            let sign: CGFloat = left ? -1 : 1
            let anchor = position.x + sign * (tickWidth + 8)
            let width = min(76, left ? anchor - 3 : rightEdge - anchor - 3)
            let tickLine = sportPath([CGPoint(x: position.x + sign * 2, y: position.y),
                                      CGPoint(x: position.x + sign * (tickWidth + 2), y: position.y)])
            sportStroke(tickLine, width: 1.6, color: light.withAlphaComponent(0.64))
            guard !tick.isEmpty, !compact || index.isMultiple(of: 2) else { continue }
            let box = CGRect(x: left ? anchor - width : anchor, y: position.y - 9, width: width, height: 18)
            if !left || !sportDigits(tick, in: box, art: art, alignment: .right, color: sportDim) {
                text(tick, in: box, size: 20, weight: .heavy, color: left ? sportDim : light, alignment: left ? .right : .left)
            }
        }
        guard let metric else { return }
        if metric.level != nil {
            let a = layout.point(at: level, along: outer), b = layout.point(at: level, along: inner)
            let marker = sportPath([a, b])
            sportStroke(marker, width: 7, color: navigationBackground)
            sportStroke(marker, width: 3.8, color: .white)
        }
        let box = CGRect(x: wing.readout[0], y: wing.readout[1], width: wing.readout[2], height: wing.readout[3])
        let legend = CGRect(x: wing.legend[0], y: wing.legend[1], width: wing.legend[2], height: wing.legend[3])
        let valueColor = danger ? sportRed : UIColor.white
        text(metric.label, in: legend, size: 16, weight: .medium, color: light, alignment: left ? .left : .right)
        if !left || !sportDigits(metric.value, in: box.insetBy(dx: 0, dy: 3), art: art, alignment: .center, color: valueColor) {
            text(metric.value, in: box, size: left ? 44 : 39, weight: .heavy, color: valueColor)
        }
        if left {
            text(metric.label, in: CGRect(x: box.minX, y: box.maxY + 1, width: box.width, height: 20),
                 size: 16, weight: .medium, color: sportDim)
        }
    }

    /// Extended, bevelled numerals, in particular the large squared-off zero from the reference.
    private static func sportDigits(_ value: String, in rect: CGRect, art: DashboardSportArtwork,
                                    alignment: NSTextAlignment, color: UIColor) -> Bool {
        let digits = value.compactMap(\.wholeNumberValue)
        guard !digits.isEmpty, digits.count == value.count, digits.allSatisfy({ art.digitMasks.indices.contains($0) }) else { return false }
        let count = CGFloat(digits.count)
        let width = min(rect.height * 1.27, rect.width / (count + (count - 1) * 0.13))
        let height = min(rect.height, width / 1.12)
        let gap = width * 0.13, total = width * count + gap * (count - 1)
        let firstX = alignment == .right ? rect.maxX - total : rect.midX - total / 2
        for (index, digit) in digits.enumerated() {
            let origin = CGPoint(x: firstX + CGFloat(index) * (width + gap), y: rect.midY - height / 2)
            let contours: [DashboardSportArtwork.Contour]
            if digit == 0 { contours = art.zero }
            else if digit == 1 { contours = [art.one] }
            else {
                contours = art.segments.enumerated().compactMap { ordinal, points in
                    (art.digitMasks[digit] & (1 << ordinal)) != 0 ? points : nil
                }
            }
            let glyph = UIBezierPath()
            for contour in contours {
                glyph.append(sportPath(contour.map { CGPoint(x: origin.x + width * $0[0], y: origin.y + height * $0[1]) }, closed: true))
            }
            glyph.usesEvenOddFillRule = digit == 0
            color.setFill(); glyph.fill()
        }
        return true
    }

    private static func sportPath(_ points: [CGPoint], closed: Bool = false) -> UIBezierPath {
        let path = UIBezierPath()
        if let first = points.first {
            path.move(to: first)
            for point in points.dropFirst() { path.addLine(to: point) }
            if closed { path.close() }
        }
        return path
    }

    private static func sportStroke(_ path: UIBezierPath, width: CGFloat, color: UIColor) {
        path.lineWidth = width
        path.lineJoinStyle = .round
        path.lineCapStyle = .round
        color.setStroke(); path.stroke()
    }

    private static func sportFill(_ path: UIBezierPath, gradient: CGGradient?, color: UIColor,
                                  start: CGPoint, end: CGPoint, context: CGContext) {
        guard let gradient else { color.setFill(); path.fill(); return }
        context.saveGState()
        context.addPath(path.cgPath); context.clip()
        context.drawLinearGradient(gradient, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        context.restoreGState()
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
