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
    // Fill from the wing roofs (58 in the artwork) to their floors (368).
    // The video can extend underneath the wings, but never into the footer.
    static let wideCenter = CGRect(x: 0.06, y: 0.074, width: 0.88, height: 0.683)
    // Narrow screens use the available space between the wings and the unchanged cards.
    static let compactCenter = CGRect(x: 0.045, y: 0.45, width: 0.91, height: 0.365)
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
    private static let mapFloorEnd: CGFloat = 0.29

    /// Ends only the decorative horizontal tails; the tapered bands and zero cursors are unchanged.
    static func mapFloorX(in canvas: CGRect, left: Bool) -> CGFloat {
        canvas.minX + canvas.width * (left ? mapFloorEnd : 1 - mapFloorEnd)
    }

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
        "footerTileGap": Double(footerTileGap), "mapFloorEnd": Double(mapFloorEnd),
        "mapBackdrop": DashboardSportMapBackdrop.browserSpec,
    ]

    static func coordinates(_ rect: CGRect) -> [Double] {
        [rect.minX, rect.minY, rect.width, rect.height].map { Double($0) }
    }
}

/// Seamless edges, with no frame and no tint across the center of the video.
/// This is drawn in the existing cached HUD, not applied as a video filter.
enum DashboardSportMapBackdrop {
    private static let sideFeather: CGFloat = 0.17
    private static let verticalFeather: CGFloat = 0.024
    private static let readoutRadiusX: CGFloat = 0.185
    private static let readoutRadiusY: CGFloat = 0.22
    static let browserSpec = ["sideFeather": Double(sideFeather), "verticalFeather": Double(verticalFeather),
                              "readoutRadiusX": Double(readoutRadiusX), "readoutRadiusY": Double(readoutRadiusY)]

    private static let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    private static func color(alpha: CGFloat) -> CGColor {
        CGColor(colorSpace: space, components: [6.0 / 255, 10.0 / 255, 17.0 / 255, alpha])!
    }
    private static func gradient(_ stops: [CGFloat], _ opacity: [CGFloat]) -> CGGradient? {
        CGGradient(colorsSpace: space, colors: opacity.map { color(alpha: $0) } as CFArray, locations: stops)
    }
    private static let edge = gradient([0, 0.22, 0.57, 1], [1, 0.79, 0.31, 0])
    private static let readoutShade = gradient([0, 0.55, 0.84, 1], [0.92, 0.88, 0.38, 0])

    static func draw(in picture: CGRect, context: CGContext, gauges: (stage: CGRect, art: DashboardSportArtwork)? = nil,
                     sample: ((CGRect) -> Void)? = nil) {
        guard !picture.isEmpty, context.boundingBoxOfClipPath.intersects(picture) else { return }
        context.saveGState()
        defer { context.restoreGState() }
        context.clip(to: picture)
        if let sample { sample(picture) } else { context.clear(picture) }

        if let edge {
            let r = picture, dx = r.width * sideFeather, dy = r.height * verticalFeather
            // Keep the first fraction of a pixel opaque so video resampling cannot expose a seam.
            let seal = min(0.5, min(dx, dy) * 0.1)
            let sides = [(CGPoint(x: r.minX + seal, y: r.midY), CGPoint(x: r.minX + dx, y: r.midY)),
                         (CGPoint(x: r.maxX - seal, y: r.midY), CGPoint(x: r.maxX - dx, y: r.midY)),
                         (CGPoint(x: r.midX, y: r.minY + seal), CGPoint(x: r.midX, y: r.minY + dy)),
                         (CGPoint(x: r.midX, y: r.maxY - seal), CGPoint(x: r.midX, y: r.maxY - dy))]
            for (start, end) in sides {
                context.drawLinearGradient(edge, start: start, end: end, options: [.drawsBeforeStartLocation])
            }
        }
        // Keep light maps from washing out the readouts. The shade is local to each readout,
        // leaving the map's center, upper navigation instructions and lower arrival card clear.
        if let gauges, let readoutShade {
            let (stage, art) = gauges, canvas = art.canvas
            for (side, wing) in art.wings.enumerated() {
                let b = wing.readout
                let outerX = b[0] + (side == 0 ? 0 : b[2])
                context.saveGState()
                context.translateBy(x: stage.minX + stage.width * (outerX - canvas.minX) / canvas.width,
                                    y: stage.minY + stage.height * (b[1] + b[3] / 2 - canvas.minY) / canvas.height)
                context.scaleBy(x: stage.width * readoutRadiusX, y: stage.height * readoutRadiusY)
                context.drawRadialGradient(readoutShade, startCenter: .zero, startRadius: 0,
                                           endCenter: .zero, endRadius: 1, options: [])
                context.restoreGState()
            }
        }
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
