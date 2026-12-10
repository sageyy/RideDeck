import CoreGraphics
import Foundation

/// Vector paths in reference-canvas coordinates, shared by UIKit and both receiver languages.
struct DashboardSportArtwork: Decodable {
    typealias Contour = [[CGFloat]]

    struct Wing: Decodable {
        let outer: Contour
        let inner: Contour
        let roof: [CGFloat]
        let floor: [CGFloat]
        let spill: Contour
        let readout: [CGFloat]
        let legend: [CGFloat]
    }

    let viewBox: [CGFloat]
    let shell: Contour
    let facets: [Contour]
    let slivers: [Contour]
    let stripes: [Contour]
    let etching: [Contour]
    let wings: [Wing]
    let footerShapes: [Contour]
    let segments: [Contour]
    let zero: [Contour]
    let one: Contour
    let digitMasks: [Int]

    /// Trim the unused canvas above the legends without altering any contour coordinates.
    var canvas: CGRect { CGRect(x: viewBox[0], y: viewBox[1], width: viewBox[2], height: viewBox[3]) }

    private static let bundledData = Bundle.main.url(forResource: "SportCockpit", withExtension: "json")
        .flatMap { try? Data(contentsOf: $0) }
    static let bundled = bundledData.flatMap { try? JSONDecoder().decode(Self.self, from: $0) }
    static let browserJSON = bundledData.flatMap { String(data: $0, encoding: .utf8) } ?? "null"
}

enum DashboardSportLayout {
    // Viewports for the picture, not the bezel. Leave room outside the fitted
    // video for the chamfers without touching the readouts or the footer.
    static let wideCenter = CGRect(x: 0.325, y: 0.168, width: 0.35, height: 0.39)
    static let compactCenter = CGRect(x: 0.075, y: 0.466, width: 0.85, height: 0.31)
    static let wideStage = CGRect(x: 0, y: 0.012, width: 1, height: 0.802)
    static let compactStage = CGRect(x: 0, y: 0.024, width: 1, height: 0.746)
    static let compactMapStage = CGRect(x: 0, y: 0.024, width: 1, height: 0.418)
    static let wideFooter = CGRect(x: 0.20, y: 0.836, width: 0.60, height: 0.14)
    static let compactFooter = CGRect(x: 0.055, y: 0.792, width: 0.89, height: 0.158)
    static let compactMapFooter = CGRect(x: 0.055, y: 0.824, width: 0.89, height: 0.15)
    static let compactArtHeightPerWidth: CGFloat = 0.56
    static let compactStageTopBias: CGFloat = 0.20
    static let compactFooterHeightPerWidth: CGFloat = 0.16
    static let compactFooterGap: CGFloat = 0.022
    static let footerTileGap: CGFloat = 0.034

    static func resolve(_ rect: CGRect, in bounds: CGRect) -> CGRect {
        CGRect(x: bounds.minX + rect.minX * bounds.width, y: bounds.minY + rect.minY * bounds.height,
               width: rect.width * bounds.width, height: rect.height * bounds.height)
    }

    static func stage(in bounds: CGRect, showsMap: Bool) -> CGRect {
        guard DashboardMapLayout.isCompact(bounds.size) else { return resolve(wideStage, in: bounds) }
        let frame = resolve(showsMap ? compactMapStage : compactStage, in: bounds)
        let height = min(frame.height, frame.width * compactArtHeightPerWidth)
        let y = frame.minY + (frame.height - height) * compactStageTopBias
        return CGRect(x: frame.minX, y: y, width: frame.width, height: height)
    }

    static func footer(in bounds: CGRect, showsMap: Bool) -> CGRect {
        guard DashboardMapLayout.isCompact(bounds.size) else { return resolve(wideFooter, in: bounds) }
        let frame = resolve(showsMap ? compactMapFooter : compactFooter, in: bounds)
        let height = min(frame.height, bounds.width * compactFooterHeightPerWidth)
        let y = showsMap ? frame.minY : stage(in: bounds, showsMap: false).maxY + bounds.height * compactFooterGap
        return CGRect(x: frame.minX, y: y, width: frame.width, height: height)
    }

    static func footerTile(at index: Int, in footer: CGRect) -> CGRect {
        let count = CGFloat(DashboardSlot.footer.count)
        let gap = footer.width * footerTileGap
        let width = (footer.width - (count - 1) * gap) / count
        return CGRect(x: footer.minX + CGFloat(index) * (width + gap), y: footer.minY,
                      width: width, height: footer.height)
    }

