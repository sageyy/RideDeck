import UIKit

private extension AppTheme {
    var interfaceStyle: UIUserInterfaceStyle {
        switch self {
        case .automatic: return .unspecified
        case .light: return .light
        case .dark: return .dark
        }
    }
}

extension Notification.Name {
    static let rideDeckThemeChanged = Notification.Name("RideDeckThemeChanged")
    static let rideSnapshotDidUpdate = Notification.Name("RideDeckRideSnapshotDidUpdate")
    static let rideTrackPointAdded = Notification.Name("RideDeckRideTrackPointAdded")
    static let rideStateChanged = Notification.Name("RideDeckRideStateChanged")
    static let carPlayStatusChanged = Notification.Name("RideDeckCarPlayStatusChanged")
    static let instrumentStatusChanged = Notification.Name("RideDeckInstrumentStatusChanged")
}

/// Existing theme preference and notifications; palette values live in GlassDesign.
final class Theme {
    static let shared = Theme()
    private static let storageKey = "ridedeck.theme"
    private weak var window: UIWindow?
    private var systemIsDark = false

    private init() {
        current = AppTheme(storedValue: UserDefaults.standard.string(forKey: Self.storageKey))
    }

    var current: AppTheme {
        didSet {
            guard current != oldValue else { return }
            let wasDark = oldValue.usesDarkPalette(systemIsDark: systemIsDark)
            UserDefaults.standard.set(current.rawValue, forKey: Self.storageKey)
            window?.overrideUserInterfaceStyle = current.interfaceStyle
            notifyIfAppearanceChanged(from: wasDark)
        }
    }

    var isDark: Bool { current.usesDarkPalette(systemIsDark: systemIsDark) }

    func apply(to window: UIWindow) {
        self.window = window
        window.overrideUserInterfaceStyle = current.interfaceStyle
        if let scene = window.windowScene {
            updateSystemAppearance(scene.traitCollection.userInterfaceStyle)
        }
    }

    /// Read style from the scene, not from a window that may have a manual override.
    func updateSystemAppearance(_ style: UIUserInterfaceStyle) {
        guard style == .light || style == .dark else { return }
        let dark = style == .dark
        guard systemIsDark != dark else { return }
        let wasDark = isDark
        systemIsDark = dark
        notifyIfAppearanceChanged(from: wasDark)
    }

    private func notifyIfAppearanceChanged(from wasDark: Bool) {
        guard wasDark != isDark else { return }
        NotificationCenter.default.post(name: .rideDeckThemeChanged, object: current)
    }

    /// Resolve colors for generated bitmaps, including during a window trait transition.
    var appearanceTraits: UITraitCollection {
        let style: UIUserInterfaceStyle = isDark ? .dark : .light
        if let traits = window?.traitCollection, traits.userInterfaceStyle == style { return traits }
        return UITraitCollection(userInterfaceStyle: style)
    }

    // MARK: 配色

    let background = Theme.dynamicColor(\.canvas)
    let card = Theme.dynamicColor(\.surface)
    let inset = Theme.dynamicColor(\.insetSurface)
    let text = Theme.dynamicColor(\.text)
    let secondaryText = Theme.dynamicColor(\.secondary)
    let lightText = Theme.dynamicColor(\.muted)
    let border = Theme.dynamicColor(\.separator)
    let offStatus = UIColor { traits in
        Theme.color(traits.userInterfaceStyle == .dark ? 0x69798A : 0x99A6B5)
    }
    let green = Theme.dynamicColor(\.speed)
    let orange = Theme.color(GlassDesign.action)
    let lean = Theme.dynamicColor(\.lean)
    let blue = Theme.dynamicColor(\.altitude)
    var chartBlue: UIColor { blue }
    let destructive = Theme.dynamicColor(\.destructive)

    static let largeRadius = GlassDesign.cardRadius
    static let mediumRadius = GlassDesign.insetRadius
    static let smallRadius = GlassDesign.controlRadius

    static func dynamicColor(_ keyPath: KeyPath<GlassDesign.Palette, UInt32>) -> UIColor {
        UIColor { traits in
            color(GlassDesign.palette(dark: traits.userInterfaceStyle == .dark)[keyPath: keyPath])
        }
    }

    static func color(_ rgb: UInt32, alpha: CGFloat = 1) -> UIColor {
        UIColor(red: CGFloat((rgb >> 16) & 0xFF) / 255,
                green: CGFloat((rgb >> 8) & 0xFF) / 255,
                blue: CGFloat(rgb & 0xFF) / 255,
                alpha: alpha)
    }
}
