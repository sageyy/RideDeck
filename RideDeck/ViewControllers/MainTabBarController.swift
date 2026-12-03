import UIKit

/// 底部五宫格导航：爱车 / 记录 / 中间橙色骑行键 / 设置 / 我的。
/// 中间的骑行项用一个占位 VC 占位，真实交互由叠加在 tabBar 上的圆形按钮完成；
/// 点击后全屏 present RideHUDViewController（present 后底栏自然被盖住）。
final class MainTabBarController: UITabBarController, UITabBarControllerDelegate {

    private var didOfferRecovery = false
    private let ridePlaceholder = UIViewController()
    private let centerButton = UIButton(type: .custom)
    private let centerLabel = UIView.rd_label("骑行", size: 10, weight: .bold)
    private weak var centerContainer: UIView?

    override func viewDidLoad() {
        super.viewDidLoad()
        delegate = self
        // 中间骑行按钮高出 tabBar，必须关闭裁剪，否则会被顶边切成一条横线。
        tabBar.clipsToBounds = false
        tabBar.layer.masksToBounds = false

        let home = UINavigationController(rootViewController: HomeViewController())
        home.tabBarItem = UITabBarItem(title: "爱车",
                                       image: UIImage(systemName: "house"),
                                       selectedImage: UIImage(systemName: "house.fill"))

        let records = UINavigationController(rootViewController: RecordsViewController())
        records.tabBarItem = UITabBarItem(title: "记录",
                                          image: UIImage(systemName: "chart.xyaxis.line"),
                                          selectedImage: UIImage(systemName: "chart.xyaxis.line"))

        // 中间只占位，真正的按钮覆盖在 tabBar 中央。
        ridePlaceholder.tabBarItem = UITabBarItem(title: "", image: nil, tag: 2)

        let settings = UINavigationController(rootViewController: SettingsViewController())
        settings.tabBarItem = UITabBarItem(title: "设置",
                                           image: UIImage(systemName: "gearshape"),
                                           selectedImage: UIImage(systemName: "gearshape.fill"))

        let mine = UINavigationController(rootViewController: MineViewController())
        mine.tabBarItem = UITabBarItem(title: "我的",
                                       image: UIImage(systemName: "person"),
                                       selectedImage: UIImage(systemName: "person.fill"))

        viewControllers = [home, records, ridePlaceholder, settings, mine]
        selectedIndex = 0

        setupCenterRideButton()
        applyTheme()

        NotificationCenter.default.addObserver(self,
                                               selector: #selector(themeChanged),
                                               name: .rideDeckThemeChanged,
                                               object: nil)
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(carUIRequested),
                                               name: .rideDeckCarUIRequested,
                                               object: nil)
    }

    /// CarPlay 画面里的 RideDeck 车辆按钮：收起全屏 HUD 并回到爱车页（对齐 CarWithin）。
    @objc private func carUIRequested() {
        if presentedViewController != nil {
            dismiss(animated: true) { [weak self] in
                self?.selectedIndex = 0
            }
        } else {
            selectedIndex = 0
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // 系统每次排版可能重排 tabBar 子视图，保证橙色骑行键始终在最上层。
        if let container = centerContainer { view.bringSubviewToFront(container) }
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    // MARK: - 中间骑行按钮

    private func setupCenterRideButton() {
        let container = UIView()
        container.backgroundColor = .clear
        container.translatesAutoresizingMaskIntoConstraints = false
        // 放在 tabBar 之外（控制器的 view 上）：tabBar 内部的背景模糊层会在选中项变化时
        // 重新排到最前，把高出顶边的按钮下半截盖住，看起来像被白色横线切开。
        view.addSubview(container)
        centerContainer = container

        NSLayoutConstraint.activate([
            container.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            container.topAnchor.constraint(equalTo: tabBar.topAnchor, constant: -16),
            container.widthAnchor.constraint(equalToConstant: 72),
            container.heightAnchor.constraint(equalToConstant: 76)
        ])

        centerButton.translatesAutoresizingMaskIntoConstraints = false
        centerButton.setImage(UIImage(systemName: "play.fill")?.withRenderingMode(.alwaysTemplate), for: .normal)
        centerButton.tintColor = .white
        centerButton.layer.cornerRadius = 28
        centerButton.layer.shadowColor = Theme.shared.orange.cgColor
        centerButton.layer.shadowOpacity = 0.4
        centerButton.layer.shadowRadius = 20
        centerButton.layer.shadowOffset = CGSize(width: 0, height: 6)
        centerButton.addTarget(self, action: #selector(openRideHUD), for: .touchUpInside)
        centerButton.accessibilityLabel = "骑行"
        container.addSubview(centerButton)

        centerLabel.textAlignment = .center
        centerLabel.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(centerLabel)

        NSLayoutConstraint.activate([
            centerButton.topAnchor.constraint(equalTo: container.topAnchor),
            centerButton.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            centerButton.widthAnchor.constraint(equalToConstant: 56),
            centerButton.heightAnchor.constraint(equalToConstant: 56),

            centerLabel.topAnchor.constraint(equalTo: centerButton.bottomAnchor, constant: 2),
            centerLabel.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            centerLabel.widthAnchor.constraint(equalToConstant: 72),
            centerLabel.heightAnchor.constraint(equalToConstant: 14)
        ])
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if !didOfferRecovery, RideRecorder.shared.pendingDraft != nil { offerRideRecovery() }
    }

    @objc private func openRideHUD() {
        if RideRecorder.shared.pendingDraft != nil { offerRideRecovery() }
        else { showHUD() }
    }

    private func showHUD() {
        guard presentedViewController == nil else { return }
        let hud = RideHUDViewController()
        hud.modalPresentationStyle = .fullScreen
        present(hud, animated: true)
    }

    private func offerRideRecovery() {
        guard presentedViewController == nil, let draft = RideRecorder.shared.pendingDraft else { return }
        didOfferRecovery = true
        let details = "\(draft.vehicleName) · \(draft.formattedDate)\n\(String(format: "%.1f", draft.distance)) km · \(draft.durationMinutes) min"
        let alert = UIAlertController(title: "发现未结束的骑行", message: details, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "继续这趟", style: .default) { [weak self] _ in
            guard RideRecorder.shared.resumeDraft() else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { self?.showHUD() }
        })
        alert.addAction(UIAlertAction(title: "保存已记录部分", style: .default) { [weak self] _ in
            if RideRecorder.shared.saveDraft() { self?.selectedIndex = 1 }
            else { self?.showRecoveryError() }
        })
        alert.addAction(UIAlertAction(title: "丢弃草稿…", style: .destructive) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { self?.confirmDiscardDraft() }
        })
        alert.addAction(UIAlertAction(title: "稍后处理", style: .cancel))
        present(alert, animated: true)
    }

    private func confirmDiscardDraft() {
        let alert = UIAlertController(title: "永久丢弃这份骑行草稿？", message: "草稿中的路线和标记将无法恢复。", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "保留草稿", style: .cancel))
        alert.addAction(UIAlertAction(title: "丢弃", style: .destructive) { [weak self] _ in
            if !RideRecorder.shared.discard() { self?.showRecoveryError() }
        })
        present(alert, animated: true)
    }

    private func showRecoveryError() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            let alert = UIAlertController(title: "未能处理草稿", message: "草稿仍被保留。请检查设备存储，稍后重试。", preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "好", style: .cancel))
            self?.present(alert, animated: true)
        }
    }

    // MARK: - UITabBarControllerDelegate

    func tabBarController(_ tabBarController: UITabBarController,
                          shouldSelect viewController: UIViewController) -> Bool {
        if viewController === ridePlaceholder {
            openRideHUD()
            return false
        }
        return true
    }

    // MARK: - 主题

    @objc private func themeChanged() { applyTheme() }

    private func applyTheme() {
        let theme = Theme.shared
        tabBar.isTranslucent = true
        tabBar.backgroundImage = UIImage()
        tabBar.shadowImage = UIImage()
        tabBar.tintColor = theme.text
        tabBar.unselectedItemTintColor = theme.secondaryText
        tabBar.layer.borderWidth = 1.0 / UIScreen.main.scale
        tabBar.layer.borderColor = theme.border.cgColor

        // iOS 15 起分隔线来自 UITabBarAppearance 的 shadowColor，只清 shadowImage 仍会留一条线。
        let appearance = UITabBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = theme.navBackground
        appearance.shadowColor = .clear
        let itemAppearance = UITabBarItemAppearance()
        itemAppearance.normal.iconColor = theme.secondaryText
        itemAppearance.normal.titleTextAttributes = [.foregroundColor: theme.secondaryText]
        itemAppearance.selected.iconColor = theme.text
        itemAppearance.selected.titleTextAttributes = [.foregroundColor: theme.text]
        appearance.stackedLayoutAppearance = itemAppearance
        appearance.inlineLayoutAppearance = itemAppearance
        appearance.compactInlineLayoutAppearance = itemAppearance
        tabBar.standardAppearance = appearance
        tabBar.scrollEdgeAppearance = appearance

        centerButton.backgroundColor = theme.orange
        centerButton.layer.shadowColor = theme.orange.cgColor
        centerLabel.textColor = theme.orange
        ridePlaceholder.view.backgroundColor = theme.background
    }
}
