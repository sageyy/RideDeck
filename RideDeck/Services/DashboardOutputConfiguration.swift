import Foundation

extension DashboardOutput {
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
    func configure(_ config: inout ReceiverConfiguration, settings: VehicleOutputSettings) {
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
            config.cfmotoProfile = settings.pxcProfile(for: self)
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
