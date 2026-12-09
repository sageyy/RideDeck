import Foundation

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
    static let dockRadius: CGFloat = 26
    static let minimumTarget: CGFloat = 44
    static let pageTitle: CGFloat = 22
    static let sectionTitle: CGFloat = 17
    static let body: CGFloat = 15
    static let caption: CGFloat = 12
    static let tabLabel: CGFloat = 11
    static let readout: CGFloat = 20
    static let dockWidthLimit: CGFloat = 580
    static let rideCircle: CGFloat = 46
    static let action: UInt32 = 0xB9400D

    struct Palette {
        var canvas, surface, insetSurface, text, secondary, muted, separator: UInt32
        var speed, lean, altitude, destructive: UInt32
    }

    private static let light = Palette(canvas: 0xF2F5F8, surface: 0xFFFFFF, insetSurface: 0xE9EEF3,
        text: 0x17222F, secondary: 0x505E6D, muted: 0x596879, separator: 0xD5DDE5,
        speed: 0x006844, lean: 0xA24116, altitude: 0x1A55A2, destructive: 0xB42937)
    private static let dark = Palette(canvas: 0x0E141C, surface: 0x19222D, insetSurface: 0x222E3A,
        text: 0xF3F6FA, secondary: 0xBAC6D2, muted: 0xA0B0C1, separator: 0x374553,
        speed: 0x70DBA6, lean: 0xFFAF80, altitude: 0x89B9F6, destructive: 0xFF8991)

    static func palette(dark: Bool) -> Palette { dark ? Self.dark : light }

    enum Material: Equatable { case liquidGlass, legacyBlur, solid }

    static func material(supportsLiquidGlass: Bool, reduceTransparency: Bool,
                         reduceMotion: Bool, prefersSolid: Bool = false) -> Material {
        if reduceTransparency || reduceMotion || prefersSolid { return .solid }
        return supportsLiquidGlass ? .liquidGlass : .legacyBlur
    }

    /// Reserve only the overlap that UIKit has not already accounted for in the child.
    static func dockOverlap(contentBottom: CGFloat, stockSafeInset: CGFloat, dockTop: CGFloat) -> CGFloat {
        max(0, ceil(contentBottom - max(0, stockSafeInset) - dockTop))
    }
}
