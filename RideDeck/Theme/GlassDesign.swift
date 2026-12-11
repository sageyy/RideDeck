import CoreGraphics
import Foundation

/// Persisted choices; keep the legacy light/dark raw values when adding automatic.
enum AppTheme: String, CaseIterable {
    case automatic, light, dark

    init(storedValue: String?) {
        self = Self(rawValue: storedValue ?? "") ?? .automatic
    }

    var title: String {
        switch self {
        case .automatic: return "自动"
        case .light: return "浅色"
        case .dark: return "深色"
        }
    }

    func usesDarkPalette(systemIsDark: Bool) -> Bool {
        self == .dark || (self == .automatic && systemIsDark)
    }
}

/// Shared UI tokens and policies, kept free of UIKit for CI regression tests.
enum GlassDesign {
    static let tight: CGFloat = 4
    static let small: CGFloat = 8
    static let gap: CGFloat = 12
    static let inset: CGFloat = 16
    static let cardInset: CGFloat = 20
    static let controlRadius: CGFloat = 12
    static let insetRadius: CGFloat = 16
    static let cardRadius: CGFloat = 24
    static let minimumTarget: CGFloat = 44
    static let pageTitle: CGFloat = 22
    static let sectionTitle: CGFloat = 17
    static let body: CGFloat = 15
    static let caption: CGFloat = 12
    static let tabLabel: CGFloat = 11
    static let readout: CGFloat = 20
    static let heroReadout: CGFloat = 56
    static let watermark: CGFloat = 90
    static let settingsIcon: CGFloat = 29
    static let brandIcon: CGFloat = 56
    static let badgeRadius: CGFloat = 8
    static let scrollTail: CGFloat = 16
    static let glassTint: CGFloat = 0.28
    static let shadowRadius: CGFloat = 10
    static let mediaBlack: UInt32 = 0x000000
    static let action: UInt32 = 0xB9400D

    enum FloatingDock {
        static let horizontalInset: CGFloat = 18
        static let bottomGap: CGFloat = 10
        static let minimumHeight: CGFloat = 72
        static let rideDiameter: CGFloat = 50
        static let tabGlyphSize: CGFloat = 22
        static let rideGlyphSize: CGFloat = 20
        static let labelGap: CGFloat = 2
        static let selectionSideInset: CGFloat = 2
        static let selectionVerticalInset: CGFloat = 1
        static let springResponse: TimeInterval = 0.40
        static let springDamping: CGFloat = 0.82
        static let stretchRise: TimeInterval = 0.09
        static let stretchRelease: TimeInterval = 0.23
        static let legacyLightTint: CGFloat = 0.22
        static let legacyDarkTint: CGFloat = 0.26
        static let legacyLightStroke: CGFloat = 0.14
        static let legacyDarkStroke: CGFloat = 0.18
        static let legacyShadowRadius: CGFloat = 8
        static let legacyShadowOffsetY: CGFloat = 2
        static let legacyLightShadow: Float = 0.10
        static let legacyDarkShadow: Float = 0.24
        static let legacyLightSelectionBevelStart: CGFloat = 0.82
        static let legacyLightSelectionBevelOpacity: CGFloat = 0.04

        static func cornerRadius(for size: CGSize) -> CGFloat {
            max(0, min(size.width, size.height) / 2)
        }

        /// Almost the full row height, and centered on the actual button, not on its glyph.
        static func selectionFrame(in slot: CGRect, dockBounds: CGRect) -> CGRect {
            let frame = slot.insetBy(dx: selectionSideInset, dy: selectionVerticalInset)
            guard frame.height > frame.width else { return frame }

            // A narrow dock with very large text can have tall end caps. Shorten only
            // those pills that would intersect the rounded shelf, keeping their centers.
            let dockRadius = cornerRadius(for: dockBounds.size)
            let capDistance = max(0, dockBounds.minX + dockRadius - frame.midX,
                                  frame.midX - (dockBounds.maxX - dockRadius))
            let pillRadius = frame.width / 2
            let clearance = max(0, dockRadius - pillRadius - selectionVerticalInset)
            let verticalReach = sqrt(max(0, clearance * clearance - capDistance * capDistance))
            let halfHeight = min(frame.height / 2, pillRadius + verticalReach)
            return frame.insetBy(dx: 0, dy: frame.height / 2 - halfHeight)
        }

