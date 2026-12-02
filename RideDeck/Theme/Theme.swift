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

/// 全局主题常量：与「主页.html」的 :root / body.dark 取值一一对应。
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

    var background: UIColor { isDark ? Self.color(0x000000) : Self.color(0xF7F8FA) }
    var card: UIColor { isDark ? Self.color(0x1C1C1E) : .white }
    var text: UIColor { isDark ? .white : Self.color(0x111111) }
    var secondaryText: UIColor { isDark ? Self.color(0x8E8E93) : Self.color(0x888888) }
    var lightText: UIColor { isDark ? Self.color(0x48484A) : Self.color(0xBBBBBB) }
    var border: UIColor { isDark ? Self.color(0x2C2C2E) : Self.color(0xEEEEEE) }
    var navBackground: UIColor { isDark ? Self.color(0x1C1C1E, alpha: 0.92) : Self.color(0xFFFFFF, alpha: 0.92) }
    var offStatus: UIColor { isDark ? Self.color(0x48484A) : Self.color(0xC7C7CC) }
    var green: UIColor { Self.color(0x00D06C) }
    var orange: UIColor { Self.color(0xFF5A00) }
    var blue: UIColor { Self.color(0x007AFF) }
    var chartBlue: UIColor { Self.color(0x3B9AFF) }
    var destructive: UIColor { Self.color(0xFF6B6B) }

    var cardShadow: (color: UIColor, opacity: Float, radius: CGFloat, offset: CGSize) {
        (isDark ? .black : .black, isDark ? 0.5 : 0.04, 20, CGSize(width: 0, height: 4))
    }

    // MARK: 圆角

    static let largeRadius: CGFloat = 24
    static let mediumRadius: CGFloat = 16
    static let smallRadius: CGFloat = 12

    private static func color(_ rgb: UInt32, alpha: CGFloat = 1) -> UIColor {
        UIColor(red: CGFloat((rgb >> 16) & 0xFF) / 255,
                green: CGFloat((rgb >> 8) & 0xFF) / 255,
                blue: CGFloat(rgb & 0xFF) / 255,
                alpha: alpha)
    }
}
