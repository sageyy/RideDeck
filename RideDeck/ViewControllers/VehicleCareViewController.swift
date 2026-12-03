import UIKit

/// 每辆车独立的补能、维护与仪表里程手账。
final class VehicleCareViewController: RDSettingsPageHost {
    private let vehicle: Vehicle
    private let store = VehicleCareStore()

    init(vehicle: Vehicle) {
        self.vehicle = vehicle
        super.init(title: "保养与补能")
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func buildSections() -> [SettingsSection] {
        let log = store.load(vehicle.id)
        let total = RideStore.shared.records(vehicleID: vehicle.id).reduce(0) { $0 + $1.distance }
        let oil: String
        if let remaining = log.oilRemainingKm {
            oil = remaining <= 0 ? "已到换油里程" : "还差 \(km(remaining))"
        } else { oil = log.oilIntervalKm == nil ? "未设置周期" : "等待换机油记录" }
        var summary: [SettingsRow] = [
            .info("车辆", vehicle.name),
            .info("最近填写的仪表里程", log.latestOdometer.map(km) ?? "未填写"),
            .info("App 已记录里程", km(total)),
            .info("机油提醒", oil),
            .info("上次检查胎压", log.entries.first { $0.kind == .tire }?.date.formatted(date: .abbreviated, time: .omitted) ?? "暂无"),
            .info("满箱法油耗", log.recentFuelConsumption.map { String(format: "%.2f L/100 km", $0) } ?? "数据不足"),
            .action("设置换油周期", icon: ("calendar.badge.clock", .systemOrange),
                    detail: { [weak self] in log.oilIntervalKm.flatMap { self?.km($0) } }) { [weak self] in self?.editInterval() }
        ]
        summary += VehicleCareEntry.Kind.allCases.map { kind in
            .action("记一笔：\(kind.title)", icon: ("plus.circle", .systemBlue)) { [weak self] in self?.addEntry(kind) }
        }
        let history: [SettingsRow] = log.entries.map { entry in
            let amount = entry.amount.flatMap { value in entry.kind.amountUnit.map { String(format: "%.2f %@", value, $0) } }
            let details = [entry.date.formatted(date: .abbreviated, time: .shortened), km(entry.odometer), amount,
                           entry.fullTank ? "加满" : nil, entry.note.isEmpty ? nil : entry.note]
                .compactMap { $0 }.joined(separator: " · ")
            var row = SettingsRow.guide(entry.kind.title, icon: ("wrench.and.screwdriver", .systemGray), details)
            row.onDelete = { [weak self] in self?.remove(entry) }
            return row
        }
        return [
            SettingsSection("车辆手账", footer: "换油提醒使用你填写的仪表里程，不把不完整的 App 里程当成车辆总里程。周期请按车辆手册设置。", summary),
            SettingsSection("历史记录", footer: "加油时填升数并标注是否加满，连续两次加满后可估算油耗。记录仅保存在本机。", history.isEmpty ? [.info("暂无记录", "")] : history)
        ]
    }

    private func km(_ value: Double) -> String { String(format: "%.1f km", value) }

    private func editInterval() {
        let log = store.load(vehicle.id)
        let alert = UIAlertController(title: "换油周期", message: "以公里计，留空关闭提醒。", preferredStyle: .alert)
        alert.addTextField { field in
            field.keyboardType = .decimalPad
            field.placeholder = "按车辆手册填写"
            field.text = log.oilIntervalKm.map { String(format: "%.0f", $0) }
        }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "保存", style: .default) { [weak self, weak alert] _ in
            guard let self else { return }
            let text = alert?.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let interval = self.number(text)
            guard text.isEmpty || interval.map({ (1...100_000).contains($0) }) == true else {
                self.notice("请输入有效的换油公里数。"); return
            }
            var updated = self.store.load(self.vehicle.id)
            updated.oilIntervalKm = interval
            self.save(updated)
        })
        present(alert, animated: true)
    }

    private func addEntry(_ kind: VehicleCareEntry.Kind) {
        let alert = UIAlertController(title: kind.title, message: "请按仪表读数填写，不使用 App 骑行里程。", preferredStyle: .alert)
        alert.addTextField { field in
            field.placeholder = "当前仪表总里程（km）"
            field.keyboardType = .decimalPad
            field.text = self.store.load(self.vehicle.id).latestOdometer.map { String(format: "%.1f", $0) }
        }
        if let unit = kind.amountUnit {
            alert.addTextField { field in
                field.placeholder = "补能量（\(unit)，选填）"
                field.keyboardType = .decimalPad
            }
        }
        alert.addTextField { $0.placeholder = kind == .tire ? "前后胎压、备注（选填）" : "备注（选填）" }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        let saveEntry: (Bool) -> Void = { [weak self, weak alert] fullTank in
            guard let self, let fields = alert?.textFields else { return }
            var log = self.store.load(self.vehicle.id)
            guard let odometer = self.number(fields.first?.text), (0...9_999_999).contains(odometer),
                  odometer >= (log.latestOdometer ?? 0) else {
                self.notice("里程不能小于上次填写的仪表里程。填错可先删除对应记录。"); return
            }
            let amountText = kind.amountUnit == nil ? "" : fields[1].text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let amount = self.number(amountText)
            guard amountText.isEmpty || amount.map({ $0 > 0 && $0 <= 10_000 }) == true else {
                self.notice("请输入有效的补能量。"); return
            }
            let note = fields.last?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            log.entries.insert(VehicleCareEntry(kind: kind, odometer: odometer, amount: amount,
                                                fullTank: fullTank, note: String(note.prefix(160))), at: 0)
            self.save(log)
        }
        if kind == .fuel {
            alert.addAction(UIAlertAction(title: "保存 · 加满", style: .default) { _ in saveEntry(true) })
            alert.addAction(UIAlertAction(title: "保存 · 未加满", style: .default) { _ in saveEntry(false) })
        } else {
            alert.addAction(UIAlertAction(title: "保存", style: .default) { _ in saveEntry(false) })
        }
        present(alert, animated: true)
    }

    private func number(_ text: String?) -> Double? {
        guard let text else { return nil }
        return Double(text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: "."))
    }

    private func save(_ log: VehicleCareLog) {
        if store.save(log, for: vehicle.id) { reloadPage() }
        else { notice("保存失败，请稍后重试。") }
    }

    private func remove(_ entry: VehicleCareEntry) {
        var log = store.load(vehicle.id)
        log.entries.removeAll { $0.id == entry.id }
        save(log)
    }

    private func notice(_ message: String) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            let alert = UIAlertController(title: "车辆手账", message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "好", style: .cancel))
            self?.present(alert, animated: true)
        }
    }
}
