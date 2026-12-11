import UIKit
import AVKit

/// CarWithin 的 SettingsPageController 是 final，不能直接继承。
/// 这里用父子 VC 嵌入的方式复用它的分组/行样式；所有设置页宿主都继承这个基类。
class RDSettingsPageHost: UIViewController {

    /// 间接闭包：build 在 super.init 之前就要传给 SettingPageController，
    /// 此时不能捕获 self，因此用一个弱引用盒子延迟绑定。
    private final class SectionsHost {
        weak var target: RDSettingsPageHost?
        func sections() -> [SettingsSection] { target?.buildSections() ?? [] }
    }

    let settingsPage: SettingsPageController
    private let sectionsHost: SectionsHost

    init(title: String) {
        let host = SectionsHost()
        self.sectionsHost = host
        self.settingsPage = SettingsPageController(title: title, build: { host.sections() })
        super.init(nibName: nil, bundle: nil)
        self.title = title
        host.target = self
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.shared.background

        // 嵌入设置页：Auto Layout 铺满宿主视图。
        addChild(settingsPage)
        view.addSubview(settingsPage.view)
        settingsPage.view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            settingsPage.view.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            settingsPage.view.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            settingsPage.view.topAnchor.constraint(equalTo: view.topAnchor),
            settingsPage.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        settingsPage.didMove(toParent: self)

        NotificationCenter.default.addObserver(self,
                                               selector: #selector(themeChanged),
                                               name: .rideDeckThemeChanged,
                                               object: nil)
        applyTheme()
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    /// 子类覆写以返回当前分组；每次页面出现都会重新构建，详情保持最新。
    func buildSections() -> [SettingsSection] { [] }

    /// 子类覆写时先调用 super，再刷新自身视图。
    func applyTheme() {
        let theme = Theme.shared
        view.backgroundColor = theme.background
        GlassListStyle.install(on: settingsPage.tableView)
    }

    func reloadPage() { settingsPage.reload() }
    func refreshPageDetails() { settingsPage.refreshDetails() }

    @objc private func themeChanged() {
        applyTheme()
        reloadPage()
    }
}

/// 设置 Tab：沿用 CarWithin 分组/行样式，剔除全部「支持/赞助/反馈」入口。
/// MainTabBarController 已用 UINavigationController 包装本页；如需单独展示，可用
/// `GlassNavigationController(rootViewController: SettingsViewController())`。
final class SettingsViewController: RDSettingsPageHost {

    private let themeMenu = ChoiceMenu(items: AppTheme.allCases.map(\.title))
    private let homeWeatherSwitch = UISwitch()
    private let liveTrackSwitch = UISwitch()
    private let autoJoinWiFiSwitch = UISwitch()
    private let backgroundSwitch = UISwitch()
    private let autoStartSwitch = UISwitch()
    private let keepAliveSwitch = UISwitch()
    private let pictureInPictureSwitch = UISwitch()
    private let autoReconnectSwitch = UISwitch()
    private let unitMenu = ChoiceMenu(items: RideUnitSystem.allCases.map(\.title))
    private let sharePrivacySwitch = UISwitch()
    private let leanThresholdMenu = ChoiceMenu(items: SettingsStore.leanThresholdOptions.map(SettingsStore.leanThresholdTitle))
    private var identityReady = false

