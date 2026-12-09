import UIKit

enum AppTheme: String {
    case light
    case dark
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
    private let storageKey = "ridedeck.theme"

    private init() {
        current = AppTheme(rawValue: UserDefaults.standard.string(forKey: storageKey) ?? "") ?? .light
    }

    var current: AppTheme {
        didSet {
            UserDefaults.standard.set(current.rawValue, forKey: storageKey)
            apply(nil)
            NotificationCenter.default.post(name: .rideDeckThemeChanged, object: current)
        }
    }

    var isDark: Bool { current == .dark }

    func toggle() { current = isDark ? .light : .dark }

    func apply(_ window: UIWindow?) {
        let windows = window.map { [$0] } ?? UIApplication.shared.windows
        windows.forEach { $0.overrideUserInterfaceStyle = isDark ? .dark : .light }
    }

    // MARK: 配色

    private var palette: GlassDesign.Palette { GlassDesign.palette(dark: isDark) }

    var background: UIColor { Self.color(palette.canvas) }
    var card: UIColor { Self.color(palette.surface) }
    var inset: UIColor { Self.color(palette.insetSurface) }
    var text: UIColor { Self.color(palette.text) }
    var secondaryText: UIColor { Self.color(palette.secondary) }
    var lightText: UIColor { Self.color(palette.muted) }
    var border: UIColor { Self.color(palette.separator) }
    var offStatus: UIColor { isDark ? Self.color(0x69798A) : Self.color(0x99A6B5) }
    var green: UIColor { Self.color(palette.speed) }
    var orange: UIColor { Self.color(GlassDesign.action) }
    var lean: UIColor { Self.color(palette.lean) }
    var blue: UIColor { Self.color(palette.altitude) }
    var chartBlue: UIColor { blue }
    var destructive: UIColor { Self.color(palette.destructive) }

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
