import UIKit

/// Long lists share one material behind the rows instead of creating a blur per record.
enum GlassSurfaceRole: Equatable {
    case card, chrome, backdrop, inset, row, live

    var usesEffect: Bool { self == .card || self == .chrome || self == .backdrop }
    var hasShadow: Bool { self == .card || self == .chrome }
}

/// Decorative backing: does not change the content view hierarchy, actions, or hit testing.
final class GlassSurfaceView: UIView {
    private var role: GlassSurfaceRole
    private var effectView: UIVisualEffectView?
    private var mode: GlassDesign.Material?
    private var darkAppearance: Bool?

    init(role: GlassSurfaceRole, radius: CGFloat) {
        self.role = role
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        layer.cornerCurve = .continuous
        configure(role: role, radius: radius)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func configure(role: GlassSurfaceRole, radius: CGFloat, corners: CACornerMask = [
        .layerMinXMinYCorner, .layerMaxXMinYCorner, .layerMinXMaxYCorner, .layerMaxXMaxYCorner
    ]) {
        let roleChanged = self.role != role
        self.role = role
        layer.cornerRadius = radius
        layer.maskedCorners = corners
        effectView?.layer.cornerRadius = radius
        effectView?.layer.maskedCorners = corners
        if roleChanged { updateObservers() }
        if roleChanged || mode == nil { updateMaterial(force: true) }
        setNeedsLayout()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        updateObservers()
        updateMaterial()
    }

    private func updateObservers() {
        NotificationCenter.default.removeObserver(self)
        if window != nil, role.usesEffect {
            for name in [UIAccessibility.reduceTransparencyStatusDidChangeNotification,
                         UIAccessibility.reduceMotionStatusDidChangeNotification] {
                NotificationCenter.default.addObserver(self, selector: #selector(accessibilityChanged), name: name, object: nil)
            }
        }
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if traitCollection.hasDifferentColorAppearance(comparedTo: previousTraitCollection) { updateMaterial() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if role.hasShadow {
            layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: layer.cornerRadius).cgPath
        }
    }

    @objc private func accessibilityChanged() { updateMaterial() }

    private func updateMaterial(force: Bool = false) {
        let dark = role == .live || traitCollection.userInterfaceStyle == .dark
        let palette = GlassDesign.palette(dark: dark)
        let newMode = Self.resolvedMaterial(prefersSolid: !role.usesEffect || window == nil)
        guard force || newMode != mode || darkAppearance != dark else { return }
        mode = newMode; darkAppearance = dark
        let surface = Theme.color(role == .backdrop ? palette.canvas : palette.surface)
        let effect: UIVisualEffect?
        switch newMode {
        case .liquidGlass:
            if #available(iOS 26.0, *) {
                let glass = UIGlassEffect(style: .regular)
                glass.tintColor = surface.withAlphaComponent(dark ? 0.30 : 0.28)
                effect = glass
            } else { effect = nil }
        case .legacyBlur: effect = UIBlurEffect(style: .systemMaterial)
        case .solid: effect = nil
        }
        UIView.performWithoutAnimation {
            if let effect {
                let backing = effectView ?? UIVisualEffectView(effect: nil)
                if effectView == nil {
                    backing.isUserInteractionEnabled = false
                    backing.clipsToBounds = true
                    backing.layer.cornerCurve = .continuous
                    backing.layer.cornerRadius = layer.cornerRadius
                    backing.layer.maskedCorners = layer.maskedCorners
                    backing.frame = bounds
                    backing.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                    addSubview(backing)
                    effectView = backing
                }
                backing.effect = effect
                backing.contentView.backgroundColor = newMode == .legacyBlur
                    ? surface.withAlphaComponent(dark ? 0.20 : 0.34) : .clear
            } else {
                effectView?.removeFromSuperview()
                effectView = nil
            }
            backgroundColor = role == .inset ? Theme.color(palette.insetSurface) : (effect == nil ? surface : .clear)
            layer.borderWidth = role == .backdrop || role == .row ? 0 : 1 / max(traitCollection.displayScale, 1)
            layer.borderColor = (newMode == .solid ? Theme.color(palette.separator)
                                 : UIColor.white.withAlphaComponent(dark ? 0.16 : 0.68)).cgColor
            layer.shadowColor = UIColor.black.cgColor
            layer.shadowRadius = 10
            layer.shadowOffset = CGSize(width: 0, height: 2)
            layer.shadowOpacity = role.hasShadow && newMode != .liquidGlass ? (dark ? 0.18 : 0.07) : 0
        }
    }

    static func resolvedMaterial(prefersSolid: Bool = false) -> GlassDesign.Material {
        let supportsLiquid: Bool
        if #available(iOS 26.0, *) { supportsLiquid = true } else { supportsLiquid = false }
        return GlassDesign.material(supportsLiquidGlass: supportsLiquid,
                                    reduceTransparency: UIAccessibility.isReduceTransparencyEnabled,
                                    reduceMotion: UIAccessibility.isReduceMotionEnabled,
                                    prefersSolid: prefersSolid)
    }
}

/// Native chrome on iOS 26; the same blur/solid policy on older or accessible configurations.
final class GlassNavigationController: UINavigationController {
    override func viewDidLoad() {
        super.viewDidLoad()
        for name in [Notification.Name.rideDeckThemeChanged, UIAccessibility.reduceTransparencyStatusDidChangeNotification,
                     UIAccessibility.reduceMotionStatusDidChangeNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(refreshChrome), name: name, object: nil)
        }
        refreshChrome()
    }