    init() { super.init(title: "设置") }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func viewDidLoad() {
        super.viewDidLoad()
        themeMenu.addTarget(self, action: #selector(themeStyleChanged(_:)), for: .valueChanged)
        homeWeatherSwitch.addTarget(self, action: #selector(homeWeatherSwitchChanged(_:)), for: .valueChanged)
        liveTrackSwitch.addTarget(self, action: #selector(liveTrackChanged(_:)), for: .valueChanged)
        autoJoinWiFiSwitch.addTarget(self, action: #selector(autoJoinWiFiChanged(_:)), for: .valueChanged)
        backgroundSwitch.addTarget(self, action: #selector(backgroundChanged(_:)), for: .valueChanged)
        autoStartSwitch.addTarget(self, action: #selector(autoStartChanged(_:)), for: .valueChanged)
        keepAliveSwitch.addTarget(self, action: #selector(keepAliveChanged(_:)), for: .valueChanged)
        pictureInPictureSwitch.addTarget(self, action: #selector(pictureInPictureChanged(_:)), for: .valueChanged)
        autoReconnectSwitch.addTarget(self, action: #selector(autoReconnectChanged(_:)), for: .valueChanged)
        unitMenu.addTarget(self, action: #selector(unitChanged(_:)), for: .valueChanged)
        sharePrivacySwitch.addTarget(self, action: #selector(sharePrivacyChanged(_:)), for: .valueChanged)
        leanThresholdMenu.addTarget(self, action: #selector(leanThresholdChanged(_:)), for: .valueChanged)
        identityReady = AccessoryIdentityStore.activeSource.isReady

        NotificationCenter.default.addObserver(self,
                                               selector: #selector(statusChanged(_:)),
                                               name: .instrumentStatusChanged,
                                               object: nil)
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(statusChanged(_:)),
                                               name: .carPlayStatusChanged,
                                               object: nil)
    }

    override func buildSections() -> [SettingsSection] {
        let theme = Theme.shared
        let settings = SettingsStore.shared
        let current = VehicleStore.shared.selectedVehicle
        return [
            SettingsSection("车辆与连接", [
                .page("车辆管理",
                      icon: ("car.fill", theme.blue),
                      detail: { "\(VehicleStore.shared.vehicles.count) 辆" }) {
                    VehicleManagementViewController()
                },
                .page("保养与补能", icon: ("wrench.and.screwdriver", theme.orange)) {
                    VehicleCareViewController(vehicle: VehicleStore.shared.selectedVehicle)
                },
                .info("当前车辆", current.name),
                .action("仪表蓝牙",
                        icon: ("bluetooth", theme.blue),
                        detail: { InstrumentBluetoothService.shared.statusText }) {
                    InstrumentBluetoothService.shared.toggle()
                },
                .action("仪表 Wi-Fi",
                        icon: ("wifi", theme.blue),
                        detail: { InstrumentWiFiService.shared.statusText }) {
                    InstrumentWiFiService.shared.toggle()
                },
                .control("自动加入仪表 Wi-Fi", icon: ("wifi", theme.green), autoJoinWiFiSwitch)
            ]),
            SettingsSection("当前车辆 · 仪表绑定", footer: "以上是「\(current.name)」的绑定，不是实时连接状态。每辆车单独保存，切换车辆时自动套用。", [
                .info("Wi-Fi 名称", current.boundWiFiSSID ?? "未绑定"),
                .info("蓝牙绑定", current.boundBluetoothDescription ?? "未绑定"),
                .page("编辑此车辆的连接", icon: ("slider.horizontal.3", theme.blue)) {
                    VehicleEditViewController(vehicle: VehicleStore.shared.selectedVehicle, showConnection: true)
                }
            ]),
            SettingsSection("输出与投屏", footer: "每辆车保存自己的输出方式、仪表 IP、画面和声音，切换车辆后自动读取。画中画开关适用于所有车辆；自动开启还需打开「锁屏与后台保持 CarPlay」及 iOS 的自动画中画。", [
                .action("当前输出",
                        icon: ("airplayvideo", theme.orange),
                        detail: { CarPlayService.shared.statusMessage }) {
                    CarPlayService.shared.toggle()
                },
                .control("显示画中画", icon: ("pip", theme.blue), pictureInPictureSwitch),
                .page("蚂蚁 ANT BMS", icon: ("battery.100", .systemGreen)) {
                    CarPlayService.shared.bms.settingsPage()
                },
                .page("当前车辆的输出设置", icon: ("airplayvideo", .systemOrange),
                      detail: { SettingsStore.shared.vehicleOutput.effectiveOutputTitle }) {
                    RDOutputSettingsViewController(vehicle: current)
                }
            ]),
            SettingsSection("启动与后台", footer: "“打开 App 自动启动”会在启动后自动执行一次一键启动；车辆或连接未配置时只记录日志，不弹引导。", [
                .control("打开 App 自动启动", icon: ("bolt.fill", .systemYellow), autoStartSwitch),
                .control("锁屏与后台保持 CarPlay", icon: ("lock.fill", .systemPurple), keepAliveSwitch),
                .control("断开后自动重连", icon: ("arrow.clockwise", .systemBlue), autoReconnectSwitch),
                .control("锁屏与后台继续记录", icon: ("record.circle", .systemRed), backgroundSwitch),
                .control("骑行实时轨迹", icon: ("map", theme.green), liveTrackSwitch),
                .info("实时轨迹说明", settings.liveTrackEnabled ? "已开启：骑行中绘制轨迹" : "已关闭：隐藏轨迹，仍保存记录")
            ]),
            SettingsSection("骑行记录", footer: "阈值只影响新记录里的倾角峰值与轨迹倾角；30Hz 采样、实时读数、校准、G 值和旧存档都不变。", [
                .control("倾角记录阈值", icon: ("gyroscope", theme.orange), leanThresholdMenu),
                .info("当前阈值", detail: { SettingsStore.leanThresholdTitle(SettingsStore.shared.leanRecordThreshold) })
            ]),
            SettingsSection("外观", [
                .control("主题样式", icon: ("circle.lefthalf.filled", .systemIndigo), themeMenu),
                .control("主页显示天气", icon: ("cloud.sun.fill", theme.blue), homeWeatherSwitch)
            ]),
            SettingsSection("单位与隐私", footer: "单位只改变显示与分享图片；存档、GPX 坐标和海拔仍按公制/WGS84 保存。分享图隐藏起终点时使用图标标记，不再用文字描述。", [
                .control("距离单位", icon: ("ruler.fill", theme.orange), unitMenu),
                .control("分享默认隐藏起终点", icon: ("eye.slash.fill", theme.blue), sharePrivacySwitch),
                .info("当前隐私默认", detail: { SettingsStore.shared.shareMasksEndpointsByDefault
                    ? "默认隐藏起终点附近轨迹" : "默认分享完整轨迹" })
            ]),
            SettingsSection("关于与诊断", [
                .page("关于", icon: ("info.circle.fill", .systemGray)) { AboutViewController() },
                .page("日志", icon: ("doc.text.magnifyingglass", .systemBlue)) { LogViewController() },
                .info("当前 MFi 身份", detail: { AccessoryIdentityStore.activeSource.title }),
                .page("导入 MFi 身份",
                      icon: ("key.fill", .systemOrange),
                      detail: { AccessoryIdentityStore.activeSource.title }) { [weak self] in
                    RDIdentityImportViewController(identityReady: self?.identityReady == true) { [weak self] ready in
                        self?.identityReady = ready
                        self?.refreshPageDetails()
                    }
                }
            ])
        ]
    }

    override func applyTheme() {
        super.applyTheme()
        let settings = SettingsStore.shared
        let themeIndex = AppTheme.allCases.firstIndex(of: Theme.shared.current) ?? 0
        if themeMenu.selectedSegmentIndex != themeIndex { themeMenu.selectedSegmentIndex = themeIndex }
        homeWeatherSwitch.setOn(settings.homeWeatherEnabled, animated: false)
        liveTrackSwitch.setOn(settings.liveTrackEnabled, animated: false)
        autoJoinWiFiSwitch.setOn(settings.autoJoinDashboardWiFi, animated: false)
        backgroundSwitch.setOn(settings.backgroundRecording, animated: false)
        autoStartSwitch.setOn(settings.autoStartOnLaunch, animated: false)
        keepAliveSwitch.setOn(settings.keepAliveCarPlay, animated: false)
        pictureInPictureSwitch.setOn(settings.pictureInPictureEnabled, animated: false)
        autoReconnectSwitch.setOn(settings.autoReconnectCarPlay, animated: false)
        unitMenu.selectedSegmentIndex = settings.unitSystem.rawValue
        sharePrivacySwitch.setOn(settings.shareMasksEndpointsByDefault, animated: false)
        leanThresholdMenu.selectedSegmentIndex = SettingsStore.leanThresholdOptions.firstIndex(of: settings.leanRecordThreshold) ?? 0
    }

    @objc private func themeStyleChanged(_ sender: ChoiceMenu) {
        let themes = AppTheme.allCases
        guard themes.indices.contains(sender.selectedSegmentIndex) else { return }
        Theme.shared.current = themes[sender.selectedSegmentIndex]
    }

    @objc private func homeWeatherSwitchChanged(_ sender: UISwitch) {
        SettingsStore.shared.homeWeatherEnabled = sender.isOn
    }

    @objc private func liveTrackChanged(_ sender: UISwitch) {
        SettingsStore.shared.liveTrackEnabled = sender.isOn
        reloadPage()
    }

    @objc private func autoJoinWiFiChanged(_ sender: UISwitch) {
        SettingsStore.shared.autoJoinDashboardWiFi = sender.isOn
        reloadPage()
    }

    @objc private func backgroundChanged(_ sender: UISwitch) {
        SettingsStore.shared.backgroundRecording = sender.isOn
        LocationService.shared.setBackgroundRecordingEnabled(sender.isOn)
    }

    @objc private func autoStartChanged(_ sender: UISwitch) {
        SettingsStore.shared.autoStartOnLaunch = sender.isOn
        DiagnosticLogStore.shared.append("[设置] 打开 App 自动启动：\(sender.isOn ? "开" : "关")")
    }

    @objc private func keepAliveChanged(_ sender: UISwitch) {
        SettingsStore.shared.keepAliveCarPlay = sender.isOn
        DiagnosticLogStore.shared.append("[设置] 锁屏与后台保持 CarPlay：\(sender.isOn ? "开" : "关")")
    }

    @objc private func pictureInPictureChanged(_ sender: UISwitch) {
        SettingsStore.shared.pictureInPictureEnabled = sender.isOn
        DiagnosticLogStore.shared.append("[设置] 显示画中画：\(sender.isOn ? "开" : "关")")
    }

    @objc private func autoReconnectChanged(_ sender: UISwitch) {
        SettingsStore.shared.autoReconnectCarPlay = sender.isOn
        DiagnosticLogStore.shared.append("[设置] 断开后自动重连：\(sender.isOn ? "开" : "关")")
    }

    @objc private func unitChanged(_ sender: ChoiceMenu) {
        SettingsStore.shared.unitSystem = RideUnitSystem(rawValue: sender.selectedSegmentIndex) ?? .metric
        reloadPage()
    }

    @objc private func sharePrivacyChanged(_ sender: UISwitch) {
        SettingsStore.shared.shareMasksEndpointsByDefault = sender.isOn
        reloadPage()
    }

    @objc private func leanThresholdChanged(_ sender: ChoiceMenu) {
        let options = SettingsStore.leanThresholdOptions
        guard options.indices.contains(sender.selectedSegmentIndex) else { return }
        SettingsStore.shared.leanRecordThreshold = options[sender.selectedSegmentIndex]
        reloadPage()
    }

    @objc private func statusChanged(_ notification: Notification) {
        // detail 闭包由 SettingsPageController 重新读取，只更新可见行即可。
        refreshPageDetails()
    }
}

/// 输出设置子页：对应 CarWithin 的“输出设置”入口，但只保留 RideDeck 可用的投屏选项。
final class RDOutputSettingsViewController: RDSettingsPageHost {
    private let vehicle: Vehicle
    private let store: VehicleOutputSettings
    private let resolutionMenu = ChoiceMenu(items: ReceiverConfiguration.resolutions.map(\.label))
    private let appearanceMenu = ChoiceMenu(items: ["跟随系统", "白天", "夜间"])
    private let followScreenSwitch = UISwitch()
    private let audioSwitch = UISwitch()
    private let rightHandDriveSwitch = UISwitch()
    private let modeMenu = ChoiceMenu(items: DashboardOutput.selectableModes.map(\.title))
    private let connectionMenu = ChoiceMenu(items: ["本机 CarPlay", "iPad 接收模式", "发送到 iPad"])
    private let iconMenu = ChoiceMenu(items: ReceiverConfiguration.iconSizes.map(\.title))
    private let directionMenu = ChoiceMenu(items: VehicleProjectionLayout.Orientation.allCases.map(\.title))
    private let aspectMenu = ChoiceMenu(items: VehicleProjectionLayout.Aspect.allCases.map { $0.title(for: .automatic) })
    private let audioMenu = ChoiceMenu(items: ["App 播放", "手机 / 系统音频", "浏览器播放"])
    private let pxcMenu = ChoiceMenu(items: ["5 寸", "6.2 寸", "按车型 / 自动"])
    private let speedDisplayMenu = ChoiceMenu(items: [CWL("省电（默认）"), CWL("流畅"), CWL("直显（无过渡）")])
    private let highSensitivitySpeedSwitch = UISwitch()
    private let performanceMenu = ChoiceMenu(items: BrowserPerformance.allCases.map(\.title))
    private let zeehoFPSMenu = ChoiceMenu(items: ZeehoFrameRate.allCases.map(\.title))
    private let zeehoVideoMenu = ChoiceMenu(items: ZeehoVideoMode.allCases.map(\.title))
    private let zeehoCanvasMenu = ChoiceMenu(items: ZeehoCanvas.allCases.map(\.title))
    private let addressField = UITextField()
    private let portField = UITextField()
    private let httpsSwitch = UISwitch()
    private let touchesSwitch = UISwitch()
    private let telemetryModeControl = SettingsSegmentedControl(items: TelemetryDisplayMode.allCases.map(\.title))
    private let skinPicker = DashboardSkinPickerView()
    private let airPlayPicker = AVRoutePickerView()
    private var service: CarPlayService { .shared }

    private var isCurrentVehicle: Bool { vehicle.id == VehicleStore.shared.selectedVehicle.id }

    init(vehicle: Vehicle) {
        self.vehicle = vehicle
        self.store = VehicleOutputSettings(vehicle: vehicle)
        super.init(title: "车辆输出设置")
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func viewDidLoad() {
        super.viewDidLoad()
        for menu in [modeMenu, connectionMenu, iconMenu, directionMenu, aspectMenu, audioMenu, pxcMenu,
                     speedDisplayMenu, performanceMenu, zeehoFPSMenu, zeehoVideoMenu, zeehoCanvasMenu, resolutionMenu, appearanceMenu] {
            menu.addTarget(self, action: #selector(selectionChanged(_:)), for: .valueChanged)
        }
        addressField.keyboardType = .numbersAndPunctuation
        addressField.autocorrectionType = .no
        portField.keyboardType = .numberPad
        addressField.addTarget(self, action: #selector(saveAddress), for: .editingDidEnd)
        portField.addTarget(self, action: #selector(savePort), for: .editingDidEnd)
        for toggle in [httpsSwitch, touchesSwitch, followScreenSwitch, audioSwitch, rightHandDriveSwitch, highSensitivitySpeedSwitch] {
            toggle.addTarget(self, action: #selector(switchChanged(_:)), for: .valueChanged)
        }
        telemetryModeControl.addTarget(self, action: #selector(telemetryModeChanged(_:)), for: .valueChanged)
        skinPicker.onSelect = { [weak self] skin in
            guard let self, self.store.dashboardSkin != skin else { return }
            self.store.dashboardSkin = skin
            self.skinPicker.markSelected(skin)
        }
        skinPicker.onPreview = { [weak self] skin in self?.openSkin(skin, editing: false) }
        skinPicker.onEdit = { [weak self] skin in self?.openSkin(skin, editing: true) }
        airPlayPicker.prioritizesVideoDevices = true
        airPlayPicker.tintColor = .systemBlue
        NSLayoutConstraint.activate([airPlayPicker.widthAnchor.constraint(equalToConstant: 40),
                                     airPlayPicker.heightAnchor.constraint(equalToConstant: 40)])
        NotificationCenter.default.addObserver(self, selector: #selector(statusChanged), name: .carPlayStatusChanged, object: nil)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        service.onRemoteTargets = { [weak self] in
            guard let self, self.store.connectionMode == 2, self.view.window != nil else { return }
            self.reloadPage()
        }
        if store.connectionMode == 2 { service.discoverReceivers() }
        syncFields(); reloadPage()
    }

    override func viewWillDisappear(_ animated: Bool) {
        view.endEditing(true)
        service.onRemoteTargets = nil
        super.viewWillDisappear(animated)
    }

    override func buildSections() -> [SettingsSection] {
        let mode = store.effectiveOutput
        var rows: [SettingsRow] = [
            .info("设置车辆", vehicle.name),
            .control("连接模式", connectionMenu),
            .control("输出方式", modeMenu),
            .info("实际输出", store.effectiveOutputTitle)
        ]
        if isCurrentVehicle {
            rows += [
                .action("启动 / 停止 CarPlay", detail: { [weak self] in self?.service.statusMessage }) { [weak self] in
                    guard let self else { return }
                    self.view.endEditing(true); self.service.toggle()
                },
                .action("全屏查看 / 控制") { [weak self] in
                    let page = RDCarPlayDisplayViewController()
                    page.modalPresentationStyle = .fullScreen
                    self?.present(page, animated: true)
                },
                .info("当前画布", service.displayDescription),
                .action("输出状态", detail: { [weak self] in self?.service.outputStatus }) {}
            ]
        }
        var sections = [SettingsSection("CarPlay", footer: "仪表由车辆编辑页的品牌和型号决定。输出方式仅保存到这辆车，下次连接时生效。发送到 iPad 时，两台设备须在同一 Wi-Fi。", rows)]
        if store.connectionMode == 2 {
            var targets: [SettingsRow] = [.action("重新搜索 iPad") { [weak self] in self?.service.discoverReceivers() }]
            if service.remoteTargets.isEmpty { targets.append(.info("接收端", "等待发现；请先在 iPad 上启动接收")) }
            for target in service.remoteTargets {
                targets.append(.action(target.name, detail: { [weak self] in
                    (self?.store.remoteReceiverID == target.deviceID ? "✓ " : "") + "\(target.address):\(target.port)"
                }) { [weak self] in
                    self?.store.remoteReceiverID = target.deviceID
                    self?.refreshPageDetails()
                })
            }
            sections.append(SettingsSection("iPad 接收端", targets))
            return sections
        }
        if mode.supportsProjectionLayout {
            var layoutRows: [SettingsRow] = [.control("画面方向", directionMenu), .control("画面比例", aspectMenu)]
            if mode == .browser { layoutRows.append(.control("跟随车机分辨率", followScreenSwitch)) }
            if !mode.instrument { layoutRows.append(.control("画面上限", resolutionMenu)) }
            let footer = mode.pxc
                ? "每辆车单独保存，重新连接后生效。自动按仪表协商排版；NS150LA 可试近方屏比例 7:6。手动比例与窗口不一致时可能留边，不改变仪表固件预留区域。"
                : "每辆车单独保存，重新连接后生效。手动方向或比例优先；方向为自动时保留接收端或原画布的横竖方向。"
            sections.append(SettingsSection("投屏画面", footer: footer, layoutRows))
        } else if mode.instrument {
            sections.append(SettingsSection("投屏画面", [.info("方向与比例", "由该车型仪表决定")]))
        }
        if store.supportsLargeReadout {
            let displayMode = store.telemetryDisplayMode
            telemetryModeControl.selectedSegmentIndex = displayMode.rawValue
            sections.append(SettingsSection("仪表显示", footer: displayMode.explanation,
                                            [.view(telemetryModeControl)]))
            if displayMode != .off {
                sections.append(SettingsSection(CWL("车速显示刷新"),
                    footer: CWL("省电：每秒最多取 4 次读数，仅在速度变化时做短过渡。流畅：最多取 8 次，过渡更细，可能更耗电。直显：关闭过渡。每辆车单独保存，不改变 GPS 采样和视频帧率。"),
                    [.control("车速显示刷新", speedDisplayMenu)]))
            }
            sections.append(SettingsSection(CWL("高灵敏速度模式"),
                footer: CWL("默认关闭，按车辆保存，即时生效。仅在仪表或面板显示当前车速时启用独立定位，车速随新读数刷新、减少减速拖尾，确认停车后归零。开启可能增加耗电。"),
                [.control("高灵敏速度模式", highSensitivitySpeedSwitch)]))
            switch displayMode {
            case .panels:
                sections.append(SettingsSection("遥测面板", [
                    .action("仪表布局",
                            icon: ("square.grid.2x2.fill", .systemOrange),
                            detail: { "拖拽面板、调整位置与显示内容" }) { [weak self] in
                        self?.openTelemetryLayout()
                    }
                ]))
            case .dashboard:
                skinPicker.update(settings: store, units: SettingsStore.shared.unitSystem)
                sections.append(SettingsSection("虚拟仪表皮肤", footer: "点缩略图或名称直接选用。预览和设置不会切换皮肤；每辆车的每种皮肤独立保存。", [.view(skinPicker)]))
            case .off:
                break
            }
            sections.append(SettingsSection("生效范围", footer: CWL("在浏览器或支持的仪表画面上叠加车速、倾角、G 值和 BMS 电量。默认使用已有骑行和 ANT BMS 数据；高灵敏模式只另取显示车速。不改变视频分辨率，切换显示方式或皮肤无需重新连接。"), [
                .info("生效范围", detail: { mode == .browser ? "浏览器接收页" : "当前车型仪表画面" })
            ]))
        }
        sections.append(SettingsSection("外观与音频", [
            .control("CarPlay 图标大小", iconMenu),
            .control("CarPlay 外观", appearanceMenu),
            .control("右侧驾驶位", rightHandDriveSwitch),
            .control("CarPlay 声音", audioSwitch),
            .control("音频路由", audioMenu)
        ]))
        if mode == .browser || mode == .airPlay {
            var rows: [SettingsRow] = [.field("HTTP 端口", portField, placeholder: "9888")]
            if mode == .browser {
                rows += [.control("启用 HTTPS", httpsSwitch), .control("浏览器性能", performanceMenu),
                         .control("显示触点", touchesSwitch),
                         .page("共享 HTTPS 证书与域名") { RDHTTPSSettingsViewController() }]
                if isCurrentVehicle {
                    rows += [.action("复制浏览器地址", detail: { [weak self] in self?.service.browserURL?.absoluteString ?? "启动后可用" }) { [weak self] in
                                 UIPasteboard.general.string = self?.service.browserURL?.absoluteString
                             },
                             .action("复制 HTTPS 证书安装页") { [weak self] in
                                 UIPasteboard.general.string = self?.service.browserURL?.appendingPathComponent("https-setup").absoluteString
                             }]
                }
            } else if isCurrentVehicle { rows.append(.control("选择 AirPlay 设备", airPlayPicker)) }
            sections.append(SettingsSection(mode.title, footer: "HTTPS 使用本机证书，浏览器接收端须信任证书后才能使用 WebCodecs。", rows))
        }
        if mode.instrument || mode == .carLife || mode == .carLink {
            var rows: [SettingsRow] = [.field("仪表 / 接收端 IP", addressField, placeholder: mode == .carLink ? "必填" : "留空自动发现或使用网段 .1")]
            if mode == .cfmoto, !store.usesModelPXCProfile { rows.append(.control("PXC 初始画布", pxcMenu)) }
            if mode == .zeehoSEPlus {
                rows += [.control("极核画布", zeehoCanvasMenu), .control("输出帧率", zeehoFPSMenu), .control("视频模式", zeehoVideoMenu)]
            }
            var hint = "仪表请停在手机互联界面，退出官方投屏。在车辆编辑页保存仪表 Wi-Fi 预设。"
            if store.projectionModel?.experimental == true { hint += " 此车型预设为实验适配，兼容性取决于仪表固件。" }
            if let model = store.projectionModel?.motorcycle {
                if model.transport == .thinkerRide || model.transport == .kove24 { hint += " 请先扫描并绑定当前车辆的仪表蓝牙。" }
                if model == .ns150la { hint += " 请连接 DIRECT-go-SDH- 开头的仪表热点。" }
                if model == .sundiroNS125LA { hint += " 仅适用于 ABS 版 5 寸 TFT；请连接 DIRECT-LA- 开头的仪表热点。" }
                if model == .zongshenRT150E { hint += " 请连接 ZS_ 开头的仪表热点，仪表停在二维码互联页。" }
            }
            sections.append(SettingsSection(store.effectiveOutputTitle, footer: hint, rows))
        }
        return sections
    }

    private func syncFields() {
        resolutionMenu.selectedSegmentIndex = store.resolutionIndex
        appearanceMenu.selectedSegmentIndex = store.carPlayAppearance
        followScreenSwitch.isOn = store.followDashboardScreen
        audioSwitch.isOn = store.carPlayAudioEnabled
        rightHandDriveSwitch.isOn = store.rightHandDrive
        modeMenu.selectedSegmentIndex = DashboardOutput.selectableModes.firstIndex(of: store.dashboardOutput) ?? 0
        connectionMenu.selectedSegmentIndex = store.connectionMode
        iconMenu.selectedSegmentIndex = store.iconSizeIndex
        let layout = store.projectionLayout
        directionMenu.selectedSegmentIndex = VehicleProjectionLayout.Orientation.allCases.firstIndex(of: layout.orientation) ?? 0
        let aspects = VehicleProjectionLayout.Aspect.allCases
        aspectMenu.replaceItems(aspects.map { $0.title(for: layout.orientation) },
                                selectedIndex: aspects.firstIndex(of: layout.aspect) ?? 0)
        audioMenu.selectedSegmentIndex = store.audioRouteIndex
        pxcMenu.selectedSegmentIndex = store.cfmotoScreenIndex
        speedDisplayMenu.selectedSegmentIndex = SpeedDisplayMode.allCases.firstIndex(of: store.speedDisplayMode) ?? 0
        highSensitivitySpeedSwitch.isOn = store.highSensitivitySpeed
        performanceMenu.selectedSegmentIndex = BrowserPerformance.allCases.firstIndex(of: store.browserPerformance) ?? 0
        zeehoFPSMenu.selectedSegmentIndex = ZeehoFrameRate.allCases.firstIndex(of: store.zeehoFrameRate) ?? 0
        zeehoVideoMenu.selectedSegmentIndex = store.zeehoVideoMode.rawValue
        zeehoCanvasMenu.selectedSegmentIndex = store.zeehoCanvas.rawValue
        addressField.text = store.outputAddress(for: store.effectiveOutput)
        portField.text = String(store.browserPort)
        httpsSwitch.isOn = store.browserHTTPS
        touchesSwitch.isOn = store.showTouches
        telemetryModeControl.selectedSegmentIndex = store.telemetryDisplayMode.rawValue
    }

    @objc private func selectionChanged(_ sender: ChoiceMenu) {
        view.endEditing(true)
        let index = sender.selectedSegmentIndex
        switch sender {
        case modeMenu:
            guard DashboardOutput.selectableModes.indices.contains(index) else { return }
            store.dashboardOutput = DashboardOutput.selectableModes[index]
        case connectionMenu:
            guard index != 1 || UIDevice.current.userInterfaceIdiom == .pad else {
                connectionMenu.selectedSegmentIndex = store.connectionMode
                let alert = UIAlertController(title: "请在 iPad 上开启接收模式", message: "iPhone 可选择“发送到 iPad”。", preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "好", style: .default))
                present(alert, animated: true); return
            }
            store.connectionMode = index
            if index == 2 { service.discoverReceivers() }
            else { service.stopDiscoveringReceivers() }
        case resolutionMenu: store.resolutionIndex = index
        case appearanceMenu: store.carPlayAppearance = index
        case iconMenu: store.iconSizeIndex = index
        case directionMenu:
            let directions = VehicleProjectionLayout.Orientation.allCases
            guard directions.indices.contains(index) else { return }
            store.setProjectionOrientation(directions[index])
        case aspectMenu:
            let aspects = VehicleProjectionLayout.Aspect.allCases
            guard aspects.indices.contains(index) else { return }
            store.setProjectionAspect(aspects[index])
        case audioMenu: store.audioRouteIndex = index
        case pxcMenu: store.cfmotoScreenIndex = index
        case speedDisplayMenu:
            guard SpeedDisplayMode.allCases.indices.contains(index) else { return }
            store.speedDisplayMode = SpeedDisplayMode.allCases[index]
        case performanceMenu: store.browserPerformance = BrowserPerformance.allCases[index]
        case zeehoFPSMenu: store.zeehoFrameRate = ZeehoFrameRate.allCases[index]
        case zeehoVideoMenu: store.zeehoVideoMode = ZeehoVideoMode(rawValue: index) ?? .transcode
        case zeehoCanvasMenu: store.zeehoCanvas = ZeehoCanvas(rawValue: index) ?? .wide
        default: return
        }
        syncFields(); reloadPage()
    }

    @objc private func saveAddress() { store.setOutputAddress(addressField.text ?? "", for: store.effectiveOutput) }
    @objc private func savePort() {
        if let port = UInt16(portField.text ?? ""), (1024..<65535).contains(port), port != 7000, port != 6999 {
            store.browserPort = port
        }
        portField.text = String(store.browserPort)
    }
    @objc private func telemetryModeChanged(_ sender: SettingsSegmentedControl) {
        guard let mode = TelemetryDisplayMode(rawValue: sender.selectedSegmentIndex) else { return }
        store.telemetryDisplayMode = mode
        syncFields()
        reloadPage()
    }

    @objc private func switchChanged(_ sender: UISwitch) {
        if sender === httpsSwitch { store.browserHTTPS = sender.isOn }
        else if sender === touchesSwitch { store.showTouches = sender.isOn }
        else if sender === followScreenSwitch { store.followDashboardScreen = sender.isOn }
        else if sender === audioSwitch { store.carPlayAudioEnabled = sender.isOn }
        else if sender === rightHandDriveSwitch { store.rightHandDrive = sender.isOn }
        else if sender === highSensitivitySpeedSwitch { store.highSensitivitySpeed = sender.isOn }
    }

    private func openSkin(_ skin: DashboardSkin, editing: Bool) {
        let page = RDDashboardSkinViewController(skin: skin, settings: store, editing: editing)
        if let navigationController { navigationController.pushViewController(page, animated: true) }
        else { present(GlassNavigationController(rootViewController: page), animated: true) }
    }

    /// 布局编辑随时可进入，行驶中也可拖动和缩放（可用「锁定布局」避免误触）。
    private func openTelemetryLayout() {
        let editor = TelemetryLayoutViewController(output: store)
        if let navigationController {
            navigationController.pushViewController(editor, animated: true)
        } else {
            present(GlassNavigationController(rootViewController: editor), animated: true)
        }
    }
    @objc private func statusChanged() { refreshPageDetails() }
}
