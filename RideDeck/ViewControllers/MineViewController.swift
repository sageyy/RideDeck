import UIKit

/// 「我的」Tab：iOS 设置分组风格，展示应用与骑行概览，并提供关于/日志/车辆管理入口。
final class MineViewController: RDSettingsPageHost {

    private let profileCard = UIView()
    private let appIconView = UIImageView(image: UIImage(systemName: "car.fill"))
    private let appNameLabel = UILabel()
    private let versionLabel = UILabel()
    private let summaryLabel = UILabel()

    init() { super.init(title: "我的") }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func viewDidLoad() {
        super.viewDidLoad()
        buildProfileCard()
        refreshProfile()
        applyTheme()
    }

    override func viewWillAppear(_ animated: Bool) {
        refreshProfile()
        super.viewWillAppear(animated)
    }

    override func buildSections() -> [SettingsSection] {
        let records = RideStore.shared.records()
        let totalDistance = records.reduce(0) { $0 + $1.distance }
        return [
            SettingsSection([.view(profileCard)]),
            SettingsSection("应用信息", [
                .info("应用名称", "RideDeck"),
                .info("版本", Self.versionText)
            ]),
            SettingsSection("我的数据", [
                .info("车辆数量", "\(VehicleStore.shared.vehicles.count) 辆"),
                .info("骑行次数", "\(records.count) 次"),
                .info("总里程", String(format: "%.1f km", totalDistance))
            ]),
            SettingsSection(CWL("支持开发"), footer: CWL("请在支付宝内核对收款人，输入金额并确认。"), [
                .externalLink(CWL("请我喝杯咖啡"), icon: ("cup.and.saucer.fill", .systemOrange), detail: CWL("支付宝")) { [weak self] in
                    self?.openCoffeeSupport()
                }
            ]),
            SettingsSection("更多", [
                .page("车辆管理", icon: ("car.fill", Theme.shared.blue)) {
                    VehicleManagementViewController()
                },
                .page("关于", icon: ("info.circle.fill", .systemGray)) { AboutViewController() },
                .page("日志", icon: ("doc.text.magnifyingglass", .systemBlue)) { LogViewController() }
            ])
        ]
    }

    private func openCoffeeSupport() {
        // Follow CarWithin's explicit handoff to Alipay, without reusing its recipient QR code.
        UIApplication.shared.open(CoffeeSupport.alipayURL) { [weak self] opened in
            guard !opened else { return }
            Task { @MainActor [weak self] in
                guard let self, self.viewIfLoaded?.window != nil, self.presentedViewController == nil else { return }
                let alert = UIAlertController(title: CWL("未能打开支付宝"),
                    message: CWL("请确认已安装支付宝后重试。"), preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: CWL("好"), style: .default))
                self.present(alert, animated: true)
            }
        }
    }

    override func applyTheme() {
        super.applyTheme()
        let theme = Theme.shared
        profileCard.rd_applyCardStyle(radius: Theme.mediumRadius)
        appIconView.tintColor = theme.orange
        appNameLabel.textColor = theme.text
        versionLabel.textColor = theme.secondaryText
        summaryLabel.textColor = theme.secondaryText
    }

    // MARK: - 个人卡片（纯 Auto Layout）

    private func buildProfileCard() {
        appIconView.contentMode = .scaleAspectFit
        appIconView.tintColor = Theme.shared.orange

        appNameLabel.text = "RideDeck"
        appNameLabel.font = .systemFont(ofSize: 22, weight: .heavy)
        appNameLabel.textAlignment = .center

        versionLabel.font = .preferredFont(forTextStyle: .footnote)
        versionLabel.textAlignment = .center

        summaryLabel.font = .preferredFont(forTextStyle: .subheadline)
        summaryLabel.textAlignment = .center
        summaryLabel.numberOfLines = 0

        let stack = UIStackView(arrangedSubviews: [appIconView, appNameLabel, versionLabel, summaryLabel])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 4
        stack.setCustomSpacing(10, after: appIconView)
        stack.setCustomSpacing(10, after: versionLabel)
        stack.isLayoutMarginsRelativeArrangement = true
        stack.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 18, leading: 12,
                                                                  bottom: 18, trailing: 12)
        profileCard.rd_fill(with: stack)
        NSLayoutConstraint.activate([
            appIconView.widthAnchor.constraint(equalToConstant: 56),
            appIconView.heightAnchor.constraint(equalToConstant: 56),
            profileCard.heightAnchor.constraint(greaterThanOrEqualToConstant: 170)
        ])
    }

    private func refreshProfile() {
        let records = RideStore.shared.records()
        let total = records.reduce(0) { $0 + $1.distance }
        let distanceText = String(format: "%.1f", total)
        appNameLabel.text = "RideDeck"
        versionLabel.text = Self.versionText
        summaryLabel.text = "车辆 \(VehicleStore.shared.vehicles.count) 辆 · 骑行 \(records.count) 次"
            + " · 总里程 \(distanceText) km"
    }

    private static var versionText: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "-"
        let build = info?["CFBundleVersion"] as? String ?? "-"
        return "版本 \(version)（\(build)）"
    }
}
