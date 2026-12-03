import Foundation

/// CarPlay source canvas only. The receiver still sends the instrument its negotiated media size.
struct VehicleProjectionLayout: Equatable {
    enum Orientation: String, CaseIterable {
        case automatic, landscape, portrait

        var title: String {
            switch self {
            case .automatic: "自动"
            case .landscape: "横屏"
            case .portrait: "竖屏"
            }
        }
    }

    enum Aspect: String, CaseIterable {
        case automatic, nearSquare = "7:6", square = "1:1", classic = "4:3", photo = "3:2"
        case wide = "16:10", hd = "16:9", tallPhone = "19:9", extraTallPhone = "20:9"
        case cinema = "21:9", panoramic = "32:9", triple = "3:1", quadruple = "4:1"

        /// Ratios use the long edge first; the UI flips the label for portrait.
        var edges: (long: Int, short: Int)? {
            switch self {
            case .automatic: nil
            case .nearSquare: (7, 6)
            case .square: (1, 1)
            case .classic: (4, 3)
            case .photo: (3, 2)
            case .wide: (16, 10)
            case .hd: (16, 9)
            case .tallPhone: (19, 9)
            case .extraTallPhone: (20, 9)
            case .cinema: (21, 9)
            case .panoramic: (32, 9)
            case .triple: (3, 1)
            case .quadruple: (4, 1)
            }
        }

        func title(for orientation: Orientation) -> String {
            guard let edges else { return "自动" }
            return orientation == .portrait ? "\(edges.short):\(edges.long)" : rawValue
        }
    }

    static let orientationKey = "ridedeck.projectionOrientation"
    static let aspectKey = "ridedeck.projectionAspect"
    let orientation: Orientation
    let aspect: Aspect

    init(orientation: Orientation = .automatic, aspect: Aspect = .automatic) {
        self.orientation = orientation; self.aspect = aspect
    }

    init(preferences: [String: Any]) {
        self.init(orientation: Orientation(rawValue: preferences[Self.orientationKey] as? String ?? "") ?? .automatic,
                  aspect: Aspect(rawValue: preferences[Self.aspectKey] as? String ?? "") ?? .automatic)
    }

    func canvas(width: Int, height: Int, maxSide: Int) -> (width: Int, height: Int) {
        // Untouched profiles retain their existing canvas, including an already-portrait instrument.
        guard orientation != .automatic || aspect != .automatic,
              width > 0, height > 0, maxSide >= 320 else { return (width, height) }
        let portrait = orientation == .portrait || (orientation == .automatic && height > width)
        let longest = max(width, height), shortest = min(width, height)
        let edges = aspect.edges ?? (longest, shortest)
        let minEdge = 320.0 // CarPlay's minimum negotiable canvas side.
        // Keep the original source pixel budget. Extreme presets on a small display are limited
        // by the minimum side length instead of multiplying the number of pixels to render.
        let area = min(3840.0 * 2160, max(minEdge * minEdge, Double(width) * Double(height)))
        let limit = Double(maxSide)
        let ratio = min(Double(edges.0) / Double(edges.1), limit / minEdge, area / (minEdge * minEdge))
        let shortEdge = min(limit / ratio, (area / ratio).squareRoot())
        func aligned(_ edge: Double) -> Int { min(maxSide & ~1, max(Int(minEdge), Int((edge + 0.000_001) / 2) * 2)) }
        let short = aligned(shortEdge), long = aligned(shortEdge * ratio)
        return portrait ? (short, long) : (long, short)
    }
}
