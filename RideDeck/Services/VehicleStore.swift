import Foundation

/// 多车辆档案与当前选中车辆。切换车辆会同步主页卡片与新建骑行记录。
final class VehicleStore {
    static let shared = VehicleStore()

    private let selectedKey = "ridedeck.selectedVehicleID"
    private let presetCleanupKey = "ridedeck.vehicles.didRemoveBuiltInPresets"
    private var cachedVehicles: [Vehicle]?
    private let placeholderVehicle = Vehicle(name: "我的爱车", category: .sport)

    private init() {}

    var vehicles: [Vehicle] {
        if cachedVehicles == nil { cachedVehicles = RideStore.shared.vehicles() }
        return cachedVehicles ?? []
    }

    var selectedVehicle: Vehicle {
        let id = UserDefaults.standard.string(forKey: selectedKey).flatMap(UUID.init)
        return vehicles.first { $0.id == id } ?? vehicles.first ?? placeholderVehicle
    }

    func select(_ vehicle: Vehicle) {
        if selectedVehicle.id != vehicle.id {
            if CarPlayService.shared.isRunning { CarPlayService.shared.disconnect() }
            if !RideRecorder.shared.snapshot.isRecording {
                TelemetryService.shared.applyLeanMount(LeanMountPreferences().mount(for: vehicle.id))
            }
        }
        UserDefaults.standard.set(vehicle.id.uuidString, forKey: selectedKey)
        applyBinding(for: vehicle)
    }

    /// 旧版每车手工选的仪表移到车型字段，IP、音频及其他输出偏好仍保留。
    func migrateLegacyInstrumentModels() {
        let key = "ridedeck.vehicleModels.didMigrate"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        var updated = vehicles
        var overrides: [(VehicleOutputSettings, DashboardOutput)] = []
        for index in updated.indices {
            let output = VehicleOutputSettings(vehicle: updated[index])
            let previous = output.legacyStoredDashboardOutput
            let mode = updated[index].migrateLegacyProjection(previous, pxcEnabled: output.legacyPXCEnabled)
            if mode != previous { overrides.append((output, mode)) }
        }
        if updated != vehicles { commit(updated) }
        for (output, mode) in overrides { output.dashboardOutput = mode }
        UserDefaults.standard.set(true, forKey: key)
    }

    /// 旧版自动写入的四辆示例车不再预置；只清理未填写过绑定或备注的示例，保留用户同名录入。
    func removeBuiltInPresetsIfNeeded() {
        guard !UserDefaults.standard.bool(forKey: presetCleanupKey) else { return }
        UserDefaults.standard.set(true, forKey: presetCleanupKey)
        let presetNames = Set(Vehicle.presets.map(\.name))
        let stored = vehicles
        let cleaned = stored.filter { vehicle in
            guard presetNames.contains(vehicle.name) else { return true }
            return vehicle.imageFileName != nil || !vehicle.note.isEmpty ||
                vehicle.wifiSSID != nil || vehicle.wifiPassword != nil ||
                vehicle.bluetoothName != nil || vehicle.bluetoothIdentifier != nil ||
                vehicle.handlebarBindings != nil || vehicle.handlebarSignatures != nil ||
                vehicle.modelID != nil
        }
        guard cleaned.count != stored.count else { return }
        commit(cleaned)
        if let selected = UserDefaults.standard.string(forKey: selectedKey).flatMap(UUID.init),
           !cleaned.contains(where: { $0.id == selected }) {
            UserDefaults.standard.removeObject(forKey: selectedKey)
        }
    }

    /// 把车辆的 Wi-Fi / 蓝牙绑定写入连接服务；App 启动时也调用一次。
    func applyBindingForSelectedVehicle() {
        applyBinding(for: selectedVehicle)
    }

    private func applyBinding(for vehicle: Vehicle) {
        InstrumentWiFiService.shared.configure(ssid: vehicle.wifiSSID ?? "", password: vehicle.wifiPassword ?? "",
                                                    channel: vehicle.wifiChannel ?? 36, isOpen: vehicle.wifiIsOpen ?? false)
        InstrumentBluetoothService.shared.configure(vehicleID: vehicle.id, name: vehicle.bluetoothName, identifier: vehicle.bluetoothIdentifier)
        // 车辆切换后手把按键方案也跟着切换。
        HandlebarKeyService.shared.refresh()
        if SettingsStore.shared.autoJoinDashboardWiFi,
           let ssid = vehicle.wifiSSID, !ssid.isEmpty,
           !InstrumentWiFiService.shared.isConnected {
            InstrumentWiFiService.shared.joinIfNeeded()
        }
    }

    func add(_ vehicle: Vehicle) {
        var all = vehicles
        all.append(vehicle)
        commit(all)
        select(vehicle)
    }

    func update(_ vehicle: Vehicle) {
        var all = vehicles
        if let index = all.firstIndex(where: { $0.id == vehicle.id }) { all[index] = vehicle }
        commit(all)
        // 编辑当前车辆后立即套用新的 Wi-Fi / 蓝牙绑定。
        if selectedVehicle.id == vehicle.id { applyBinding(for: vehicle) }
    }

    func delete(_ vehicle: Vehicle) {
        let wasSelected = selectedVehicle.id == vehicle.id
        let all = vehicles.filter { $0.id != vehicle.id }
        if wasSelected {
            if CarPlayService.shared.isRunning { CarPlayService.shared.disconnect() }
            if !RideRecorder.shared.snapshot.isRecording {
                let nextID = all.first?.id ?? placeholderVehicle.id
                TelemetryService.shared.applyLeanMount(LeanMountPreferences().mount(for: nextID))
            }
            UserDefaults.standard.removeObject(forKey: selectedKey)
        }
        RideStore.shared.removeImage(fileName: vehicle.imageFileName)
        VehicleOutputPreferenceStore().remove(vehicleID: vehicle.id)
        CarScreenStore.remove(vehicleID: vehicle.id)
        LeanMountPreferences().save(nil, for: vehicle.id)
        commit(all)
        if wasSelected { applyBindingForSelectedVehicle() }
    }

    private func commit(_ all: [Vehicle]) {
        cachedVehicles = all
        RideStore.shared.save(vehicles: all)
        HandlebarKeyService.shared.refresh()
    }
}
