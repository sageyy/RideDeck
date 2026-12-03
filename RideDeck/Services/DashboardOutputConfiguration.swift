import Foundation

extension DashboardOutput {
    var zeeho: TailingDisplayProfile? {
        switch self {
        case .zeeho62: .zeeho62
        case .zeehoSEPlus, .qianjiang: .zeehoSEPlus
        case .zeehoAE4i: .zeehoAE4i
        case .zeehoAE5i: .zeehoAE5i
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
    var instrument: Bool { pxc || zeeho != nil || ninebot != nil || self == .tailing || self == .motorcycle || self == .zxmoto }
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
            config.zeehoQianjiang = self == .qianjiang
            config.zeehoAutomaticAddress = target.isEmpty && !config.zeehoQianjiang
            config.zeehoAddress = config.zeehoQianjiang && target.isEmpty ? gateway : target
            if self == .zeehoSEPlus {
                config.zeehoFrameRate = settings.zeehoFrameRate
                config.zeehoVideoMode = settings.zeehoVideoMode
            }
        }
        if self == .motorcycle {
            config.motorcycleProfile = settings.projectionModel?.motorcycle
            config.motorcycleAddress = target.isEmpty ? gateway : target
            config.motorcyclePeripheral = settings.instrumentPeripheral
        }
        if self == .zxmoto { config.zxmotoAddress = target.isEmpty ? gateway : target }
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