    @objc private func refreshChrome() {
        view.backgroundColor = Theme.shared.background
        let bar = navigationBar
        bar.tintColor = Theme.shared.text
        let appearance = UINavigationBarAppearance()
        let material = GlassSurfaceView.resolvedMaterial()
        switch material {
        case .liquidGlass:
            // Leave bar buttons and scroll-edge treatment to the system on iOS 26.
            bar.standardAppearance = appearance
            bar.scrollEdgeAppearance = nil
            bar.compactAppearance = nil
            bar.compactScrollEdgeAppearance = nil
        case .legacyBlur, .solid:
            if material == .solid {
                appearance.configureWithOpaqueBackground()
                appearance.backgroundColor = Theme.shared.card
            } else {
                appearance.configureWithTransparentBackground()
                appearance.backgroundEffect = UIBlurEffect(style: .systemMaterial)
                appearance.backgroundColor = Theme.shared.card.withAlphaComponent(0.25)
            }
            appearance.titleTextAttributes = [.foregroundColor: Theme.shared.text]
            appearance.largeTitleTextAttributes = [.foregroundColor: Theme.shared.text]
            appearance.shadowColor = Theme.shared.border
            bar.standardAppearance = appearance
            bar.scrollEdgeAppearance = appearance
            bar.compactAppearance = appearance
            bar.compactScrollEdgeAppearance = appearance
        }
    }
}

/// Common inset-grouped row finish, leaving UIKit in charge of selections and accessories.
enum GlassListStyle {
    static func install(on table: UITableView) {
        table.backgroundColor = Theme.shared.background
        if !(table.backgroundView is GlassSurfaceView) {
            table.backgroundView = GlassSurfaceView(role: .backdrop, radius: 0)
        }
        table.separatorColor = Theme.shared.border
    }

    static func style(_ cell: UITableViewCell, row: Int, count: Int) {
        var corners = CACornerMask()
        if row == 0 { corners.formUnion([.layerMinXMinYCorner, .layerMaxXMinYCorner]) }
        if row == count - 1 { corners.formUnion([.layerMinXMaxYCorner, .layerMaxXMaxYCorner]) }
        let surface = GlassSurfaceView(role: .row, radius: GlassDesign.insetRadius)
        surface.configure(role: .row, radius: GlassDesign.insetRadius, corners: corners)
        cell.backgroundConfiguration = nil
        cell.backgroundColor = .clear
        cell.backgroundView = surface
        let selection = UIView()
        selection.backgroundColor = Theme.dynamicColor(\.insetSurface)
        selection.layer.cornerCurve = .continuous
        selection.layer.cornerRadius = GlassDesign.insetRadius
        selection.layer.maskedCorners = corners
        cell.selectedBackgroundView = selection
    }
}
