import Foundation

struct VehicleCareLog: Codable, Equatable {
    var oilIntervalKm: Double?
    var entries: [VehicleCareEntry] = []

    var latestOdometer: Double? { entries.first?.odometer }
    var lastOil: VehicleCareEntry? { entries.first { $0.kind == .oil } }
    var oilRemainingKm: Double? {
        guard let oilIntervalKm, let lastOil, let latestOdometer else { return nil }
        return lastOil.odometer + oilIntervalKm - latestOdometer
    }

    /// 以上次到本次满箱里程计算，包含期间的非满箱加油；缺少油量时不估算。
    var recentFuelConsumption: Double? {
        let fuel = entries.filter { $0.kind == .fuel }
        guard let current = fuel.firstIndex(where: { $0.fullTank }),
              let previous = fuel[(current + 1)...].firstIndex(where: { $0.fullTank }) else { return nil }
        let distance = fuel[current].odometer - fuel[previous].odometer
        let refills = fuel[current..<previous]
        let amounts = refills.compactMap(\.amount)
        guard distance > 0, amounts.count == refills.count else { return nil }
        return amounts.reduce(0, +) * 100 / distance
    }
}

struct VehicleCareEntry: Codable, Identifiable, Equatable {
    enum Kind: String, Codable, CaseIterable {
        case odometer, oil, tire, fuel, charge

        var title: String {
            switch self {
            case .odometer: return "仪表里程"
            case .oil: return "换机油"
            case .tire: return "胎压检查"
            case .fuel: return "加油"
            case .charge: return "充电"
            }
        }

        var amountUnit: String? {
            switch self {
            case .fuel: return "L"
            case .charge: return "kWh"
            default: return nil
            }
        }
    }

    var id = UUID()
    var date = Date()
    var kind: Kind
    var odometer: Double
    var amount: Double?
    var fullTank = false
    var note = ""
}

struct VehicleCareStore {
    var defaults = UserDefaults.standard
    private func key(_ id: UUID) -> String { "ridedeck.vehicleCare.\(id.uuidString)" }

    func load(_ id: UUID) -> VehicleCareLog {
        guard let data = defaults.data(forKey: key(id)), let result = try? JSONDecoder().decode(VehicleCareLog.self, from: data) else {
            return VehicleCareLog()
        }
        return result
    }

    @discardableResult
    func save(_ log: VehicleCareLog, for id: UUID) -> Bool {
        guard let data = try? JSONEncoder().encode(log) else { return false }
        defaults.set(data, forKey: key(id))
        return true
    }
}
