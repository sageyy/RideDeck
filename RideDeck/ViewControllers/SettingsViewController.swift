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
        return [
            SettingsSection("车辆", [
                .page("车辆管理",
                      icon: ("car.fill", theme.blue),
                      detail: { "\(VehicleStore.shared.vehicles.count) 辆" }) {
                    VehicleManagementViewController()
                }
            ]),
            SettingsSection("仪表连接",
                            footer: "蓝牙与 Wi-Fi 分别连接仪表，不涉及头盔耳机，也不读取车辆 OBD。", [
                .action("仪表蓝牙",
                        icon: ("bluetooth", theme.blue),
                        detail: { InstrumentBluetoothService.shared.statusText }) {
                    InstrumentBluetoothService.shared.toggle()
                },
                // 可配置热点名称与密码，点击连接行时写回服务并触发 toggle。
                .field("Wi-Fi 名称", ssidField, placeholder: "RideDeck_Dashboard"),
                .field("Wi-Fi 密码", passwordField, placeholder: "可选"),
                .action("仪表 Wi-Fi",
                        icon: ("wifi", theme.blue),
                        detail: { InstrumentWiFiService.shared.statusText }) { [weak self] in
                    self?.persistWiFiFields()
                    InstrumentWiFiService.shared.toggle()
                }
            ]),
            SettingsSection("外观与投屏", [
                // 与主页右上角主题按钮共用 Theme.shared，切换后主页会收到通知并联动。
                .control("深色主题",
                         icon: (theme.isDark ? "sun.max.fill" : "moon.fill", .systemIndigo),
                         themeSwitch),
                .action("CarPlay 投屏",
                        icon: ("airplayvideo", theme.orange),
                        detail: { CarPlayService.shared.statusMessage }) {
                    CarPlayService.shared.toggle()
                }
            ]),
            SettingsSection("关于与诊断", [
                .page("关于", icon: ("info.circle.fill", .systemGray)) { AboutViewController() },
                .page("日志", icon: ("doc.text.magnifyingglass", .systemBlue)) { LogViewController() }
            ])
        ]
    }

    override func applyTheme() {
        super.applyTheme()
        themeSwitch.setOn(Theme.shared.isDark, animated: false)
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

    @objc private func statusChanged(_ notification: Notification) {
        // detail 闭包由 SettingsPageController 重新读取，只更新可见行即可。
        refreshPageDetails()
    }
}
