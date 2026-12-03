import Foundation

/// 车型与仪表预设是车辆档案的一部分。车款/固件不同，可退回通用仪表预设。
struct VehicleModelPreset {
    let id: String
    let brand: VehicleBrand
    let title: String
    let output: DashboardOutput
    let category: VehicleCategory?
    let initialPXCProfile: CfmotoProfile?
    let motorcycle: MotorcycleProfile?
    let defaultAddress: String
    let experimental: Bool

    var selectionTitle: String { experimental ? title + "（实验）" : title }
    var needsCarPlayAudio: Bool { motorcycle == .sundiroNS125LA || motorcycle == .zongshenRT150E }

    init(_ id: String, _ brand: VehicleBrand, _ title: String, _ output: DashboardOutput,
         _ category: VehicleCategory? = nil, pxc: CfmotoProfile? = nil, motorcycle: MotorcycleProfile? = nil,
         address: String? = nil, experimental: Bool = false) {
        self.id = id
        self.brand = brand
        self.title = title
        self.output = output
        self.category = category
        self.motorcycle = motorcycle
        self.initialPXCProfile = pxc ?? (motorcycle?.transport == .easyConn ? motorcycle?.pxcProfile : nil)
        self.defaultAddress = address ?? motorcycle?.defaultAddress ?? ""
        self.experimental = experimental
    }
}

enum VehicleModelCatalog {
    /// 新增车辆时，空名称或仍沿用旧型号的名称随型号选择更新。
    static func suggestedName(current: String, previousModel: VehicleModelPreset?, nextModel: VehicleModelPreset?) -> String {
        let name = current.trimmingCharacters(in: .whitespacesAndNewlines)
        guard name.isEmpty || name == previousModel?.title else { return current }
        return nextModel?.title ?? ""
    }

