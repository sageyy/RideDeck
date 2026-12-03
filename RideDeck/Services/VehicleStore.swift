import Foundation

/// 多车辆档案与当前选中车辆。切换车辆会同步主页卡片与新建骑行记录。
final class VehicleStore {
    static let shared = VehicleStore()

    private let selectedKey = "ridedeck.selectedVehicleID"
    private var cachedVehicles: [Vehicle]?

    private init() {}

    var vehicles: [Vehicle] {
        if cachedVehicles == nil {
            var stored = RideStore.shared.vehicles()
            if stored.isEmpty {
                stored = Vehicle.presets
                RideStore.shared.save(vehicles: stored)
            }
            cachedVehicles = stored
        }
        return cachedVehicles ?? []
    }

    var selectedVehicle: Vehicle {
        let id = UserDefaults.standard.string(forKey: selectedKey).flatMap(UUID.init)
        return vehicles.first { $0.id == id } ?? vehicles.first ?? Vehicle(name: "我的爱车", category: .sport)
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
        var all = vehicles.filter { $0.id != vehicle.id }
        if all.isEmpty { all = [Vehicle(name: "我的爱车", category: .sport)] }
        if wasSelected {
            if CarPlayService.shared.isRunning { CarPlayService.shared.disconnect() }
            if !RideRecorder.shared.snapshot.isRecording {
                TelemetryService.shared.applyLeanMount(LeanMountPreferences().mount(for: all[0].id))
            }
            UserDefaults.standard.set(all[0].id.uuidString, forKey: selectedKey)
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