    static func fraction(_ value: Double) -> CGFloat { value.isFinite ? CGFloat(min(1, max(0, value))) : 0 }

    static func vertices(_ contour: DashboardSportArtwork.Contour) -> [CGPoint] {
        contour.map { CGPoint(x: $0[0], y: $0[1]) }
    }

    /// Sample a side of the tapered band from its zero line to the roof. Both edges use the
    /// same fraction of their height, so the moving white cursor always spans the band.
    static func point(at fraction: CGFloat, along points: [CGPoint]) -> CGPoint {
        let base = points[0], elbow = points[1], peak = points[2]
        let y = base.y + (peak.y - base.y) * fraction
        let (a, b) = y >= elbow.y ? (base, elbow) : (elbow, peak)
        let ratio = (y - a.y) / (b.y - a.y)
        return CGPoint(x: a.x + (b.x - a.x) * ratio, y: y)
    }

    static func edge(to fraction: CGFloat, along points: [CGPoint]) -> [CGPoint] {
        let tip = point(at: fraction, along: points)
        return tip.y < points[1].y ? [points[0], points[1], tip] : [points[0], tip]
    }

    static let browserSpec: [String: Any] = [
        "wideStage": coordinates(wideStage), "compactStage": coordinates(compactStage),
        "compactMapStage": coordinates(compactMapStage), "footer": coordinates(wideFooter),
        "compactFooter": coordinates(compactFooter), "compactMapFooter": coordinates(compactMapFooter),
        "minAspect": DashboardMapLayout.minimumWideAspect,
        "compactArtHeightPerWidth": Double(compactArtHeightPerWidth), "compactStageTopBias": Double(compactStageTopBias),
        "compactFooterHeightPerWidth": Double(compactFooterHeightPerWidth), "compactFooterGap": Double(compactFooterGap),
        "footerTileGap": Double(footerTileGap), "mapHUD": DashboardSportMapHUD.browserSpec,
    ]

    static func coordinates(_ rect: CGRect) -> [Double] {
        [rect.minX, rect.minY, rect.width, rect.height].map { Double($0) }
    }
}

/// The HUD surrounds the aspect-fitted picture, not the maximum viewport.
/// Chamfers are outside the picture so turn cards and lane guidance keep all their pixels.
/// Drawn into the existing HUD bitmap; no image processing on the CarPlay video.
struct DashboardSportMapHUD {
    private static let bezelFraction: CGFloat = 0.046
    private static let chamferRatio: CGFloat = 1.65
    private static let featherFraction: CGFloat = 0.055
    private static let lineRatio: CGFloat = 0.22
    private static let maxLine: CGFloat = 1.15
    private static let glowRatio: CGFloat = 4.5
    static let browserSpec = ["bezel": Double(bezelFraction), "chamfer": Double(chamferRatio),
                              "feather": Double(featherFraction), "lineRatio": Double(lineRatio),
                              "maxLine": Double(maxLine), "glowRatio": Double(glowRatio)]

    let picture: CGRect
    private var unit: CGFloat { min(picture.width, picture.height) }
    private var bezel: CGFloat { unit * Self.bezelFraction }
    private var line: CGFloat { min(Self.maxLine, bezel * Self.lineRatio) }
    var frame: CGRect { picture.insetBy(dx: -bezel, dy: -bezel) }
    var paintBounds: CGRect {
        let spread = line * Self.glowRatio / 2
        return frame.insetBy(dx: -spread, dy: -spread)
    }

    var outline: [CGPoint] {
        let r = frame, cut = bezel * Self.chamferRatio
        return [CGPoint(x: r.minX + cut, y: r.minY), CGPoint(x: r.maxX - cut, y: r.minY),
                CGPoint(x: r.maxX, y: r.minY + cut), CGPoint(x: r.maxX, y: r.maxY - cut),
                CGPoint(x: r.maxX - cut, y: r.maxY), CGPoint(x: r.minX + cut, y: r.maxY),
                CGPoint(x: r.minX, y: r.maxY - cut), CGPoint(x: r.minX, y: r.minY + cut)]
    }

