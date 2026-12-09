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

private struct FloatingDockClearanceKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

extension EnvironmentValues {
    var floatingDockClearance: CGFloat {
        get { self[FloatingDockClearanceKey.self] }
        set { self[FloatingDockClearanceKey.self] = newValue }
    }
}

/// Transparent scroll clearance; it must not introduce a new bar or intercept scrolling.
struct FloatingDockSpacer: View {
    @Environment(\.floatingDockClearance) private var clearance

    var body: some View {
        Color.clear.frame(height: clearance)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

final class GlassTabScrollInsets: ObservableObject {
    @Published var bottom: CGFloat = 0
}

struct GlassTabContent<Content: View>: View {
    let content: Content
    @ObservedObject var insets: GlassTabScrollInsets

    var body: some View {
        let page = content.environment(\.floatingDockClearance, insets.bottom)
        if #available(iOS 26.0, *) {
            page.scrollEdgeEffectHidden(true, for: .bottom)
        } else {
            page
        }
    }
}

/// Keep the native NavigationStack and a full-bleed viewport; update only its scroll clearance.
final class GlassTabHostingController<Content: View>: UIHostingController<GlassTabContent<Content>> {
    private let insets: GlassTabScrollInsets

    init(rootView: Content) {
        let insets = GlassTabScrollInsets()
        self.insets = insets
        super.init(rootView: GlassTabContent(content: rootView, insets: insets))
    }

    required dynamic init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let dockTop = (tabBarController as? MainTabBarController)?.dockTop(in: view)
        let inset = dockTop.map {
            GlassDesign.scrollBottomInset(viewportBottom: view.bounds.maxY, dockTop: $0,
                                         automaticInset: view.safeAreaInsets.bottom, spacing: GlassDesign.scrollTail)
        } ?? 0
        if abs(insets.bottom - inset) > 0.5 { insets.bottom = inset }
    }
}
