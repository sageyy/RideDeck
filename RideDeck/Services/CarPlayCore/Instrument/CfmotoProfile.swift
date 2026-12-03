// 春风 / 张雪仪表（PXC 协议）的输出规格与共用小类型。
// 取自 sageyy/CarWithin 的 CfmotoOutput.swift / TailingConnection.swift，只保留投屏所需部分。
// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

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

    static let fiveInch = CfmotoProfile(width: 800, height: 386, fps: 30, bitrate: 3_500_000, label: "春风 5 寸", storageKey: "cfmoto")
    static let sixInch = CfmotoProfile(width: 1024, height: 515, fps: 30, bitrate: 4_500_000, label: "春风 6.2 寸", storageKey: "cfmoto")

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

    /// 上次握手成功记录的仪表尺寸，供下次启动 CarPlay 前规划原生分辨率。
    func negotiatedDisplaySize() -> (width: Int, height: Int)? {
        let defaults = UserDefaults.standard
        var width = defaults.integer(forKey: storageKey + "MediaWidth")
        var height = defaults.integer(forKey: storageKey + "MediaHeight")
        // 旧版统一用 cfmotoMedia*；春风沿用该值，张雪首次连接会写入自己的 key。
        if width == 0 || height == 0 {
            width = defaults.integer(forKey: "cfmotoMediaWidth")
            height = defaults.integer(forKey: "cfmotoMediaHeight")
        }
        guard (320...3840).contains(width), (320...3840).contains(height),
              width % 2 == 0, height % 2 == 0, width * height <= 3840 * 2160 else { return nil }
        return (width, height)
    }

    func saveNegotiatedDisplaySize(width: Int, height: Int) {
        let safeWidth = min(3840, max(320, width - width % 2))
        let safeHeight = min(3840, max(320, height - height % 2))
        guard safeWidth * safeHeight <= 3840 * 2160 else { return }
        let defaults = UserDefaults.standard
        defaults.set(safeWidth, forKey: storageKey + "MediaWidth")
        defaults.set(safeHeight, forKey: storageKey + "MediaHeight")
    }

    var encodeWidth: Int { width - width % 2 }
    var encodeHeight: Int { height % 2 == 0 ? height : height + 1 }
    var title: String { "\(width)×\(height)" }

    /// 仪表在 PXC 媒体配置里报的尺寸按 16 对齐（800×386 → 800×384，1024×515 → 1024×512）。
    var pxcWidth: Int { width & ~0xF }
    var pxcHeight: Int { height & ~0xF }

    /// 设置页里的选项：按车辆品牌给出可选的仪表尺寸。
    static func profiles(for brand: String?) -> [CfmotoProfile] {
        brand == "张雪 ZXMOTO" ? [zhangxue500RR, zhangxue820RR, zhangxue820R] : [fiveInch, sixInch]
    }
}

struct InstrumentFrameSize: Equatable, Sendable, CustomStringConvertible {
    let width: Int
    let height: Int

    var description: String { "\(width)×\(height)" }

    func fittedRect(for source: CGSize) -> CGRect {
        let canvasWidth = CGFloat(width), canvasHeight = CGFloat(height)
        let scale = min(canvasWidth / source.width, canvasHeight / source.height)
        let w = source.width * scale, h = source.height * scale
        return CGRect(x: (canvasWidth - w) / 2, y: (canvasHeight - h) / 2, width: w, height: h)
    }
}

struct TailingPhoneInfo {
    let package: String
    let versionCode: Int
    let model: String
    let systemVersion: String
    let width: Int
    let height: Int
    let rotation: Int

    /// 用当前 App 的信息补齐协议里要上报的手机字段。
    static func current(width: Int, height: Int) -> TailingPhoneInfo {
        TailingPhoneInfo(package: Bundle.main.bundleIdentifier ?? "com.ridedeck.app",
                         versionCode: Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0") ?? 0,
                         model: "iPhone", systemVersion: ProcessInfo.processInfo.operatingSystemVersionString,
                         width: width, height: height, rotation: 1)
    }
}

/// 仪表通过 PXC 控制通道发来的按键事件（手把键复用同一通道）。
struct HandlebarKeyEvent: Equatable {
    let command: UInt32
    let identifier: UInt32
    let payload: Data
}
