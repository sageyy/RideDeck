import UIKit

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
            settingsPage.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            settingsPage.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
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
        settingsPage.view.backgroundColor = theme.background
        settingsPage.tableView.separatorColor = theme.border

        let appearance = UINavigationBarAppearance()
        appearance.configureWithDefaultBackground()
        appearance.backgroundColor = theme.navBackground
        appearance.titleTextAttributes = [.foregroundColor: theme.text]
        appearance.largeTitleTextAttributes = [.foregroundColor: theme.text]
        navigationController?.navigationBar.standardAppearance = appearance
        navigationController?.navigationBar.scrollEdgeAppearance = appearance
        navigationController?.navigationBar.tintColor = theme.text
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
/// `UINavigationController(rootViewController: SettingsViewController())`。
final class SettingsViewController: RDSettingsPageHost {

    private let ssidField = UITextField()
    private let passwordField = UITextField()
    private let themeSwitch = UISwitch()
    private let liveTrackSwitch = UISwitch()
    private let autoJoinWiFiSwitch = UISwitch()
    private let backgroundSwitch = UISwitch()
    private let rightHandDriveSwitch = UISwitch()
    private let carPlayAudioSwitch = UISwitch()
    private let followScreenSwitch = UISwitch()
    private let autoStartSwitch = UISwitch()
    private let keepAliveSwitch = UISwitch()
    private let autoReconnectSwitch = UISwitch()
    private let appearanceMenu = ChoiceMenu(items: ["跟随系统", "白天", "夜间"])
    private let resolutionMenu = ChoiceMenu(items: ["480P", "720P", "1080P"])
    private var identityReady = false

