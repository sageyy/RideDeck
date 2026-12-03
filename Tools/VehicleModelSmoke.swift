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