    private var brackets: [[CGPoint]] {
        let r = frame, pad = bezel, cut = pad * Self.chamferRatio
        let corners: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
            (r.minX, r.minY, 1, 1), (r.maxX, r.minY, -1, 1),
            (r.minX, r.maxY, 1, -1), (r.maxX, r.maxY, -1, -1),
        ]
        return corners.map { x, y, dx, dy in
            [CGPoint(x: x, y: y + (cut + pad * 0.72) * dy), CGPoint(x: x, y: y + cut * dy),
             CGPoint(x: x + cut * dx, y: y), CGPoint(x: x + (cut + pad * 1.45) * dx, y: y)]
        }
    }

    private static let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    private static func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ alpha: CGFloat) -> CGColor {
        CGColor(colorSpace: space, components: [r / 255, g / 255, b / 255, alpha])!
    }
    private static let surround = CGGradient(colorsSpace: space, colors: [color(12, 31, 55, 0.92),
        color(5, 14, 27, 0.76), color(6, 21, 40, 0.92)] as CFArray, locations: [0, 0.51, 1])
    private static let tint = color(7, 24, 43, 0.09)
    private static let feather = CGGradient(colorsSpace: space, colors: [0.76, 0.38, 0.10, 0].map { (alpha: CGFloat) in
        color(5, 14, 27, alpha)
    } as CFArray, locations: [0, 0.24, 0.62, 1])
    private static let rimLayers: [(CGFloat, CGColor)] = [
        (glowRatio, color(42, 139, 249, 0.10)), (2.55, color(53, 151, 255, 0.23)),
        (1, color(100, 190, 255, 0.71)),
    ]
    private static let highlight = color(143, 225, 255, 0.91)

    func draw(in context: CGContext, sample: ((CGRect) -> Void)? = nil) {
        // Speed's small animation tile usually doesn't intersect the map HUD.
        guard !picture.isEmpty, context.boundingBoxOfClipPath.intersects(paintBounds) else { return }
        let hull = Self.path(outline, closed: true)
        context.saveGState()
        defer { context.restoreGState() }
        if let surround = Self.surround {
            context.saveGState()
            context.addPath(hull)
            context.addRect(picture)
            context.clip(using: .evenOdd)
            context.drawLinearGradient(surround, start: CGPoint(x: picture.midX, y: frame.minY),
                                       end: CGPoint(x: picture.midX, y: frame.maxY), options: [])
            context.restoreGState()
        }
        context.saveGState()
        context.clip(to: picture)
        if let sample { sample(picture) } else { context.clear(picture) }
        context.setFillColor(Self.tint)
        context.fill(picture)
        if let feather = Self.feather {
            let r = picture, d = unit * Self.featherFraction
            let edges = [(CGPoint(x: r.minX, y: r.midY), CGPoint(x: r.minX + d, y: r.midY)),
                         (CGPoint(x: r.maxX, y: r.midY), CGPoint(x: r.maxX - d, y: r.midY)),
                         (CGPoint(x: r.midX, y: r.minY), CGPoint(x: r.midX, y: r.minY + d)),
                         (CGPoint(x: r.midX, y: r.maxY), CGPoint(x: r.midX, y: r.maxY - d))]
            for (start, end) in edges {
                context.drawLinearGradient(feather, start: start, end: end, options: [])
            }
        }
        context.restoreGState()
        context.setLineJoin(.round)
        context.setLineCap(.round)
        for (width, color) in Self.rimLayers {
            context.setStrokeColor(color)
            context.setLineWidth(line * width)
            context.addPath(hull)
            context.strokePath()
        }
        context.setStrokeColor(Self.highlight)
        context.setLineWidth(line * 1.35)
        for points in brackets { context.addPath(Self.path(points)) }
        context.strokePath()
    }

    private static func path(_ points: [CGPoint], closed: Bool = false) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: points)
        if closed { path.closeSubpath() }
        return path
    }
}

/// Speed bands on the reference were denser below 150. Interpolate between adjacent
/// labeled ticks instead of mapping speed linearly to a visual scale that isn't linear.
enum DashboardSportSpeedScale {
    static let standard = 330
    static let allowed = 30...450
    static let referenceTicks = [0, 30, 60, 90, 120, 150, 210, 270, 330]
    static let divisions = referenceTicks.count - 1

    static func ticks(maximumKPH: Int) -> [Double] {
        referenceTicks.map { Double($0) * Double(maximumKPH) / Double(standard) }
    }

    static func fraction(speedKPH: Double, maximumKPH: Int) -> Double {
        guard allowed.contains(maximumKPH), speedKPH.isFinite else { return 0 }
        let normalized = min(Double(maximumKPH), max(0, speedKPH)) / Double(maximumKPH) * Double(standard)
        let fraction = normalized <= 150 ? normalized / 30 : 5 + (normalized - 150) / 60
        return (fraction / Double(divisions) * 1000).rounded() / 1000
    }
}
