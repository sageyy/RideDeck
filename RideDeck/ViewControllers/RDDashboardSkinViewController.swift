import UIKit

final class RDDashboardSkinViewController: RDSettingsPageHost {
    private let skin: DashboardSkin
    private let settings: VehicleOutputSettings
    private let showsEditor: Bool
    private var lastConfiguration: DashboardSkinConfiguration?
    private var lastUnits: RideUnitSystem?
    private var lastNavigation: DashboardSkinRenderer.NavigationPreview?
    private let preview = UIImageView()
    private let mapSwitch = UISwitch()
    private var previewAspect: NSLayoutConstraint?
    private let exampleMenu = ChoiceMenu(items: DashboardSkinRenderer.MapExample.allCases.map(\.title))

    init(skin: DashboardSkin, settings: VehicleOutputSettings, editing: Bool) {
        self.skin = skin
        self.settings = settings
        showsEditor = editing
        super.init(title: "\(skin.title) · \(editing ? CWL("设置") : CWL("预览"))")
        preview.contentMode = .scaleAspectFit
        preview.backgroundColor = .black
        preview.layer.cornerRadius = GlassDesign.controlRadius
        preview.layer.cornerCurve = .continuous
        preview.clipsToBounds = true
        updatePreviewAspect(skin.supportsMapWindow ? 0.48 : 9.0 / 16)
        preview.isAccessibilityElement = true
        preview.accessibilityLabel = CWL("仪表示例预览")
        mapSwitch.accessibilityLabel = CWL("显示中央地图")
        mapSwitch.addTarget(self, action: #selector(changeMapVisibility(_:)), for: .valueChanged)
        exampleMenu.selectedSegmentIndex = 1 // Start with the bright, active-navigation example.
        exampleMenu.accessibilityLabel = CWL("地图示例")
        exampleMenu.addTarget(self, action: #selector(refreshPreview), for: .valueChanged)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func viewDidLoad() {
        super.viewDidLoad()
        if skin.supportsMapWindow {
            NotificationCenter.default.addObserver(self, selector: #selector(projectionChanged),
                                                   name: .carPlayStatusChanged, object: nil)
        }
    }

    /// Use the negotiated output shape (or the selected vehicle's profile before connection).
    /// Only redraw the static diagram when the dimensions, example or skin content change.
    @objc private func refreshPreview() {
        let configuration = settings.dashboardConfiguration(for: skin)
        let units = SettingsStore.shared.unitSystem
        let navigation: DashboardSkinRenderer.NavigationPreview?
        if skin.supportsMapWindow {
            let projection = CarPlayService.shared.layoutPreview(for: settings)
            let example: DashboardSkinRenderer.MapExample = exampleMenu.selectedSegmentIndex == 0 ? .browse : .route
            navigation = .init(canvasSize: projection.size, sourceSize: projection.sourceSize,
                               videoInsets: projection.videoInsets, sidebarOnRight: projection.rightHandDrive,
                               example: example)
        } else {
            navigation = nil
        }
        guard configuration != lastConfiguration || units != lastUnits || navigation != lastNavigation else { return }
        lastConfiguration = configuration; lastUnits = units; lastNavigation = navigation
        if let navigation {
            // A tall preview is letterboxed in the phone, not cropped or squeezed.
            updatePreviewAspect(min(1.1, navigation.canvasSize.height / navigation.canvasSize.width))
        }
        preview.image = DashboardSkinRenderer.previewImage(configuration: configuration,
            size: navigation?.imageSize ?? CGSize(width: 800, height: 450), units: units, navigation: navigation)
    }

    private func updatePreviewAspect(_ aspect: CGFloat) {
        guard previewAspect?.multiplier != aspect else { return }
        previewAspect?.isActive = false
        previewAspect = preview.heightAnchor.constraint(equalTo: preview.widthAnchor, multiplier: aspect)
        previewAspect?.isActive = true
    }

    @objc private func projectionChanged() {
        guard viewIfLoaded?.window != nil, navigationController.map({ $0.topViewController === self }) ?? true else { return }
        refreshPreview()
    }

    @objc private func changeMapVisibility(_ sender: UISwitch) {
        var configuration = settings.dashboardConfiguration(for: skin)
        configuration.showsMap = sender.isOn
        settings.setDashboardConfiguration(configuration)
        reloadPage()
    }

    private func editMaximumSpeed() {
        let maximum = settings.dashboardConfiguration(for: skin).maximumSpeedKPH
        let range = DashboardSportSpeedScale.allowed
        let alert = UIAlertController(title: CWL("仪表最大速度"),
            message: CWL("输入 {1}–{2} km/h 的整数。此设置不限制实际车速。", [String(range.lowerBound), String(range.upperBound)]),
            preferredStyle: .alert)
        alert.addTextField { field in
            field.text = String(maximum)
            field.keyboardType = .numberPad
            field.clearButtonMode = .whileEditing
            field.accessibilityLabel = CWL("仪表最大速度（km/h）")
        }
        func valid(_ text: String?) -> Int? {
            guard let text, let value = Int(text.trimmingCharacters(in: .whitespacesAndNewlines)), range.contains(value) else { return nil }
            return value
        }
        let save = UIAlertAction(title: CWL("保存"), style: .default) { [weak self, weak alert] _ in
            guard let self, let value = valid(alert?.textFields?.first?.text) else { return }
            var configuration = self.settings.dashboardConfiguration(for: self.skin)
            configuration.maximumSpeedKPH = value
            self.settings.setDashboardConfiguration(configuration)
            self.reloadPage()
        }
        if let field = alert.textFields?.first {
            field.addAction(UIAction { [weak save, weak field] _ in
                save?.isEnabled = valid(field?.text) != nil
            }, for: .editingChanged)
        }
        alert.addAction(UIAlertAction(title: CWL("取消"), style: .cancel))
        alert.addAction(save)
        alert.preferredAction = save
        present(alert, animated: true)
    }

    override func buildSections() -> [SettingsSection] {
        let configuration = settings.dashboardConfiguration(for: skin)
        refreshPreview()
        let note = configuration.showsMap
            ? CWL("预览使用示意地图。可切换深色地图或浅色导航，对照真实画面的融合效果。")
            : CWL("预览使用示例数据，不影响骑行记录。")
        let selection: SettingsRow = settings.dashboardSkin == skin
            ? .info(CWL("当前皮肤"), skin.title)
            : .action(CWL("使用这款皮肤"), icon: ("checkmark.circle", .systemTeal)) { [weak self] in
                guard let self else { return }
                self.settings.dashboardSkin = self.skin
                self.reloadPage()
            }
        var previewRows: [SettingsRow] = [.view(preview)]
        if configuration.showsMap { previewRows.append(.control(CWL("地图示例"), exampleMenu)) }
        previewRows.append(selection)
        var sections = [SettingsSection(CWL("预览"), footer: skin.subtitle + "\n" + note, previewRows)]
        guard showsEditor else { return sections }
        if skin == .sport {
            sections.append(SettingsSection(CWL("车速刻度"), [
                .action(CWL("仪表最大速度"), icon: ("speedometer", .systemBlue), detail: { "\(configuration.maximumSpeedKPH) km/h" }) { [weak self] in
                    self?.editMaximumSpeed()
                }
            ]))
        }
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
        var mapRows: [SettingsRow] = []
        if skin == .sport {
            mapSwitch.isOn = configuration.showsMap
            mapRows.append(.control(CWL("显示中央地图"), mapSwitch))
        }
        if configuration.showsMap {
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
            mapRows.append(.control(CWL("CarPlay 侧栏"), menu))
        }
        if !mapRows.isEmpty {
            let note = configuration.showsMap
                ? CWL("用于在 CarPlay 打开地图后收起横屏侧栏；看不到完整操作区时请选择完整画面。近方屏和竖屏不裁切。")
                : CWL("开启后在仪表中央显示当前 CarPlay 画面；请在 CarPlay 内打开地图。")
            sections.append(SettingsSection(CWL("地图窗口"), footer: note, mapRows))
        }
        sections.append(SettingsSection("", [.action(CWL("恢复此皮肤默认设置"), icon: ("arrow.counterclockwise", .systemOrange)) { [weak self] in
            guard let self else { return }
            self.settings.setDashboardConfiguration(DashboardSkinConfiguration(skin: self.skin))
            self.reloadPage()
        }]))
        return sections
    }
}