    // 在售车型的公开资料及实测范围见 docs/vehicle-projection-models.md。
    private static let modelList: [VehicleModelPreset] = [
        .init("cfmoto-150aura", .cfmoto, "150AURA", .cfmoto, .scooter, pxc: .sixInch),
        .init("cfmoto-450sr", .cfmoto, "450SR（6.2 寸版）", .cfmoto, .sport, pxc: .sixInch),
        .init("cfmoto-450sr-s", .cfmoto, "450SR-S", .cfmoto, .sport, pxc: .fiveInch),
        .init("cfmoto-450mt", .cfmoto, "450MT", .cfmoto, .adv, pxc: .fiveInch),
        .init("cfmoto-675sr-r", .cfmoto, "675SR-R", .cfmoto, .sport, motorcycle: .cfmoto675SRR, experimental: true),
        .init("cfmoto-675nk", .cfmoto, "675NK", .cfmoto, .street, pxc: .fiveInch),
        .init("cfmoto-700mt", .cfmoto, "700MT", .cfmoto, .adv, motorcycle: .cfmoto700MT, experimental: true),
        .init("cfmoto-800mt-x", .cfmoto, "800MT-X", .cfmoto, .adv),
        .init("zhangxue-500rr", .zhangxue, "500RR", .zhangxue, .sport, pxc: .zhangxue500RR),
        .init("zhangxue-500rr-2025", .zhangxue, "500RR（2025 款专用）", .zxmoto, .sport, address: "192.168.13.1", experimental: true),
        .init("zhangxue-500rr-2026", .zhangxue, "500RR（2026 款专用）", .zxmoto, .sport, address: "192.168.21.1", experimental: true),
        .init("zhangxue-820rr", .zhangxue, "820RR", .zhangxue, .sport, pxc: .zhangxue820RR),
        .init("zhangxue-820r", .zhangxue, "820R", .zhangxue, .street, pxc: .zhangxue820R),
        .init("sundiro-ns150gx-2026", .sundiroHonda, "NS150GX（2026 款）", .cfmoto, .scooter),
        .init("sundiro-ns150la-2026", .sundiroHonda, "NS150LA（2026 款）", .cfmoto, .scooter, motorcycle: .ns150la, experimental: true),
        .init("sundiro-ns150es", .sundiroHonda, "NS150ES", .cfmoto, .scooter),
        .init("wuyang-nwt150-2026", .wuyangHonda, "NWT150（2026 款）", .cfmoto, .scooter),
        .init("cfmoto-800mt", .cfmoto, "800MT", .cfmoto, .adv, motorcycle: .cfmoto800MT, experimental: true),
        .init("cfmoto-500sr", .cfmoto, "500SR", .cfmoto, .sport, motorcycle: .cfmoto500SR, experimental: true),
        .init("sundiro-ns125la-abs", .sundiroHonda, "NS125LA ABS（2025/2026 款 · 5 寸 TFT）", .cfmoto, .scooter, motorcycle: .sundiroNS125LA),
        .init("sundiro-ns150gx-2025", .sundiroHonda, "NS150GX（2025 款）", .cfmoto, .scooter, motorcycle: .ns150gx25),
        .init("cyclone-rt150e", .cyclone, "RT150E（5 寸 TFT 竖屏）", .cfmoto, .scooter, motorcycle: .zongshenRT150E, experimental: true),
        .init("benelli-trk502", .benelli, "TRK 502", .cfmoto, .adv, motorcycle: .benelliTRK, experimental: true),
        .init("benelli-trk702", .benelli, "TRK 702", .cfmoto, .adv, motorcycle: .benelliTRK, experimental: true),
        .init("benelli-trk702x", .benelli, "TRK 702X", .cfmoto, .adv, motorcycle: .benelliTRK, experimental: true),
        .init("voge-ds800x", .voge, "DS800X", .cfmoto, .adv, motorcycle: .vogeDS800X, experimental: true),
        .init("voge-sr150c", .voge, "SR150C", .cfmoto, .scooter, motorcycle: .vogeSR150C, experimental: true),
        .init("zontes-368e", .zontes, "368E", .cfmoto, .scooter, motorcycle: .zontes368E, experimental: true),
        .init("zontes-368g", .zontes, "368G", .cfmoto, .scooter, motorcycle: .zontes368G, experimental: true),
        .init("zontes-703rr", .zontes, "703RR", .cfmoto, .sport, motorcycle: .zontes703RR, experimental: true),
        .init("qianjiang-srt550", .qianjiang, "SRT550", .cfmoto, .adv, motorcycle: .qjSRT550, experimental: true),
        .init("qianjiang-600rs", .qianjiang, "赛 600RS 竞技版（2026 款）", .cfmoto, .sport, motorcycle: .qjSaisai600RS, experimental: true),
        .init("kove-625x", .kove, "625X", .motorcycle, .adv, motorcycle: .kove625X),
        .init("morini-xcape1200", .morini, "X-Cape 1200", .motorcycle, .adv, motorcycle: .moriniXCape1200, experimental: true),
        .init("kove-450rally", .kove, "450 Rally", .motorcycle, .adv, motorcycle: .kove450Rally, experimental: true),
        .init("kove-800x", .kove, "800X（ThinkerRide）", .motorcycle, .adv, motorcycle: .kove800X, experimental: true),
        .init("kove-800x-travel23", .kove, "800X（2023 款旅行版）", .cfmoto, .adv, motorcycle: .kove800XEasyConn, experimental: true),
        .init("kove-800x-travel24", .kove, "800X（2024 款旅行版）", .motorcycle, .adv, motorcycle: .kove800XTravel24, experimental: true),
        .init("kove-800x-hard", .kove, "800X 硬汉", .motorcycle, .adv, motorcycle: .kove800XHard, experimental: true),
        .init("kove-450r-mi1", .kove, "450R 曼岛一代", .motorcycle, .sport, motorcycle: .kove450R, experimental: true),
        .init("kove-450rr-erya", .kove, "450RR 曼岛二代（Erya）", .motorcycle, .sport, motorcycle: .kove450RR, experimental: true),
        .init("kove-450rr-h264", .kove, "450RR 曼岛Ⅱ（H.264）", .motorcycle, .sport, motorcycle: .kove450RRManIsland2, experimental: true),
        .init("kove-450rr-hp", .kove, "450RR 高性能版", .cfmoto, .sport, motorcycle: .kove450RRHighPerf, experimental: true),
        .init("kove-650", .kove, "650（ITY）", .motorcycle, .adv, motorcycle: .kove650, experimental: true),
        .init("kove-erya", .kove, "通用仪表（Erya）", .motorcycle, motorcycle: .koveInstrument, experimental: true),
        .init("shouqu-43", .shouqu, "4.3 寸（JPEG）", .motorcycle, .scooter, motorcycle: .shouqu),
        .init("shouqu-5h264", .shouqu, "5 寸（H.264）", .motorcycle, .scooter, motorcycle: .shouqu5, experimental: true),
        .init("shouqu-5jpeg", .shouqu, "5 寸（JPEG）", .motorcycle, .scooter, motorcycle: .shouqu5JPEG, experimental: true),
        .init("shouqu-62", .shouqu, "6.2 寸（H.264）", .motorcycle, .scooter, motorcycle: .shouqu62, experimental: true),
        .init("qianjiang-sai450", .qianjiang, "赛 450", .qianjiang, .sport, experimental: true),
        .init("qianjiang-xiao650", .qianjiang, "骁 650", .qianjiang, .adv, experimental: true),
        .init("zeeho-ae4i-pro-plus", .zeeho, "AE4i Pro+（6.2 寸）", .zeehoAE4i, .scooter, experimental: true),
        .init("zeeho-ae5i-pro", .zeeho, "AE5i Pro（6.2 寸）", .zeehoAE5i, .scooter, experimental: true),
        .init("ninebot-n1-90", .ninebot, "N1 90（4.3 寸）", .ninebot43, .scooter),
        .init("ninebot-m3-95c-max", .ninebot, "M3 95C MAX（5 寸）", .ninebot5, .scooter),
        .init("ninebot-e300p-mk2", .ninebot, "E300P MK2（7 寸）", .ninebot7, .scooter),
        .init("zeeho-ae4-max2-plus", .zeeho, "AE4 MAX2+（6.2 寸）", .zeeho62, .scooter),
        .init("zeeho-se-plus", .zeeho, "SE+（5 / 5.5 寸）", .zeehoSEPlus, .scooter),
        .init("zeeho-ae2-pro", .zeeho, "AE2 Pro（5 寸）", .zeehoAE2, .scooter)
    ]
    // 保留通用仪表选项，同时让旧版手动选择的输出可无损迁移。
    private static let instrumentList: [VehicleModelPreset] = [
        .init("cfmoto-pxc", .cfmoto, "通用 PXC 仪表", .cfmoto),
        .init("zhangxue-pxc", .zhangxue, "通用 PXC 仪表", .zhangxue),
        .init("sundiro-pxc", .sundiroHonda, "通用 PXC 仪表", .cfmoto),
        .init("wuyang-pxc", .wuyangHonda, "通用 PXC 仪表", .cfmoto),
        .init("ninebot-43", .ninebot, "通用 4.3 寸仪表", .ninebot43, .scooter),
        .init("ninebot-5", .ninebot, "通用 5 寸仪表", .ninebot5, .scooter),
        .init("ninebot-7", .ninebot, "通用 7 寸仪表", .ninebot7, .scooter),
        .init("tailg-tl-dash-v2", .tailg, "TL-DASH-V2（4.3 寸）", .tailing, .scooter)
    ]

