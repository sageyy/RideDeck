import Foundation

@main
struct GlassDesignSmoke {
    static func main() {
        for liquid in [false, true] {
            for transparency in [false, true] {
                for motion in [false, true] {
                    let normal = GlassDesign.material(supportsLiquidGlass: liquid,
                        reduceTransparency: transparency, reduceMotion: motion)
                    precondition(normal == (transparency || motion ? .solid : liquid ? .liquidGlass : .legacyBlur))
                    precondition(GlassDesign.material(supportsLiquidGlass: liquid,
                        reduceTransparency: transparency, reduceMotion: motion, prefersSolid: true) == .solid)
                }
            }
        }
        // Home-indicator phone, legacy bar already consuming safe area, and a short child.
        precondition(GlassDesign.dockOverlap(contentBottom: 844, stockSafeInset: 34, dockTop: 738) == 72)
        precondition(GlassDesign.dockOverlap(contentBottom: 844, stockSafeInset: 83, dockTop: 738) == 23)
        precondition(GlassDesign.dockOverlap(contentBottom: 734, stockSafeInset: 0, dockTop: 738) == 0)

        // WCAG nominal contrast on opaque backgrounds. Translucent and outdoor cases still need device review.
        for dark in [false, true] {
            let p = GlassDesign.palette(dark: dark)
            for foreground in [p.text, p.secondary, p.muted, p.speed, p.lean, p.altitude] {
                for background in [p.surface, p.canvas, p.insetSurface] {
                    precondition(contrast(foreground, background) >= 4.5,
                                 "contrast: \(String(foreground, radix: 16)) on \(String(background, radix: 16))")
                }
            }
        }
        precondition(contrast(0xFFFFFF, GlassDesign.action) >= 4.5)
        print("RideDeck UI material, palette contrast and bottom-safe-area regression passed")
    }

    private static func contrast(_ a: UInt32, _ b: UInt32) -> Double {
        let x = luminance(a), y = luminance(b)
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    private static func luminance(_ color: UInt32) -> Double {
        func channel(_ shift: UInt32) -> Double {
            let value = Double((color >> shift) & 255) / 255
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(16) + 0.7152 * channel(8) + 0.0722 * channel(0)
    }
}