    init() { super.init(title: "设置") }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func viewDidLoad() {
        super.viewDidLoad()
        ssidField.text = InstrumentWiFiService.shared.ssid
        passwordField.text = InstrumentWiFiService.shared.password
        passwordField.isSecureTextEntry = true
        [ssidField, passwordField].forEach { field in
            field.returnKeyType = .done
            field.addTarget(self, action: #selector(wifiFieldDidEnd), for: .editingDidEnd)
        }
        themeSwitch.addTarget(self, action: #selector(themeSwitchChanged(_:)), for: .valueChanged)
        liveTrackSwitch.addTarget(self, action: #selector(liveTrackChanged(_:)), for: .valueChanged)
        autoJoinWiFiSwitch.addTarget(self, action: #selector(autoJoinWiFiChanged(_:)), for: .valueChanged)
        backgroundSwitch.addTarget(self, action: #selector(backgroundChanged(_:)), for: .valueChanged)
        rightHandDriveSwitch.addTarget(self, action: #selector(rightHandDriveChanged(_:)), for: .valueChanged)
        carPlayAudioSwitch.addTarget(self, action: #selector(carPlayAudioChanged(_:)), for: .valueChanged)
        followScreenSwitch.addTarget(self, action: #selector(followScreenChanged(_:)), for: .valueChanged)
        autoStartSwitch.addTarget(self, action: #selector(autoStartChanged(_:)), for: .valueChanged)
        keepAliveSwitch.addTarget(self, action: #selector(keepAliveChanged(_:)), for: .valueChanged)
        autoReconnectSwitch.addTarget(self, action: #selector(autoReconnectChanged(_:)), for: .valueChanged)
        appearanceMenu.addTarget(self, action: #selector(appearanceChanged(_:)), for: .valueChanged)
        resolutionMenu.addTarget(self, action: #selector(resolutionChanged(_:)), for: .valueChanged)
        identityReady = (try? AccessoryIdentityStore.load()) != nil

        NotificationCenter.default.addObserver(self,
                                               selector: #selector(statusChanged(_:)),
                                               name: .instrumentStatusChanged,
                                               object: nil)
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(statusChanged(_:)),
                                               name: .carPlayStatusChanged,
                                               object: nil)
    }

    override func viewWillAppear(_ animated: Bool) {
        ssidField.text = InstrumentWiFiService.shared.ssid
        passwordField.text = InstrumentWiFiService.shared.password
        super.viewWillAppear(animated)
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
                .info("当前车辆", current.name),
                .action("仪表蓝牙",
                        icon: ("bluetooth", theme.blue),
                        detail: { InstrumentBluetoothService.shared.statusText }) {
                    InstrumentBluetoothService.shared.toggle()
                },
                .action("仪表 Wi-Fi",
                        icon: ("wifi", theme.blue),
                        detail: { InstrumentWiFiService.shared.statusText }) { [weak self] in
                    self?.persistWiFiFields()
                    InstrumentWiFiService.shared.toggle()
                },
                .control("自动加入仪表 Wi-Fi", icon: ("wifi", theme.green), autoJoinWiFiSwitch)
            ]),
            SettingsSection("Wi-Fi 与网络", footer: "当前车辆：\(current.name)", [
                .field("Wi-Fi 名称", ssidField, placeholder: "RideDeck_Dashboard"),
                .field("Wi-Fi 密码", passwordField, placeholder: "可选"),
                .info("Wi-Fi 预设", current.wifiSSID ?? "未设置"),
                .info("蓝牙绑定", current.bluetoothName ?? "未设置")
            ]),
            SettingsSection("输出与投屏", footer: "跟随车机：按车机浏览器上报的屏幕尺寸自动调整画面，画面上限只限制最大分辨率。", [
                .action("当前输出",
                        icon: ("airplayvideo", theme.orange),
                        detail: { CarPlayService.shared.statusMessage }) {
                    CarPlayService.shared.toggle()
                },
                .page("输出设置", icon: ("slider.horizontal.3", .systemGray)) {
                    RDOutputSettingsViewController()
                },
                .control("跟随车机分辨率", icon: ("rectangle.on.rectangle.angled", .systemBlue), followScreenSwitch),
                .info("当前画布", CarPlayService.shared.displayDescription),
                .control("画面上限", icon: ("rectangle.on.rectangle", .systemGreen), resolutionMenu),
                .control("CarPlay 外观", icon: ("circle.lefthalf.filled", .systemIndigo), appearanceMenu),
                .control("CarPlay 声音", icon: ("speaker.wave.2", .systemOrange), carPlayAudioSwitch),
                .control("驾驶位", icon: ("steeringwheel", .systemTeal), rightHandDriveSwitch)
            ]),
            SettingsSection("启动与后台", footer: "“打开 App 自动启动”会在启动后自动执行一次一键启动；车辆或连接未配置时只记录日志，不弹引导。", [
                .control("打开 App 自动启动", icon: ("bolt.fill", .systemYellow), autoStartSwitch),
                .control("锁屏与后台保持 CarPlay", icon: ("lock.fill", .systemPurple), keepAliveSwitch),
                .control("断开后自动重连", icon: ("arrow.clockwise", .systemBlue), autoReconnectSwitch),
                .control("锁屏与后台继续记录", icon: ("record.circle", .systemRed), backgroundSwitch),
                .control("骑行实时轨迹", icon: ("map", theme.green), liveTrackSwitch),
                .info("实时轨迹说明", settings.liveTrackEnabled ? "已开启：骑行中绘制轨迹" : "已关闭：骑行中不采样轨迹")
            ]),
            SettingsSection("外观", [
                .control("深色主题",
                         icon: (theme.isDark ? "sun.max.fill" : "moon.fill", .systemIndigo),
                         themeSwitch)
            ]),
            SettingsSection("关于与诊断", [
                .page("关于", icon: ("info.circle.fill", .systemGray)) { AboutViewController() },
                .page("日志", icon: ("doc.text.magnifyingglass", .systemBlue)) { LogViewController() },
                .action("导入 MFi 身份",
                        icon: ("key.fill", .systemOrange),
                        detail: { [weak self] in self?.identityReady == true ? "已就绪" : "未导入" }) { [weak self] in
                    self?.importIdentity()
                }
            ])
        ]
    }

    override func applyTheme() {
        super.applyTheme()
        let settings = SettingsStore.shared
        themeSwitch.setOn(Theme.shared.isDark, animated: false)
        liveTrackSwitch.setOn(settings.liveTrackEnabled, animated: false)
        autoJoinWiFiSwitch.setOn(settings.autoJoinDashboardWiFi, animated: false)
        backgroundSwitch.setOn(settings.backgroundRecording, animated: false)
        rightHandDriveSwitch.setOn(settings.rightHandDrive, animated: false)
        carPlayAudioSwitch.setOn(settings.carPlayAudioEnabled, animated: false)
        followScreenSwitch.setOn(settings.followDashboardScreen, animated: false)
        autoStartSwitch.setOn(settings.autoStartOnLaunch, animated: false)
        keepAliveSwitch.setOn(settings.keepAliveCarPlay, animated: false)
        autoReconnectSwitch.setOn(settings.autoReconnectCarPlay, animated: false)
        appearanceMenu.selectedSegmentIndex = settings.carPlayAppearance
        resolutionMenu.selectedSegmentIndex = settings.resolutionIndex
    }

    /// 输入框结束编辑或点击连接时把配置写入服务，避免离开页面丢失输入。
    @objc private func wifiFieldDidEnd() { persistWiFiFields() }

    private func persistWiFiFields() {
        let ssid = ssidField.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let password = passwordField.text ?? ""
        InstrumentWiFiService.shared.configure(ssid: ssid, password: password)
        ssidField.text = ssid
        passwordField.text = password
    }

    @objc private func themeSwitchChanged(_ sender: UISwitch) {
        guard sender.isOn != Theme.shared.isDark else { return }
        Theme.shared.toggle()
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

    @objc private func rightHandDriveChanged(_ sender: UISwitch) {
        SettingsStore.shared.rightHandDrive = sender.isOn
    }

    @objc private func carPlayAudioChanged(_ sender: UISwitch) {
        SettingsStore.shared.carPlayAudioEnabled = sender.isOn
    }

    @objc private func followScreenChanged(_ sender: UISwitch) {
        SettingsStore.shared.followDashboardScreen = sender.isOn
        reloadPage()
    }

    @objc private func autoStartChanged(_ sender: UISwitch) {
        SettingsStore.shared.autoStartOnLaunch = sender.isOn
        DiagnosticLogStore.shared.append("[设置] 打开 App 自动启动：\(sender.isOn ? "开" : "关")")
    }

    @objc private func keepAliveChanged(_ sender: UISwitch) {
        SettingsStore.shared.keepAliveCarPlay = sender.isOn
        DiagnosticLogStore.shared.append("[设置] 锁屏与后台保持 CarPlay：\(sender.isOn ? "开" : "关")")
    }

    @objc private func autoReconnectChanged(_ sender: UISwitch) {
        SettingsStore.shared.autoReconnectCarPlay = sender.isOn
        DiagnosticLogStore.shared.append("[设置] 断开后自动重连：\(sender.isOn ? "开" : "关")")
    }

    @objc private func appearanceChanged(_ sender: ChoiceMenu) {
        SettingsStore.shared.carPlayAppearance = sender.selectedSegmentIndex
        CarPlayService.shared.setNightMode(from: sender.selectedSegmentIndex)
    }

    @objc private func resolutionChanged(_ sender: ChoiceMenu) {
        SettingsStore.shared.resolutionIndex = sender.selectedSegmentIndex
    }

    @objc private func statusChanged(_ notification: Notification) {
        // detail 闭包由 SettingsPageController 重新读取，只更新可见行即可。
        refreshPageDetails()
    }

    /// MFi 身份只能由用户自己提供（certificate.p7b / leaf.cer / private.x963）。
    private func importIdentity() {
        do {
            _ = try AccessoryIdentityStore.importFromDocuments()
            identityReady = true
            DiagnosticLogStore.shared.append("MFi 身份导入成功")
            reloadPage()
            showAlert("导入成功", "MFi 身份已保存到 Keychain，回到主页点“一键启动”即可。")
        } catch {
            DiagnosticLogStore.shared.append("MFi 身份导入失败：\(error.localizedDescription)")
            showAlert("导入失败",
                      "请把 certificate.p7b、leaf.cer、private.x963 放到本应用的 Documents/IdentityImport 文件夹，再点一次导入。\n\n可用 Finder 文件共享或“文件”App 写入；当前错误：\(error.localizedDescription)")
        }
    }

    private func showAlert(_ title: String, _ message: String) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "好", style: .default))
        present(alert, animated: true)
    }
}

/// 输出设置子页：对应 CarWithin 的“输出设置”入口，但只保留 RideDeck 可用的投屏选项。
final class RDOutputSettingsViewController: RDSettingsPageHost {
    private let resolutionMenu = ChoiceMenu(items: ["480P", "720P", "1080P"])
    private let audioSwitch = UISwitch()
    private let followSwitch = UISwitch()
    private let cfmotoSwitch = UISwitch()
    private let cfmotoScreenMenu = ChoiceMenu(items: ["5 寸 800×386", "6.2 寸 1024×515"])
    private let cfmotoIPField = UITextField()

    init() { super.init(title: "输出设置") }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func viewDidLoad() {
        super.viewDidLoad()
        resolutionMenu.selectedSegmentIndex = SettingsStore.shared.resolutionIndex
        audioSwitch.setOn(SettingsStore.shared.carPlayAudioEnabled, animated: false)
        followSwitch.setOn(SettingsStore.shared.followDashboardScreen, animated: false)
        cfmotoSwitch.setOn(SettingsStore.shared.cfmotoOutputEnabled, animated: false)
        cfmotoScreenMenu.selectedSegmentIndex = SettingsStore.shared.cfmotoScreenIndex
        cfmotoIPField.text = SettingsStore.shared.cfmotoDashboardIP
        cfmotoIPField.placeholder = "留空自动用本机网段的 .1"
        cfmotoIPField.keyboardType = .numbersAndPunctuation
        cfmotoIPField.returnKeyType = .done
        cfmotoIPField.autocorrectionType = .no
        cfmotoIPField.autocapitalizationType = .none
        cfmotoIPField.addTarget(self, action: #selector(cfmotoIPChanged), for: .editingDidEnd)
        resolutionMenu.addTarget(self, action: #selector(resolutionChanged(_:)), for: .valueChanged)
        audioSwitch.addTarget(self, action: #selector(audioChanged(_:)), for: .valueChanged)
        followSwitch.addTarget(self, action: #selector(followChanged(_:)), for: .valueChanged)
        cfmotoSwitch.addTarget(self, action: #selector(cfmotoChanged(_:)), for: .valueChanged)
        cfmotoScreenMenu.addTarget(self, action: #selector(cfmotoScreenChanged(_:)), for: .valueChanged)
    }

    override func buildSections() -> [SettingsSection] {
        [
            SettingsSection("投屏输出", footer: "设置仅影响下一次连接。跟随车机时，画面上限用于限制最大分辨率。", [
                .control("跟随车机分辨率", icon: ("rectangle.on.rectangle.angled", .systemBlue), followSwitch),
                .info("当前画布", CarPlayService.shared.displayDescription),
                .control("画面上限", icon: ("rectangle.on.rectangle", Theme.shared.green), resolutionMenu),
                .control("声音", icon: ("speaker.wave.2", .systemOrange), audioSwitch),
                .info("当前状态", CarPlayService.shared.statusMessage)
            ]),
            SettingsSection("春风 / 张雪仪表输出",
                            footer: "仪表需停在「手机互联」页并退出官方投屏。留空仪表 IP 时按本机 Wi-Fi 网段推到 .1；仍连不上就填仪表实际 IP（可在路由器/仪表信息里看到）。",
                            [
                .control("启用 PXC 输出", icon: ("motorcycle.fill", Theme.shared.orange), cfmotoSwitch),
                .field("仪表 IP", cfmotoIPField, placeholder: "留空自动用本机网段的 .1"),
                .control("仪表屏幕", icon: ("rectangle", .systemTeal), cfmotoScreenMenu),
                .info("仪表状态", CarPlayService.shared.cfmotoStatus)
            ])
        ]
    }

    @objc private func resolutionChanged(_ sender: ChoiceMenu) {
        SettingsStore.shared.resolutionIndex = sender.selectedSegmentIndex
        reloadPage()
    }

    @objc private func audioChanged(_ sender: UISwitch) {
        SettingsStore.shared.carPlayAudioEnabled = sender.isOn
    }

    @objc private func followChanged(_ sender: UISwitch) {
        SettingsStore.shared.followDashboardScreen = sender.isOn
        reloadPage()
    }

    @objc private func cfmotoChanged(_ sender: UISwitch) {
        SettingsStore.shared.cfmotoOutputEnabled = sender.isOn
        DiagnosticLogStore.shared.append("[设置] 春风仪表输出：\(sender.isOn ? "开" : "关")")
        reloadPage()
    }

    @objc private func cfmotoScreenChanged(_ sender: ChoiceMenu) {
        SettingsStore.shared.cfmotoScreenIndex = sender.selectedSegmentIndex
        DiagnosticLogStore.shared.append("[设置] 春风仪表屏幕：\(SettingsStore.shared.cfmotoProfile.label)")
        reloadPage()
    }

    @objc private func cfmotoIPChanged() {
        SettingsStore.shared.cfmotoDashboardIP = cfmotoIPField.text ?? ""
        cfmotoIPField.text = SettingsStore.shared.cfmotoDashboardIP
        DiagnosticLogStore.shared.append("[设置] 春风仪表 IP：\(SettingsStore.shared.cfmotoDashboardIP.isEmpty ? "自动（网段 .1）" : SettingsStore.shared.cfmotoDashboardIP)")
        reloadPage()
    }
}