    static let all = modelList + instrumentList

    static func models(for brand: VehicleBrand) -> [VehicleModelPreset] { all.filter { $0.brand == brand } }

    static func legacyModel(for output: DashboardOutput) -> VehicleModelPreset? {
        guard output.rawValue <= DashboardOutput.phone.rawValue else { return nil }
        return instrumentList.first { $0.output == output } ?? modelList.first { $0.output == output }
    }
}

extension VehicleBrand {
    var defaultInstrumentOutput: DashboardOutput? {
        switch self {
        case .cfmoto, .sundiroHonda, .wuyangHonda: return .cfmoto
        case .zhangxue: return .zhangxue
        case .tailg: return .tailing // 目前仅有 TL-DASH-V2 配置。
        default: return nil // 九号、极核不能只凭品牌猜测屏幕/协议版本。
        }
    }
}

extension Vehicle {
    var projectionModel: VehicleModelPreset? {
        guard let modelID else { return nil }
        return VehicleModelCatalog.models(for: resolvedBrand).first { $0.id == modelID }
    }

    mutating func selectProjectionModel(_ model: VehicleModelPreset?) {
        guard let model else { modelID = nil; return }
        brand = model.brand
        modelID = model.id
        if let category = model.category { self.category = category }
    }

    /// 将旧版仪表输出变成车型，浏览器 / 本机 / AirPlay 的明确选择保持不变。
    mutating func migrateLegacyProjection(_ selected: DashboardOutput, pxcEnabled: Bool) -> DashboardOutput {
        if !selected.isSelectableMode {
            if modelID == nil, let model = VehicleModelCatalog.legacyModel(for: selected) {
                selectProjectionModel(model)
            }
            return .automatic
        }
        if selected == .automatic, !pxcEnabled, modelID == nil,
           resolvedBrand.defaultInstrumentOutput?.pxc == true { return .browser }
        return selected
    }

    func projectionOutput(for selected: DashboardOutput) -> DashboardOutput {
        if selected.isSelectableMode, selected != .automatic { return selected }
        return projectionModel?.output ?? resolvedBrand.defaultInstrumentOutput ?? .browser
    }
}
