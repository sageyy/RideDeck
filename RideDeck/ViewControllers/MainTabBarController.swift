import UIKit

/// The same five UITabBarController slots, with a safe-area dock instead of an overlaid button.
final class MainTabBarController: UITabBarController, UITabBarControllerDelegate {

    private var didOfferRecovery = false
    private let ridePlaceholder = UIViewController()
    private var dock: RideTabDock?

    override var selectedIndex: Int { didSet { updateDockSelection() } }
    override var selectedViewController: UIViewController? { didSet { updateDockSelection() } }

    override func viewDidLoad() {
        super.viewDidLoad()
        delegate = self
        let home = GlassNavigationController(rootViewController: HomeViewController())
        home.tabBarItem = UITabBarItem(title: "爱车",
                                       image: UIImage(systemName: "house"),
                                       selectedImage: UIImage(systemName: "house.fill"))

        let records = GlassNavigationController(rootViewController: RecordsViewController())
        records.tabBarItem = UITabBarItem(title: "记录",
                                          image: UIImage(systemName: "chart.xyaxis.line"),
                                          selectedImage: UIImage(systemName: "chart.xyaxis.line"))

        // Same placeholder and shouldSelect handler; the dock renders the entire slot as one target.
        ridePlaceholder.tabBarItem = UITabBarItem(title: "骑行", image: UIImage(systemName: "play.fill"), tag: 2)

        let settings = GlassNavigationController(rootViewController: SettingsViewController())
        settings.tabBarItem = UITabBarItem(title: "设置",
                                           image: UIImage(systemName: "gearshape"),
                                           selectedImage: UIImage(systemName: "gearshape.fill"))

        let mine = GlassNavigationController(rootViewController: MineViewController())
        mine.tabBarItem = UITabBarItem(title: "我的",
                                       image: UIImage(systemName: "person"),
                                       selectedImage: UIImage(systemName: "person.fill"))

        viewControllers = [home, records, ridePlaceholder, settings, mine]
        selectedIndex = 0

        installDock()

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
        guard let dock else { return }
        view.bringSubviewToFront(dock)
        updateContentInsets()
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    private func installDock() {
        if #available(iOS 18.0, *) { setTabBarHidden(true, animated: false) }
        else { tabBar.isHidden = true }
        tabBar.accessibilityElementsHidden = true
        let dock = RideTabDock(items: viewControllers?.compactMap { $0.tabBarItem } ?? [], rideIndex: 2)
        self.dock = dock
        dock.accessibilityIdentifier = "RideDeck.tabDock"
        dock.onSelect = { [weak self] index in self?.chooseTab(index) }
        dock.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(dock)
        let safe = view.safeAreaLayoutGuide
        let fill = dock.widthAnchor.constraint(equalTo: safe.widthAnchor, constant: -2 * GlassDesign.gap)
        fill.priority = .defaultHigh
        NSLayoutConstraint.activate([
            dock.centerXAnchor.constraint(equalTo: safe.centerXAnchor),
            dock.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -GlassDesign.small),
            dock.leadingAnchor.constraint(greaterThanOrEqualTo: safe.leadingAnchor, constant: GlassDesign.small),
            dock.trailingAnchor.constraint(lessThanOrEqualTo: safe.trailingAnchor, constant: -GlassDesign.small),
            dock.widthAnchor.constraint(lessThanOrEqualToConstant: GlassDesign.dockWidthLimit),
            fill
        ])
        updateDockSelection()
    }

    private func chooseTab(_ index: Int) {
        guard let viewControllers, viewControllers.indices.contains(index) else { return }
        let target = viewControllers[index]
        guard tabBarController(self, shouldSelect: target) else { return }
        if index == selectedIndex {
            // Match the native tab bar's reselection of a navigation stack.
            (target as? UINavigationController)?.popToRootViewController(animated: true)
        } else {
            selectedIndex = index
        }
    }

    private func updateDockSelection() {
        guard let dock else { return }
        dock.updateSelection(selectedIndex)
        view.setNeedsLayout()
    }

    /// For a scroller inside the tabs only: full-screen presentations have their own safe area.
    func dockTop(in viewport: UIView) -> CGFloat? {
        guard let dock, !dock.isHidden, dock.bounds.height > 0, isViewLoaded,
              viewport.window != nil, viewport.window === view.window,
              viewport.isDescendant(of: view) else { return nil }
        return dock.convert(dock.bounds, to: viewport).minY
    }

    private func updateContentInsets() {
        guard let dock, dock.bounds.height > 0,
              let child = selectedViewController, let content = child.viewIfLoaded else { return }
        var insets = child.additionalSafeAreaInsets
        let bottom = content.convert(content.bounds, to: view).maxY
        let reserve = GlassDesign.dockOverlap(contentBottom: bottom,
                                            stockSafeInset: content.safeAreaInsets.bottom - insets.bottom,
                                            dockTop: dock.frame.minY)
        if abs(insets.bottom - reserve) > 0.5 {
            insets.bottom = reserve
            child.additionalSafeAreaInsets = insets
        }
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
}
