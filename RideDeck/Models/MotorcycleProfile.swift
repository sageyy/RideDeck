import Foundation

/// Stable IDs are saved independently of menu order.
enum MotorcycleProfile: String, CaseIterable {
    case cfmoto700MT, cfmoto800MT, cfmoto675SRR, benelliTRK, vogeDS800X, zontes368E, zontes368G, zontes703RR, qjSRT550
    case kove625X, moriniXCape1200, kove450Rally, kove800X, shouqu, koveInstrument, ns150la, sundiroNS125LA, ns150gx25
    case zongshenRT150E, kove450RRManIsland2, shouqu5, shouqu62, shouqu5JPEG

    case kove650, qjSaisai600RS, cfmoto500SR, vogeSR150C, kove800XEasyConn, kove800XTravel24, kove450R, kove450RR, kove450RRHighPerf

    case kove800XHard

    enum Transport { case easyConn, yunmo, thinkerRide, shouqu, erya, kove24, kove450RRH264, kove800XEY }
    var transport: Transport {
        switch self {
        case .koveInstrument, .kove650, .kove450RR: return .erya
        case .kove800XHard: return .kove800XEY
        case .kove800XTravel24: return .kove24
        case .kove450RRManIsland2: return .kove450RRH264
        case .shouqu, .shouqu5, .shouqu62, .shouqu5JPEG: return .shouqu
        case .kove625X, .moriniXCape1200: return .yunmo
        case .kove450Rally, .kove800X, .kove450R: return .thinkerRide
        default: return .easyConn
        }
    }
    var title: String {
        let names: [Self: String] = [
            .cfmoto700MT: "春风 700MT-ADV", .cfmoto800MT: "春风 800MT", .cfmoto675SRR: "春风 675SRR",
            .benelliTRK: "贝纳利 TRK 502/702/702X", .vogeDS800X: "无极 DS800X", .zontes368E: "升仕 368E",
            .zontes368G: "升仕 368G", .zontes703RR: "升仕 703RR", .qjSRT550: "钱江 SRT550",
            .kove625X: "凯越 625X", .moriniXCape1200: "摩托莫里尼 X-Cape 1200",
            .kove450Rally: "凯越 450 Rally", .kove800X: "凯越 800X", .shouqu: "首驱4.3寸", .shouqu5: "首驱5寸 H.264", .shouqu5JPEG: "首驱5寸 JPEG", .shouqu62: "首驱6.2寸", .koveInstrument: "凯越仪表",
            .ns150la: "新大洲本田 NS150LA",
            .sundiroNS125LA: "本田 NS125LA 5 寸",
            .ns150gx25: "NS150GX（25 款）",
            .zongshenRT150E: "赛科龙 RT150E 5 寸",
            .kove650: "凯越 650", .qjSaisai600RS: "钱江 26 款赛 600RS 竞技版",
            .cfmoto500SR: "春风 500SR", .vogeSR150C: "无极 SR150C",
            .kove800XHard: "凯越 800X 硬汉", .kove800XEasyConn: "凯越 800X（23 款旅行版）", .kove800XTravel24: "凯越 800X（24 款旅行版）",
            .kove450R: "凯越 450R（曼岛一代）", .kove450RR: "凯越 450RR（曼岛二代）",
            .kove450RRHighPerf: "凯越 450RR 高性能版", .kove450RRManIsland2: "凯越 450RR 曼岛Ⅱ"]
        return names[self]!
    }
    var width: Int {
        if self == .kove800XHard { return 592 }
        if self == .shouqu5JPEG { return 800 }
        if let shouquVideoSize { return shouquVideoSize.width }
        switch self { case .kove800XEasyConn: return 448; case .kove800XTravel24: return 600; case .vogeSR150C: return 480; case .kove450RR, .kove450RRManIsland2: return 640; case .sundiroNS125LA, .qjSaisai600RS, .cfmoto500SR, .kove450RRHighPerf: return 800; case .zongshenRT150E: return 480; case .shouqu: return 960; case .kove625X, .koveInstrument: return 640; case .moriniXCape1200: return 1024
        case .kove450Rally: return 1280; case .kove800X: return 600; case .ns150la: return 896; case .ns150gx25: return 1600; default: return 1280 }
    }
    var height: Int {
        if self == .kove800XHard { return 800 }
        if self == .shouqu5JPEG { return 480 }
        if let shouquVideoSize { return shouquVideoSize.height }
        switch self { case .cfmoto500SR: return 386; case .kove800XEasyConn: return 832; case .kove800XTravel24: return 1024; case .vogeSR150C: return 800; case .kove450RR, .kove450RRManIsland2: return 352; case .kove650, .kove450R: return 640; case .sundiroNS125LA, .qjSaisai600RS, .kove450RRHighPerf: return 480; case .zongshenRT150E: return 720; case .shouqu: return 416; case .kove625X, .koveInstrument: return 480; case .moriniXCape1200: return 464
        case .kove450Rally: return 640; case .kove800X: return 1024; case .ns150la: return 768; case .ns150gx25: return 700; default: return 720 }
    }
    var shouquVideoSize: (width: Int, height: Int)? {
        switch self {
        case .shouqu5: return (800, 432)
        case .shouqu62: return (1024, 512)
        default: return nil
        }
    }
    var fps: Int {
        if transport == .shouqu { return shouquVideoSize == nil ? 5 : 20 }
        return transport == .yunmo || transport == .erya ? 10 : 30
    }
    /// 本田车机固定把自己放在 P2P 网关位。
    var defaultAddress: String {
        if self == .sundiroNS125LA || self == .kove450RRManIsland2 || self == .kove800XHard { return "192.168.13.1" }
        if self == .zongshenRT150E { return "" }
        return transport == .yunmo ? "192.168.4.1" : ""
    }
    var byteCatBLE: Bool { self == .kove450Rally }
    var pxcProfile: CfmotoProfile {
        if self == .zongshenRT150E {
            return .init(width: 480, height: 720, fps: 24, bitrate: 4_194_304,
                         label: title, discoversEasyConn: true, pxcVariant: .ns125la,
                         packageOverride: "net.easyconn.carman.easyride")
        }
        if self == .sundiroNS125LA {
            // 实车：800×480，wantFps=0，按 24 FPS 编；bitRate 请求 4 194 304。
            return .init(width: 800, height: 480, fps: 24, bitrate: 4_194_304,
                         label: title, discoversEasyConn: true, pxcVariant: .ns125la)
        }
        switch self {
        case .kove800XEasyConn:
            return .init(width: width, height: height, fps: 25, bitrate: 3_500_000,
                         label: title, discoversEasyConn: true, pxcVariant: .yilianTravel)
        case .qjSaisai600RS:
            return .init(width: width, height: height, fps: 25, bitrate: 3_500_000,
                         label: title, discoversEasyConn: true, pxcVariant: .qj600RS)
        case .cfmoto500SR:
            return .init(width: width, height: height, fps: 25, bitrate: 2_500_000,
                         label: title, discoversEasyConn: true)
        default: break
        }
        let variant: PxcVariant
        let bitrate: Int
        switch self {
        case .ns150la: variant = .ns150la; bitrate = 4_000_000
        case .ns150gx25: variant = .ns150gx25; bitrate = 4_000_000
        default: variant = .standard; bitrate = 3_500_000
        }
        return .init(width: width, height: height, fps: 30, bitrate: bitrate,
                     label: title, discoversEasyConn: true, pxcVariant: variant)
    }
}
