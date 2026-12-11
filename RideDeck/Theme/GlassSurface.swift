import UIKit

/// Long lists share one material behind the rows instead of creating a blur per record.
enum GlassSurfaceRole: Equatable {
    case card, chrome, floatingDock, backdrop, inset, row, live, focusCard, focusInset
    case selection, focusSelection, positive, action, media

    var usesEffect: Bool { self == .card || self == .chrome || self == .floatingDock || self == .backdrop || self == .focusCard }
    var hasShadow: Bool { self == .card || self == .chrome || self == .focusCard }
    var isFocus: Bool { self == .live || self == .focusCard || self == .focusInset || self == .focusSelection }

    func fill(_ palette: GlassDesign.Palette) -> UInt32 {
        switch self {
        case .backdrop: return palette.canvas
        case .inset, .focusInset: return palette.insetSurface
        case .selection, .focusSelection: return palette.selection
        case .positive: return palette.positive
        case .action: return GlassDesign.action
        case .media: return GlassDesign.mediaBlack
        default: return palette.surface
        }
    }

    func edge(_ palette: GlassDesign.Palette) -> UInt32 {
        switch self {
        case .selection, .focusSelection: return palette.lean
        case .positive: return palette.speed
        default: return palette.separator
        }
    }
}

/// Decorative backing: does not change the content view hierarchy, actions, or hit testing.
final class GlassSurfaceView: UIView {
    private var role: GlassSurfaceRole
    private var effectView: UIVisualEffectView?
    private var dockGlint: CAGradientLayer?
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
        let geometryChanged = layer.cornerRadius != radius || layer.maskedCorners != corners
        guard roleChanged || geometryChanged || mode == nil else { return }
        self.role = role
        overrideUserInterfaceStyle = role.isFocus ? .dark : .unspecified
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
        if role == .floatingDock {
            let radius = GlassDesign.FloatingDock.cornerRadius(for: bounds.size)
            layer.cornerRadius = radius
            if mode == .legacyBlur { effectView?.layer.cornerRadius = radius }
            if let dockGlint {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                dockGlint.frame = bounds
                CATransaction.commit()
            }
        }
        if role.hasShadow || castsLegacyDockShadow {
            layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: layer.cornerRadius).cgPath
        } else if layer.shadowPath != nil {
            layer.shadowPath = nil
        }
    }

    private var castsLegacyDockShadow: Bool { role == .floatingDock && mode == .legacyBlur }

    @objc private func accessibilityChanged() { updateMaterial() }

    private func updateMaterial(force: Bool = false) {
        let dark = role.isFocus || traitCollection.userInterfaceStyle == .dark
        let palette = role.isFocus ? GlassDesign.Focus.palette : GlassDesign.palette(dark: dark)
        let newMode = Self.resolvedMaterial(prefersSolid: !role.usesEffect || window == nil)
        guard force || newMode != mode || darkAppearance != dark else { return }
        mode = newMode; darkAppearance = dark
        let surface = Theme.color(role.fill(palette))
        let floatingDock = role == .floatingDock
        let dockStyle = GlassDesign.FloatingDock.self
        let effect: UIVisualEffect?
        switch newMode {
        case .liquidGlass:
            if #available(iOS 26.0, *) {
                let glass = UIGlassEffect(style: .regular)
                // The dock uses the system's adaptive glass without an additional white wash.
                if !floatingDock { glass.tintColor = surface.withAlphaComponent(dark ? 0.30 : GlassDesign.glassTint) }
                effect = glass
            } else { effect = nil }
        case .legacyBlur:
            effect = UIBlurEffect(style: floatingDock ? .systemThinMaterial : role.isFocus ? .systemMaterialDark : .systemMaterial)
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
                    if #available(iOS 26.0, *), floatingDock {
                        backing.cornerConfiguration = .capsule()
                    }
                    backing.frame = bounds
                    backing.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                    addSubview(backing)
                    effectView = backing
                }
                backing.effect = effect
                let legacyTint = floatingDock ? (dark ? dockStyle.legacyDarkTint : dockStyle.legacyLightTint)
                    : (dark ? 0.20 : 0.34)
                backing.contentView.backgroundColor = newMode == .legacyBlur
                    ? surface.withAlphaComponent(legacyTint) : .clear
            } else {
                effectView?.removeFromSuperview()
                effectView = nil
            }
            updateDockGlint(visible: floatingDock && newMode == .legacyBlur, dark: dark)
            backgroundColor = effect == nil ? surface : .clear
            let selected = role == .selection || role == .focusSelection
            let showsBorder = role != .backdrop && role != .row && role != .action && role != .media
                && (!floatingDock || newMode != .liquidGlass)
            layer.borderWidth = selected ? 2 / max(traitCollection.displayScale, 1)
                : showsBorder ? 1 / max(traitCollection.displayScale, 1) : 0
            let border: UIColor
            if newMode == .solid {
                border = Theme.color(role.edge(palette))
            } else if floatingDock {
                // A neutral hairline remains visible even over a pale page.
                border = dark ? UIColor.white.withAlphaComponent(dockStyle.legacyDarkStroke)
                    : Theme.color(palette.text, alpha: dockStyle.legacyLightStroke)
            } else {
                border = UIColor.white.withAlphaComponent(dark ? 0.16 : 0.68)
            }
            layer.borderColor = border.cgColor
            layer.shadowColor = UIColor.black.cgColor
            if floatingDock {
                // Keep the soft shadow local to the capsule, never a full-width underlay.
                layer.shadowRadius = castsLegacyDockShadow ? dockStyle.legacyShadowRadius : 0
                layer.shadowOffset = castsLegacyDockShadow ? CGSize(width: 0, height: dockStyle.legacyShadowOffsetY) : .zero
                layer.shadowOpacity = castsLegacyDockShadow ? (dark ? dockStyle.legacyDarkShadow : dockStyle.legacyLightShadow) : 0
                setNeedsLayout()
            } else {
                let castsShadow = role.hasShadow && newMode != .liquidGlass
                layer.shadowRadius = castsShadow ? GlassDesign.shadowRadius : 0
                layer.shadowOffset = castsShadow ? CGSize(width: 0, height: 2) : .zero
                layer.shadowOpacity = castsShadow ? (dark ? 0.18 : 0.07) : 0
            }
        }
    }

    /// The native shelf already has its own rim lighting. On older systems use one
    /// static glint over the shelf's shared, system-saturated blur, not another blur layer.
    private func updateDockGlint(visible: Bool, dark: Bool) {
        guard visible, let effectView else {
            dockGlint?.removeFromSuperlayer()
            dockGlint = nil
            return
        }
        let glint = dockGlint ?? CAGradientLayer()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        glint.colors = [UIColor.white.withAlphaComponent(dark ? 0.19 : 0.51).cgColor,
                        UIColor.white.withAlphaComponent(0).cgColor]
        glint.locations = [0, 0.30]
        if glint.superlayer == nil { effectView.contentView.layer.addSublayer(glint) }
        CATransaction.commit()
        dockGlint = glint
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

    static func style(_ cell: UITableViewCell, row: Int, count: Int, drawsSurface: Bool = true) {
        cell.backgroundConfiguration = nil
        cell.backgroundColor = .clear
        guard drawsSurface else { return }
        var corners = CACornerMask()
        if row == 0 { corners.formUnion([.layerMinXMinYCorner, .layerMaxXMinYCorner]) }
        if row == count - 1 { corners.formUnion([.layerMinXMaxYCorner, .layerMaxXMaxYCorner]) }
        let surface = GlassSurfaceView(role: .row, radius: GlassDesign.insetRadius)
        surface.configure(role: .row, radius: GlassDesign.insetRadius, corners: corners)
        cell.backgroundView = surface
        let selection = UIView()
        selection.backgroundColor = Theme.dynamicColor(\.insetSurface)
        selection.layer.cornerCurve = .continuous
        selection.layer.cornerRadius = GlassDesign.insetRadius
        selection.layer.maskedCorners = corners
        cell.selectedBackgroundView = selection
    }
}