        static func stretchWidth(for width: CGFloat) -> CGFloat {
            min(width * 0.075, 6)
        }

        static func selectionFill(dark: Bool, solid: Bool) -> (rgb: UInt32, alpha: CGFloat) {
            if solid { return (dark ? 0x3A3A3A : 0xE1E1E1, 1) }
            return (0xFFFFFF, dark ? 0.13 : 0.14)
        }

        static func selectionShadowOpacity(dark: Bool, solid: Bool) -> Float {
            // A filled shadow path shows through a translucent face. Keep it out
            // of the light lens, where it can read as a dark fill.
            dark && !solid ? 0.24 : 0
        }
    }

    struct Palette {
        var canvas, surface, insetSurface, text, secondary, muted, separator: UInt32
        var speed, lean, altitude, destructive, selection, positive: UInt32
    }

    private static let light = Palette(canvas: 0xF2F5F8, surface: 0xFFFFFF, insetSurface: 0xE9EEF3,
        text: 0x17222F, secondary: 0x505E6D, muted: 0x596879, separator: 0xD5DDE5,
        speed: 0x006844, lean: 0xA24116, altitude: 0x1A55A2, destructive: 0xB42937, selection: 0xFFF0E7, positive: 0xE1F4E9)
    private static let dark = Palette(canvas: 0x0E141C, surface: 0x19222D, insetSurface: 0x222E3A,
        text: 0xF3F6FA, secondary: 0xBAC6D2, muted: 0xA0B0C1, separator: 0x374553,
        speed: 0x70DBA6, lean: 0xFFAF80, altitude: 0x89B9F6, destructive: 0xFF8991, selection: 0x412D23, positive: 0x18382D)

    static func palette(dark: Bool) -> Palette { dark ? Self.dark : light }

    /// Focus surfaces are intentionally dark regardless of the app's theme. Live overlays
    /// use solid surfaces; the stationary setup overlay may use the regular glass policy.
    enum Focus {
        static let palette = GlassDesign.dark
        static let scrimOpacity: CGFloat = 0.62
        static let readout: CGFloat = 28
        static let maximumReading: CGFloat = 40
        static let maximumUnit: CGFloat = 19
        static let controlSize: CGFloat = 48
        static let menuSize: CGFloat = 54
    }

    enum Material: Equatable { case liquidGlass, legacyBlur, solid }

    static func material(supportsLiquidGlass: Bool, reduceTransparency: Bool,
                         reduceMotion: Bool, prefersSolid: Bool = false) -> Material {
        if reduceTransparency || reduceMotion || prefersSolid { return .solid }
        return supportsLiquidGlass ? .liquidGlass : .legacyBlur
    }

    /// Apply the actual uncovered viewport overlap without consuming the automatic inset twice.
    static func scrollBottomInset(viewportBottom: CGFloat, dockTop: CGFloat?,
                                  automaticInset: CGFloat, spacing: CGFloat) -> CGFloat {
        let uncovered = dockTop.map {
            dockOverlap(contentBottom: viewportBottom, stockSafeInset: automaticInset, dockTop: $0)
        } ?? 0
        return max(0, spacing) + uncovered
    }

    /// A compact viewport keeps the same readings but reflows their presentation.
    static func columns(width: CGFloat, preferred: Int, largeType: Bool) -> Int {
        if largeType { return preferred == 4 && width >= 370 ? 2 : 1 }
        if preferred == 4 { return width >= 340 ? 4 : 2 }
        return width >= 280 ? preferred : 1
    }

    /// Reserve only the overlap that UIKit has not already accounted for in the child.
    static func dockOverlap(contentBottom: CGFloat, stockSafeInset: CGFloat, dockTop: CGFloat) -> CGFloat {
        max(0, ceil(contentBottom - max(0, stockSafeInset) - dockTop))
    }
}
