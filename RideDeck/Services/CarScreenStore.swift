import Foundation

/// 车机屏幕：由浏览器接收页上报的视口尺寸（逻辑像素）。
/// 结构沿用 CarWithin 的 `CarScreen`，用于「跟随车机」时决定 CarPlay 画布大小。
struct CarScreen: Codable, Equatable {
    var width: Int
    var height: Int
    var devicePixelRatio: Double
    var refreshHz: Int
    var supportsH265: Bool
    var lastUsed: Date
    var profileKey: String?
    /// 车型档案键；同一块车机屏幕在不同入口上报的尺寸一致。
    var key: String { profileKey ?? "\(width)x\(height)" }
    var title: String { "\(width) × \(height)\(refreshHz > 0 ? " · \(refreshHz) Hz" : "")" }
    var subtitle: String {
        CWL("像素比 {1} · H.265 {2} · 上次使用 ", [
            String(describing: String(format: "%g", devicePixelRatio)),
            String(describing: supportsH265 ? CWL("可硬解") : CWL("不可硬解"))
        ]) + DateFormatter.localizedString(from: lastUsed, dateStyle: .short, timeStyle: .short)
    }
}

/// 「跟随车机」用过的屏幕，最新在前；只存尺寸与硬件能力，不含个人信息。
enum CarScreenStore {
    private static let screensKey = "ridedeck.carScreens"
    private static let defaultKey = "ridedeck.carScreenDefault"
    private static let maximum = 8

    static func screens() -> [CarScreen] {
        guard let data = UserDefaults.standard.data(forKey: screensKey),
              let list = try? JSONDecoder().decode([CarScreen].self, from: data) else { return [] }
        return list.sorted { $0.lastUsed > $1.lastUsed }
    }

    /// 用户勾选的屏幕，否则最近一次上报的屏幕。
    static func preferred() -> CarScreen? {
        let list = screens()
        if let key = UserDefaults.standard.string(forKey: defaultKey),
           let chosen = list.first(where: { $0.key == key }) { return chosen }
        return list.first
    }

    static var defaultKeyValue: String? { UserDefaults.standard.string(forKey: defaultKey) }

    @discardableResult
    static func record(_ display: BrowserDisplay) -> CarScreen {
        let profileKey = profileKey(for: display)
        let screen = CarScreen(width: display.width, height: display.height,
                               devicePixelRatio: display.devicePixelRatio,
                               refreshHz: display.refreshHz,
                               supportsH265: display.supportsH265,
                               lastUsed: Date(), profileKey: profileKey)
        var list = screens().filter { $0.key != screen.key }
        list.insert(screen, at: 0)
        save(Array(list.prefix(maximum)))
        return screen
    }

    private static func profileKey(for display: BrowserDisplay) -> String? {
        guard let w = display.screenWidth, let h = display.screenHeight else { return nil }
        let scale = Int((display.devicePixelRatio * 100).rounded())
        return "screen:\(min(w, h))x\(max(w, h))@\(scale)"
    }

    static func setDefault(_ key: String?) {
        UserDefaults.standard.set(key, forKey: defaultKey)
    }

    static func remove(_ key: String) {
        save(screens().filter { $0.key != key })
        if defaultKeyValue == key { setDefault(nil) }
    }

    private static func save(_ list: [CarScreen]) {
        if let data = try? JSONEncoder().encode(list) {
            UserDefaults.standard.set(data, forKey: screensKey)
        }
    }
}
