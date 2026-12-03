import UIKit

final class RideTimelineViewController: RDSettingsPageHost {
    private struct Event {
        let title: String
        let point: TrackPoint
        let symbol: String
        var marker: RideMarker?
    }
    private var record: RideRecord
    private let route: [[TrackPoint]]
    var onPick: ((TrackPoint) -> Void)?
    var onChange: ((RideRecord) -> Void)?

    init(record: RideRecord) {
        self.record = record
        self.route = RideRoute.segments(record.track)
        super.init(title: "骑行时间线")
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(closePage))
    }

    override func buildSections() -> [SettingsSection] {
        var events = (record.markers ?? []).map { Event(title: $0.title, point: $0.point, symbol: "mappin.circle.fill", marker: $0) }
        if let start = route.first?.first { events.append(Event(title: "起点", point: start, symbol: "location.circle")) }
        if let end = route.last?.last, end != route.first?.first { events.append(Event(title: "终点", point: end, symbol: "flag.checkered")) }
        events += RideRoute.stops(in: route).map {
            Event(title: "估计停留 \(Int($0.duration / 60)) 分钟", point: $0.point, symbol: "pause.circle")
        }
        for segment in route.dropFirst() {
            if let point = segment.first { events.append(Event(title: "轨迹重新开始", point: point, symbol: "point.topleft.down.to.point.bottomright.curvepath")) }
        }
        let rows: [SettingsRow] = events.sorted { $0.point.timestamp < $1.point.timestamp }.map { event in
            .action(event.title, icon: (event.symbol, .systemOrange), detail: {
                "\(event.point.timestamp.formatted(date: .omitted, time: .standard)) · \(String(format: "%.0f", event.point.speed)) km/h · \(String(format: "%.0f", event.point.altitude)) m"
            }) { [weak self] in self?.open(event) }
        }
        return [SettingsSection("本次骑行", footer: "停留根据连续低速定位估算，GPS 中断不会算作停留。标记可补填名称和分类。", rows.isEmpty ? [.info("暂无位置事件", "")] : rows)]
    }

    @objc private func closePage() { dismiss(animated: true) }

    private func open(_ event: Event) {
        let alert = UIAlertController(title: event.title, message: nil, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "在轨迹上查看", style: .default) { [weak self] _ in
            let onPick = self?.onPick
            self?.dismiss(animated: true) { onPick?(event.point) }
        })
        alert.addAction(UIAlertAction(title: "去这里", style: .default) { [weak self] _ in
            guard let self else { return }
            RideSharing.navigate(to: event.point, name: event.title, from: self, anchor: self.view)
        })
        if let marker = event.marker {
            alert.addAction(UIAlertAction(title: "编辑标记", style: .default) { [weak self] _ in self?.edit(marker) })
            alert.addAction(UIAlertAction(title: "删除标记…", style: .destructive) { [weak self] _ in self?.confirmDelete(marker) })
        }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        present(alert, animated: true)
    }

    private func edit(_ marker: RideMarker) {
        let alert = UIAlertController(title: "编辑标记", message: "名称可留空，选择下方的分类保存。", preferredStyle: .alert)
        alert.addTextField { $0.text = marker.name; $0.placeholder = "地点名称" }
        for kind in RideMarkerKind.allCases {
            alert.addAction(UIAlertAction(title: (kind == marker.kind ? "✓ " : "") + kind.title, style: .default) { [weak self, weak alert] _ in
                guard let self else { return }
                var edited = marker
                edited.kind = kind
                edited.name = String((alert?.textFields?.first?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(48))
                self.updateMarkers { list in
                    if let index = list.firstIndex(where: { $0.id == edited.id }) { list[index] = edited }
                }
            })
        }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        present(alert, animated: true)
    }

    private func confirmDelete(_ marker: RideMarker) {
        let alert = UIAlertController(title: "删除这个标记？", message: "骑行轨迹不受影响。", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "删除", style: .destructive) { [weak self] _ in
            self?.updateMarkers { $0.removeAll { $0.id == marker.id } }
        })
        present(alert, animated: true)
    }

    private func updateMarkers(_ update: (inout [RideMarker]) -> Void) {
        var next = record
        var markers = next.markers ?? []
        update(&markers)
        next.markers = markers
        guard RideStore.shared.save(record: next) else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                let alert = UIAlertController(title: "未能保存标记", message: "原记录未修改，请稍后重试。", preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "好", style: .cancel))
                self?.present(alert, animated: true)
            }
            return
        }
        record = next
        onChange?(next)
        reloadPage()
    }
}
