import Foundation

@main
struct VehicleModelSmoke {
    static func main() throws {
        precondition(DashboardOutput.selectableModes == [.automatic, .browser, .phone, .airPlay])
        precondition(DashboardOutput.ninebot43.rawValue == 6 && DashboardOutput.zeehoAE2.rawValue == 12)
        let models = VehicleModelCatalog.all
        precondition(Set(models.map(\.id)).count == models.count)
        for brand in VehicleBrand.allCases where brand != .other {
            precondition(!VehicleModelCatalog.models(for: brand).isEmpty)
        }
        for preset in models {
            var vehicle = Vehicle(name: "测试", category: .sport)
            vehicle.selectProjectionModel(preset)
            precondition(vehicle.resolvedBrand == preset.brand && vehicle.projectionModel?.id == preset.id)
            precondition(vehicle.projectionOutput(for: .automatic) == preset.output)
            for override in [DashboardOutput.browser, .phone, .airPlay] {
                precondition(vehicle.projectionOutput(for: override) == override)
            }
            let reloaded = try JSONDecoder().decode(Vehicle.self, from: JSONEncoder().encode(vehicle))
            precondition(reloaded == vehicle)
        }

        let importedProfiles = Set(models.compactMap(\.motorcycle))
        precondition(importedProfiles == Set(MotorcycleProfile.allCases))
        for preset in models {
            if let profile = preset.motorcycle {
                precondition((profile.transport == .easyConn) == preset.output.pxc)
                precondition((profile.transport != .easyConn) == (preset.output == .motorcycle))
                precondition((320...2048).contains(profile.width) && (320...2048).contains(profile.height))
            }
        }
        func model(_ id: String) -> VehicleModelPreset { models.first { $0.id == id }! }
        let la = model("sundiro-ns150la-2026").initialPXCProfile!
        precondition(la.width == 896 && la.height == 768 && la.pxcVariant == .ns150la)
        let rt = model("cyclone-rt150e").initialPXCProfile!
        precondition(rt.width == 480 && rt.height == 720 && rt.fps == 24 && rt.pxcVariant == .ns125la)
        let scoped = rt.scoped(to: UUID(), variant: 0, modelID: "cyclone-rt150e")
        precondition(scoped.packageOverride == rt.packageOverride && scoped.discoversEasyConn && scoped.pxcVariant == rt.pxcVariant)
        precondition(model("sundiro-ns125la-abs").needsCarPlayAudio && model("cyclone-rt150e").needsCarPlayAudio)
        precondition(model("sundiro-ns150gx-2025").initialPXCProfile?.pxcVariant == .ns150gx25)
        precondition(model("sundiro-ns150gx-2026").initialPXCProfile == nil)
        precondition(model("kove-625x").motorcycle?.transport == .yunmo)
        precondition(model("kove-800x-travel23").initialPXCProfile?.pxcVariant == .yilianTravel)
        precondition(model("kove-800x-travel24").motorcycle?.transport == .kove24)
        precondition(model("kove-450rr-erya").motorcycle?.transport == .erya)
        precondition(model("kove-450rr-h264").motorcycle?.transport == .kove450RRH264)
        precondition(model("qianjiang-sai450").output == .qianjiang && model("qianjiang-600rs").initialPXCProfile?.pxcVariant == .qj600RS)
        precondition(model("zhangxue-500rr-2025").output == .zxmoto && model("zhangxue-500rr-2026").defaultAddress == "192.168.21.1")
        precondition(!models.contains { $0.title.contains("NS125LA CBS") })

        let aura = models.first { $0.id == "cfmoto-150aura" }!
        let other = models.first { $0.id != aura.id }!
        precondition(VehicleModelCatalog.suggestedName(current: "", previousModel: nil, nextModel: aura) == "150AURA")
        precondition(VehicleModelCatalog.suggestedName(current: aura.title, previousModel: aura, nextModel: other) == other.title)
        precondition(VehicleModelCatalog.suggestedName(current: aura.title, previousModel: aura, nextModel: nil).isEmpty)
        precondition(VehicleModelCatalog.suggestedName(current: "我的小踏板", previousModel: aura, nextModel: other) == "我的小踏板")
        precondition(VehicleModelCatalog.suggestedName(current: "自定义", previousModel: nil, nextModel: nil) == "自定义")

        // 旧版车辆可没有 modelID；手工选择的仪表搬到型号，不改车辆名称和绑定。
        let original = Vehicle(name: "旧车辆", category: .scooter, wifiSSID: "仪表热点")
        let encoded = try JSONEncoder().encode(original)
        precondition(!String(decoding: encoded, as: UTF8.self).contains("modelID"))
        for legacy in [DashboardOutput.cfmoto, .zhangxue, .ninebot43, .ninebot5, .ninebot7,
                       .tailing, .zeeho62, .zeehoSEPlus, .zeehoAE2] {
            var vehicle = try JSONDecoder().decode(Vehicle.self, from: encoded)
            precondition(vehicle.migrateLegacyProjection(legacy, pxcEnabled: true) == .automatic)
            precondition(vehicle.projectionOutput(for: .automatic) == legacy)
            precondition(vehicle.id == original.id && vehicle.name == original.name && vehicle.wifiSSID == original.wifiSSID)
        }
        var cfmoto = Vehicle(name: "春风", category: .street, brand: .cfmoto)
        precondition(cfmoto.migrateLegacyProjection(.automatic, pxcEnabled: false) == .browser)
        precondition(cfmoto.migrateLegacyProjection(.phone, pxcEnabled: true) == .phone)
        precondition(cfmoto.migrateLegacyProjection(.carLife, pxcEnabled: true) == .automatic)
        var ninebot = Vehicle(name: "九号", category: .scooter, brand: .ninebot)
        precondition(ninebot.projectionOutput(for: .automatic) == .browser, "未选型号时不能猜屏幕尺寸")
        ninebot.modelID = "cfmoto-150aura"
        precondition(ninebot.projectionModel == nil)
        let a = CfmotoProfile.adaptiveCfmoto.scoped(to: original.id, variant: 2, modelID: "a")
        let b = CfmotoProfile.adaptiveCfmoto.scoped(to: original.id, variant: 2, modelID: "b")
        precondition(a.storageKey != b.storageKey)
        var binding = Vehicle(name: "车辆 A", category: .scooter, wifiSSID: "Dashboard-A", wifiPassword: "password",
                              bluetoothIdentifier: UUID().uuidString)
        binding.wifiChannel = 44
        let saved = binding
        precondition(!binding.applyWiFiEdit(ssid: "  ", password: nil, channel: 36, isOpen: true, allowRemoval: false))
        precondition(binding == saved, "误清空 SSID 时不得改动任何已保存字段")
        precondition(binding.boundWiFiSSID == "Dashboard-A" && binding.boundBluetoothDescription == "已绑定设备标识")
        precondition(binding.applyWiFiEdit(ssid: nil, password: "password", channel: 44, isOpen: false, allowRemoval: true))
        precondition(binding.boundWiFiSSID == nil && binding.wifiPassword == nil && binding.wifiIsOpen == nil)
        precondition(binding.wifiChannel == 44, "手动连接仍使用车辆的兼容信道")
        precondition(binding.name == saved.name && binding.id == saved.id && binding.bluetoothIdentifier == saved.bluetoothIdentifier)
        precondition(binding.applyWiFiEdit(ssid: nil, password: nil, channel: 36, isOpen: false, allowRemoval: false),
                     "未绑定仪表的车辆仍可保存")
        precondition(binding.applyWiFiEdit(ssid: "Dashboard-B", password: nil, channel: 36, isOpen: true, allowRemoval: false))
        precondition(binding.boundWiFiSSID == "Dashboard-B" && binding.wifiIsOpen == true)
        print("车辆型号、自动输出、旧版迁移和 Wi-Fi 绑定保护测试通过")
    }
}
