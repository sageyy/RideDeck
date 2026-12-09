import SwiftUI

/// Presentational SwiftUI counterpart to the existing UIKit `rd_card` factory.
struct GlassCard<Content: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let content: Content

    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        let dark = colorScheme == .dark
        let palette = GlassDesign.palette(dark: dark)
        let shape = RoundedRectangle(cornerRadius: GlassDesign.cardRadius, style: .continuous)
        let card = content.padding(GlassDesign.cardInset)
        if reduceTransparency || reduceMotion {
            card.background(Color(uiColor: Theme.color(palette.surface)), in: shape)
                .overlay { shape.strokeBorder(Color(uiColor: Theme.color(palette.separator)), lineWidth: 0.5).allowsHitTesting(false) }
        } else if #available(iOS 26.0, *) {
            card.glassEffect(.regular.tint(Color(uiColor: Theme.color(palette.surface, alpha: GlassDesign.glassTint))), in: shape)
        } else {
            card.background(.regularMaterial, in: shape)
                .overlay { shape.strokeBorder(Color.white.opacity(dark ? 0.16 : 0.68), lineWidth: 0.5).allowsHitTesting(false) }
                .shadow(color: .black.opacity(dark ? 0.18 : 0.07), radius: GlassDesign.shadowRadius, y: 2)
        }
    }
}

/// Use on existing SwiftUI scroll containers without replacing their NavigationStack or Sheet.
struct GlassPageBackground: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func body(content: Content) -> some View {
        content.background {
            if reduceTransparency || reduceMotion {
                Color(uiColor: Theme.dynamicColor(\.canvas)).ignoresSafeArea()
            } else if #available(iOS 26.0, *) {
                Color.clear // Allow a system-hosted sheet to retain its native material.
            } else {
                Rectangle().fill(.regularMaterial).ignoresSafeArea()
            }
        }
    }
}

/// Preserve the existing native NavigationStack/List when hosted inside the tab container.
final class GlassTabHostingController<Content: View>: UIHostingController<Content> {
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard let tabs = tabBarController as? MainTabBarController,
              let dockTop = tabs.dockTop(in: view) else { return }
        var insets = additionalSafeAreaInsets
        let stock = max(0, view.safeAreaInsets.bottom - insets.bottom)
        let reserve = GlassDesign.dockOverlap(contentBottom: view.bounds.maxY, stockSafeInset: stock, dockTop: dockTop)
        if abs(reserve - insets.bottom) > 0.5 {
            insets.bottom = reserve
            additionalSafeAreaInsets = insets
        }
    }
}
