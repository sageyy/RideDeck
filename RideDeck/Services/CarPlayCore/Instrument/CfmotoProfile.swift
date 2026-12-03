import Foundation

enum PxcVariant: Equatable {
    case standard, ns150la, ns125la, ns150gx25, yilianTravel, qj600RS

    var packageName: String? { self == .ns125la || usesWakeProbe ? "com.sundirohonda.app" : nil }
    var skipsEasyConnDiscovery: Bool { usesWakeProbe }
    var usesWakeProbe: Bool { self == .ns150la || self == .ns150gx25 }
    var respondsToEveryPull: Bool { usesWakeProbe }
}

/// 春风仪表（HUName 形如 CFMOTO-xxxxxx）的输出规格。
/// 仪表原生像素：5 寸 800×386，6.2 寸 1024×515；H.264 4:2:0 要求偶数，
/// 1024×515 按 1024×516 编码，协议里回给仪表的就是实际编码尺寸。
struct CfmotoProfile: Equatable {
    let width: Int
    let height: Int
    let fps: Int
    let bitrate: Int
    let label: String
    /// 协商尺寸的持久化前缀；春风与张雪各自记住自己的仪表尺寸。
    let storageKey: String
    let discoversEasyConn: Bool
    let pxcVariant: PxcVariant
    let packageOverride: String?

    init(width: Int, height: Int, fps: Int, bitrate: Int, label: String, storageKey: String = "easyconn",
         discoversEasyConn: Bool = false, pxcVariant: PxcVariant = .standard, packageOverride: String? = nil) {
        self.width = width; self.height = height; self.fps = fps; self.bitrate = bitrate
        self.label = label; self.storageKey = storageKey; self.discoversEasyConn = discoversEasyConn
        self.pxcVariant = pxcVariant; self.packageOverride = packageOverride
    }

    static let fiveInch = CfmotoProfile(width: 800, height: 386, fps: 30, bitrate: 3_500_000, label: "春风 5 寸", storageKey: "cfmoto")
    static let sixInch = CfmotoProfile(width: 1024, height: 515, fps: 30, bitrate: 4_500_000, label: "春风 6.2 寸", storageKey: "cfmoto")

    /// 张雪（ZXMOTO）仪表与春风共用 PXC 协议。公开资料确认：500RR 为 5 寸 TFT，
    /// 820RR / 820R 为 6.2 寸 TFT，均支持手机连接与导航投屏；这里保留实测像素
    /// 500RR 800×386、820RR / 820R 1024×515，实际编码尺寸仍以仪表媒体协商上报为准。
    static let zhangxue500RR = CfmotoProfile(width: 800, height: 386, fps: 30, bitrate: 3_500_000, label: "张雪 500RR", storageKey: "zhangxue")
    static let zhangxue820RR = CfmotoProfile(width: 1024, height: 515, fps: 30, bitrate: 4_500_000, label: "张雪 820RR", storageKey: "zhangxue")
    static let zhangxue820R = CfmotoProfile(width: 1024, height: 515, fps: 30, bitrate: 4_500_000, label: "张雪 820R", storageKey: "zhangxue")

    /// 自适应入口：初始按 1024×515 规划画面，连上仪表后改用握手上报的尺寸。
    static let adaptiveCfmoto = CfmotoProfile(width: 1024, height: 515, fps: 30, bitrate: 4_500_000, label: "春风仪表", storageKey: "cfmoto")
    static let adaptiveZhangxue = CfmotoProfile(width: 1024, height: 515, fps: 30, bitrate: 4_500_000, label: "张雪仪表", storageKey: "zhangxue")

    /// 按实际编码像素数推导码率：以 1024×515 @ 4.5Mbps 为基准，限制在 3–12Mbps。
    static func bitrate(for width: Int, height: Int) -> Int {
        let pixels = Double(max(1, width * height))
        let scaled = 4_500_000.0 * pixels / (1024.0 * 515.0)
        return min(12_000_000, max(3_000_000, Int(scaled)))
    }

    /// Keep negotiated sizes separate for each vehicle and screen option.
    func scoped(to vehicleID: UUID, variant: Int, modelID: String? = nil) -> CfmotoProfile {
        let modelKey = modelID.map { "\($0)." } ?? ""
        return CfmotoProfile(width: width, height: height, fps: fps, bitrate: bitrate, label: label,
                             storageKey: "ridedeck.pxc.\(vehicleID.uuidString).\(storageKey).\(modelKey)\(variant).",
                             discoversEasyConn: discoversEasyConn, pxcVariant: pxcVariant, packageOverride: packageOverride)
    }

    var defaultEncodingSize: (width: Int, height: Int) { (encodeWidth, encodeHeight) }

    /// Reuse an even-sized canvas only after this instrument has negotiated it.
    func negotiatedDisplaySize(defaults: UserDefaults = .standard) -> (width: Int, height: Int)? {
        var width = defaults.integer(forKey: storageKey + "MediaWidth")
        var height = defaults.integer(forKey: storageKey + "MediaHeight")
        // 旧版统一用 cfmotoMedia*；春风沿用该值，张雪首次连接会写入自己的 key。
        if !storageKey.hasPrefix("ridedeck.pxc."), width == 0 || height == 0 {
            width = defaults.integer(forKey: "cfmotoMediaWidth")
            height = defaults.integer(forKey: "cfmotoMediaHeight")
        }
        guard (320...3840).contains(width), (320...3840).contains(height),
              width % 2 == 0, height % 2 == 0, width * height <= 3840 * 2160 else { return nil }
        return (width, height)
    }

    func saveNegotiatedDisplaySize(width: Int, height: Int, defaults: UserDefaults = .standard) {
        let safeWidth = min(3840, max(320, width - width % 2))
        let safeHeight = min(3840, max(320, height - height % 2))
        guard safeWidth * safeHeight <= 3840 * 2160 else { return }
        defaults.set(safeWidth, forKey: storageKey + "MediaWidth")
        defaults.set(safeHeight, forKey: storageKey + "MediaHeight")
    }

    var encodeWidth: Int { width - width % 2 }
    var encodeHeight: Int { height % 2 == 0 ? height : height + 1 }
    var title: String { "\(width)×\(height)" }

    /// 仪表在 PXC 媒体配置里报的尺寸按 16 对齐（800×386 → 800×384，1024×515 → 1024×512）。
    var pxcWidth: Int { width & ~0xF }
    var pxcHeight: Int { height & ~0xF }
}
