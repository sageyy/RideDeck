import UIKit

final class RDDashboardSkinViewController: RDSettingsPageHost {
    private let skin: DashboardSkin
    private let settings: VehicleOutputSettings
    private let showsEditor: Bool
    private var lastConfiguration: DashboardSkinConfiguration?
    private var lastUnits: RideUnitSystem?
    private let preview = UIImageView()

    init(skin: DashboardSkin, settings: VehicleOutputSettings, editing: Bool) {
        self.skin = skin
        self.settings = settings
        showsEditor = editing
        super.init(title: "\(skin.title) · \(editing ? CWL("设置") : CWL("预览"))")
        preview.contentMode = .scaleAspectFit
        preview.backgroundColor = .black
        preview.layer.cornerRadius = 12
        preview.clipsToBounds = true
        preview.heightAnchor.constraint(equalTo: preview.widthAnchor,
                                        multiplier: skin == .navigation ? 0.42 : 9.0 / 16).isActive = true
        preview.isAccessibilityElement = true
        preview.accessibilityLabel = CWL("仪表示例预览")
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func buildSections() -> [SettingsSection] {
        let configuration = settings.dashboardConfiguration(for: skin)
        let units = SettingsStore.shared.unitSystem
        if configuration != lastConfiguration || units != lastUnits {
            lastConfiguration = configuration; lastUnits = units
            preview.image = DashboardSkinRenderer.previewImage(configuration: configuration,
                size: skin == .navigation ? CGSize(width: 900, height: 378) : CGSize(width: 800, height: 450), units: units)
        }
        let note = skin == .navigation
            ? CWL("预览使用示例数据和示意地图。投屏时在 CarPlay 打开地图，实时导航会显示在中间。")
            : CWL("预览使用示例数据，不影响骑行记录。")
        let selection: SettingsRow = settings.dashboardSkin == skin
            ? .info(CWL("当前皮肤"), skin.title)
            : .action(CWL("使用这款皮肤"), icon: ("checkmark.circle", .systemTeal)) { [weak self] in
                guard let self else { return }
                self.settings.dashboardSkin = self.skin
                self.reloadPage()
            }
        var sections = [SettingsSection(CWL("预览"), footer: skin.subtitle + "\n" + note, [.view(preview), selection])]
        guard showsEditor else { return sections }
        let fields = DashboardField.allCases
        let rows: [SettingsRow] = skin.slots.map { slot in
            let title = skin.slotTitle(slot)
            let menu = ChoiceMenu(items: fields.map(\.title))
            menu.selectedSegmentIndex = fields.firstIndex(of: configuration[slot]) ?? 0
            menu.accessibilityLabel = title
            menu.addAction(UIAction { [weak self, weak menu] _ in
                guard let self, let index = menu?.selectedSegmentIndex, fields.indices.contains(index) else { return }
                var latest = self.settings.dashboardConfiguration(for: self.skin)
                latest[slot] = fields[index]
                self.settings.setDashboardConfiguration(latest)
                self.reloadPage()
            }, for: .valueChanged)
            return .control(title, menu)
        }
        sections.append(SettingsSection(CWL("替换仪表读数"),
            footer: CWL("车速始终保留；没有数据时显示 —。天气只使用首页同地区的近期缓存，不额外联网。"), rows))
        if skin == .navigation {
            let framings = DashboardMapFraming.allCases
            let menu = ChoiceMenu(items: framings.map(\.title))
            menu.selectedSegmentIndex = framings.firstIndex(of: configuration.mapFraming) ?? 0
            menu.accessibilityLabel = CWL("地图窗口")
            menu.addAction(UIAction { [weak self, weak menu] _ in
                guard let self, let index = menu?.selectedSegmentIndex, framings.indices.contains(index) else { return }
                var latest = self.settings.dashboardConfiguration(for: self.skin)
                latest.mapFraming = framings[index]
                self.settings.setDashboardConfiguration(latest)
                self.reloadPage()
            }, for: .valueChanged)
            sections.append(SettingsSection(CWL("地图窗口"),
                footer: CWL("用于在 CarPlay 打开地图后收起横屏侧栏；看不到完整操作区时请选择完整画面。近方屏和竖屏不裁切。"),
                [.control(CWL("CarPlay 侧栏"), menu)]))
        }
        sections.append(SettingsSection("", [.action(CWL("恢复此皮肤默认设置"), icon: ("arrow.counterclockwise", .systemOrange)) { [weak self] in
            guard let self else { return }
            self.settings.setDashboardConfiguration(DashboardSkinConfiguration(skin: self.skin))
            self.reloadPage()
        }]))
        return sections
    }
}
