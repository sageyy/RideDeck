import CoreGraphics
import Foundation

@main
struct GlassDesignSmoke {
    static func main() {
        checkThemeChoices()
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

        // Settings nested table: same rendered dock, different automatic and viewport coverage.
        precondition(GlassDesign.scrollBottomInset(viewportBottom: 844, dockTop: 738, automaticInset: 34, spacing: 16) == 88)
        precondition(GlassDesign.scrollBottomInset(viewportBottom: 760, dockTop: 738, automaticInset: 10, spacing: 16) == 28)
        precondition(GlassDesign.scrollBottomInset(viewportBottom: 734, dockTop: 738, automaticInset: 0, spacing: 16) == 16)
        precondition(GlassDesign.scrollBottomInset(viewportBottom: 824, dockTop: nil, automaticInset: 34, spacing: 16) == 16)
        // A scroll view's bounds.origin may be non-zero. Translation leaves the uncovered amount unchanged.
        precondition(GlassDesign.scrollBottomInset(viewportBottom: 1260, dockTop: 1238, automaticInset: 10, spacing: 16) == 28)
        precondition(GlassDesign.scrollBottomInset(viewportBottom: 375, dockTop: 286.75, automaticInset: 21, spacing: 16) == 84)
        // With a full-height viewport only the reserved scroll range changes, not the safe area.
        let dock = GlassDesign.FloatingDock.self
        precondition((16...20).contains(dock.horizontalInset) && (8...12).contains(dock.bottomGap))
        precondition((48...52).contains(dock.rideDiameter))
        precondition(dock.tabGlyphSize == 22 && dock.rideGlyphSize == 20 && GlassDesign.tabLabel == 11)
        precondition(dock.cornerRadius(for: CGSize(width: 357, height: 74)) == 37)
        precondition(dock.cornerRadius(for: CGSize(width: dock.rideDiameter, height: dock.rideDiameter)) == 25)
        checkSelectionLayout()
        for (screenBottom, safeBottom, height) in [(844.0, 34.0, 74.0), (375, 21, 92), (667, 0, 72)] {
            let bottom = CGFloat(screenBottom), safe = CGFloat(safeBottom), measuredHeight = CGFloat(height)
            let top = bottom - safe - dock.bottomGap - measuredHeight
            let extra = GlassDesign.scrollBottomInset(viewportBottom: bottom, dockTop: top,
                                                      automaticInset: safe, spacing: GlassDesign.scrollTail)
            precondition(extra == measuredHeight + dock.bottomGap + GlassDesign.scrollTail)
            precondition(bottom - safe - extra == top - GlassDesign.scrollTail)
        }
        precondition(GlassDesign.columns(width: 361, preferred: 4, largeType: false) == 4)
        precondition(GlassDesign.columns(width: 288, preferred: 4, largeType: false) == 2)
        precondition(GlassDesign.columns(width: 361, preferred: 4, largeType: true) == 1)
        precondition(GlassDesign.columns(width: 430, preferred: 4, largeType: true) == 2)
        precondition(GlassDesign.columns(width: 360, preferred: 3, largeType: true) == 1)
        precondition(GlassDesign.Focus.palette.surface == GlassDesign.palette(dark: true).surface)

        // Nominal contrast on theme backgrounds; real glass backdrops and outdoor cases still need device review.
        for dark in [false, true] {
            let p = GlassDesign.palette(dark: dark)
            precondition(contrast(p.lean, p.selection) >= 4.5)
            let solidSelection = dock.selectionFill(dark: dark, solid: true)
            let selectedText: UInt32 = dark ? 0xFFFFFF : 0x000000
            precondition(isNeutral(solidSelection.rgb) && solidSelection.alpha == 1)
            precondition(contrast(selectedText, solidSelection.rgb) >= 4.5)
            precondition(dock.selectionShadowOpacity(dark: dark, solid: true) == 0)
            let translucentSelection = dock.selectionFill(dark: dark, solid: false)
            precondition(isNeutral(translucentSelection.rgb) && (0.05...0.15).contains(translucentSelection.alpha))
            if !dark {
                precondition(dock.selectionShadowOpacity(dark: false, solid: false) == 0)
                precondition((0.8..<1).contains(dock.legacyLightSelectionBevelStart))
            }
            for background in [p.surface, p.canvas, p.insetSurface] {
                let mixed = composite(translucentSelection.rgb, over: background, alpha: translucentSelection.alpha)
                precondition(contrast(selectedText, mixed) >= 4.5)
                if !dark {
                    // The face must not darken the shelf. Only its narrow bottom edge may shade it slightly.
                    precondition(luminance(mixed) >= luminance(background))
                    let bevel = composite(0x000000, over: mixed, alpha: dock.legacyLightSelectionBevelOpacity)
                    precondition(contrast(bevel, background) <= 1.12)
                }
            }
            precondition(contrast(p.speed, p.positive) >= 4.5)
            precondition(contrast(p.destructive, p.insetSurface) >= 4.5)
            for foreground in [p.text, p.secondary, p.muted, p.speed, p.lean, p.altitude] {
                for background in [p.surface, p.canvas, p.insetSurface] {
                    precondition(contrast(foreground, background) >= 4.5,
                                 "contrast: \(String(foreground, radix: 16)) on \(String(background, radix: 16))")
                }
            }
        }
        precondition(contrast(0xFFFFFF, GlassDesign.action) >= 4.5)
        // The lightest point behind the ride glyph can see the tail of the top highlight.
        precondition(contrast(0xFFFFFF, composite(0xFFFFFF, over: GlassDesign.action, alpha: 0.05)) >= 4.5)
        print("RideDeck UI material, palette contrast, adaptive grid, dock highlight and bottom-safe-area regression passed")
    }

