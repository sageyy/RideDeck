import Foundation

enum DashboardOutput: Int, CaseIterable {
    case automatic, browser, cfmoto, zhangxue, carLife, airPlay, ninebot43, ninebot5, ninebot7, tailing, zeeho62, zeehoSEPlus, zeehoAE2, carLink, phone

    var title: String {
        switch self {
        case .automatic: "按车辆自动选择"
        case .browser: "浏览器（HTTP / HTTPS）"
        case .cfmoto: "春风仪表（自适应）"
        case .zhangxue: "张雪仪表（自适应）"
        case .carLife: "CarLife（实验）"
        case .airPlay: "AirPlay"
        case .ninebot43: "九号 4.3 寸"
        case .ninebot5: "九号 5 寸"
        case .ninebot7: "九号 7 寸"
        case .tailing: "台铃 4.3 寸"
        case .zeeho62: "极核 6.2 寸"
        case .zeehoSEPlus: "极核 SE+ 5/5.5 寸"
        case .zeehoAE2: "极核 AE2 Pro 5 寸"
        case .carLink: "CarLink Relay（实验）"
        case .phone: "仅本机"
        }
    }

    var pxc: Bool { self == .cfmoto || self == .zhangxue }
    var zeeho: TailingDisplayProfile? {
        switch self {
        case .zeeho62: .zeeho62
        case .zeehoSEPlus: .zeehoSEPlus
        case .zeehoAE2: .zeehoAE2
        default: nil
        }
    }
    var ninebot: NinebotOutput.Mode? {
        switch self {
        case .ninebot43: .fourThreeInch
        case .ninebot5: .fiveInch
        case .ninebot7: .sevenInch
        default: nil
        }
    }
    var instrument: Bool { pxc || zeeho != nil || ninebot != nil || self == .tailing }
    var defaultIP: String {
        switch self {
        case .ninebot43: "192.168.169.1"
        case .ninebot5, .ninebot7, .tailing: "192.168.1.1"
        default: ""
        }
    }

    func configure(_ config: inout ReceiverConfiguration, settings: SettingsStore) {
        let target = settings.outputAddress(for: self)
        let gateway = PxcConnection.gateway(for: config.address)
        if self == .browser || self == .airPlay {
            config.videoOutputPort = settings.browserPort
            config.secureVideoOutputPort = self == .browser && settings.browserHTTPS && settings.browserPort < UInt16.max
                ? settings.browserPort + 1 : nil
            config.browserPerformance = settings.browserPerformance
            config.showTouches = settings.showTouches
        }
        if self == .airPlay { config.airPlayStreamID = UUID() }
        if pxc {
            config.cfmotoProfile = self == .zhangxue ? .adaptiveZhangxue : settings.cfmotoProfile
            config.cfmotoAddress = target.isEmpty ? nil : target
        }
        if let zeeho {
            config.zeehoProfile = zeeho
            config.zeehoAutomaticAddress = target.isEmpty
            config.zeehoAddress = target
            if self == .zeehoSEPlus {
                config.zeehoFrameRate = settings.zeehoFrameRate
                config.zeehoVideoMode = settings.zeehoVideoMode
            }
        }
        if let ninebot {
            config.ninebotMode = ninebot
            config.ninebotAddress = target.isEmpty ? gateway : target
        }
        if self == .tailing { config.tailingAddress = target.isEmpty ? gateway : target }
        if self == .carLife {
            config.carLifeEnabled = true
            config.carLifeAddress = target.isEmpty ? nil : target
        }
        if self == .carLink { config.carLinkRelayAddress = target }
    }
}
