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
        UserDefaults.standard.set(vehicle.id.uuidString, forKey: selectedKey)
    }

    func cycle() {
        guard !vehicles.isEmpty else { return }
        let index = vehicles.firstIndex { $0.id == selectedVehicle.id } ?? 0
        select(vehicles[(index + 1) % vehicles.count])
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
    }

    func delete(_ vehicle: Vehicle) {
        var all = vehicles
        all.removeAll { $0.id == vehicle.id }
        RideStore.shared.removeImage(fileName: vehicle.imageFileName)
        commit(all)
        if selectedVehicle.id == vehicle.id { all.first.map(select) }
    }

    private func commit(_ all: [Vehicle]) {
        cachedVehicles = all
        RideStore.shared.save(vehicles: all)
    }
}