    private static func checkThemeChoices() {
        precondition(AppTheme.allCases.map(\.title) == ["自动", "浅色", "深色"])
        precondition(AppTheme(storedValue: nil) == .automatic)
        precondition(AppTheme(storedValue: "unknown") == .automatic)
        precondition(AppTheme(storedValue: "light") == .light)
        precondition(AppTheme(storedValue: "dark") == .dark)
        for style in AppTheme.allCases {
            precondition(AppTheme(storedValue: style.rawValue) == style)
        }
        for systemIsDark in [false, true] {
            precondition(AppTheme.automatic.usesDarkPalette(systemIsDark: systemIsDark) == systemIsDark)
            precondition(!AppTheme.light.usesDarkPalette(systemIsDark: systemIsDark))
            precondition(AppTheme.dark.usesDarkPalette(systemIsDark: systemIsDark))
        }
    }

    private static func checkSelectionLayout() {
        // Compact, regular, large text, and landscape. All four selectable slots use the same geometry.
        let sizes = [CGSize(width: 284, height: 72), CGSize(width: 357, height: 72),
                     CGSize(width: 284, height: 110), CGSize(width: 738, height: 78)]
        let dock = GlassDesign.FloatingDock.self
        let padding = GlassDesign.tight
        let totalPadding: CGFloat = 2 * padding
        precondition((0.35...0.45).contains(dock.springResponse))
        precondition((0.75...0.85).contains(dock.springDamping))
        precondition(dock.stretchRise > 0 && dock.stretchRelease > dock.stretchRise)
        precondition(dock.stretchRise + dock.stretchRelease < dock.springResponse)
        for size in sizes {
            let bounds = CGRect(origin: .zero, size: size)
            let slotWidth: CGFloat = (size.width - totalPadding) / 5
            let slotHeight: CGFloat = size.height - totalPadding
            precondition(slotWidth >= GlassDesign.minimumTarget && slotHeight >= GlassDesign.minimumTarget)
            for index in [0, 1, 3, 4] {
                let x: CGFloat = padding + CGFloat(index) * slotWidth
                let slot = CGRect(x: x, y: padding, width: slotWidth, height: slotHeight)
                let highlight = dock.selectionFrame(in: slot, dockBounds: bounds)
                precondition(slot.contains(highlight))
                precondition(abs(highlight.width - (slotWidth - 4)) < 0.001)
                precondition(abs(highlight.midX - slot.midX) < 0.001)
                precondition(abs(highlight.midY - slot.midY) < 0.001)
                if index == 0 { precondition(abs(highlight.minX - 6) < 0.001) }
                if index == 4 { precondition(abs(bounds.maxX - highlight.maxX - 6) < 0.001) }
                if size.height == 110 && (index == 0 || index == 4) {
                    // A narrow, very tall pill can shorten at the curved ends, but not become an icon chip.
                    precondition(highlight.height >= slotHeight * 0.80)
                } else {
                    precondition(abs(highlight.minY - slot.minY - 1) < 0.001)
                    precondition(highlight.height >= slotHeight * 0.96)
                }

                // Check rounded shape containment, not just its bounding box.
                let radius = dock.cornerRadius(for: highlight.size)
                let shelfRadius = dock.cornerRadius(for: size)
                let halfRun = highlight.width / 2 - radius
                let endX = max(0, shelfRadius - (highlight.midX - halfRun),
                               highlight.midX + halfRun - (bounds.maxX - shelfRadius))
                let endY = highlight.height / 2 - radius
                precondition(hypot(endX, endY) + radius <= shelfRadius + 0.001)
                let stretch = dock.stretchWidth(for: highlight.width)
                precondition(stretch > 0 && stretch <= 6 && stretch <= highlight.width * 0.08)
            }
        }
    }

    private static func isNeutral(_ rgb: UInt32) -> Bool {
        let channel = rgb & 255
        return rgb == channel * 0x010101
    }

    private static func composite(_ foreground: UInt32, over background: UInt32, alpha: CGFloat) -> UInt32 {
        let opacity = Double(alpha)
        let backgroundWeight = 1 - opacity
        var rgb: UInt32 = 0
        for shift in [16, 8, 0] {
            let front = Double((foreground >> shift) & 0xFF)
            let back = Double((background >> shift) & 0xFF)
            let channel = UInt32((front * opacity + back * backgroundWeight).rounded())
            rgb |= channel << shift
        }
        return rgb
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
