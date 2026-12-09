import UIKit

/// 「我的」Tab：iOS 设置分组风格，展示应用与骑行概览，并提供关于/日志/车辆管理入口。
final class MineViewController: RDSettingsPageHost {

    private let profileCard = UIView.rd_card()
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
            SettingsSection(CWL("支持开发"), [
                .page(CWL("请我喝杯咖啡"), icon: ("cup.and.saucer.fill", .systemOrange)) { CoffeeSupportViewController() }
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

    override func applyTheme() {
        super.applyTheme()
        let theme = Theme.shared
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
        appNameLabel.rd_useFont(size: GlassDesign.pageTitle, weight: .semibold)
        appNameLabel.numberOfLines = 0
        appNameLabel.textAlignment = .center

        versionLabel.rd_useFont(size: GlassDesign.caption)
        versionLabel.numberOfLines = 0
        versionLabel.textAlignment = .center

        summaryLabel.rd_useFont(size: GlassDesign.body)
        summaryLabel.textAlignment = .center
        summaryLabel.numberOfLines = 0

        let stack = UIStackView(arrangedSubviews: [appIconView, appNameLabel, versionLabel, summaryLabel])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = GlassDesign.tight
        stack.setCustomSpacing(GlassDesign.gap, after: appIconView)
        stack.setCustomSpacing(GlassDesign.gap, after: versionLabel)
        stack.isLayoutMarginsRelativeArrangement = true
        stack.directionalLayoutMargins = NSDirectionalEdgeInsets(top: GlassDesign.cardInset, leading: GlassDesign.gap,
                                                                  bottom: GlassDesign.cardInset, trailing: GlassDesign.gap)
        profileCard.rd_fill(with: stack)
        NSLayoutConstraint.activate([
            appIconView.widthAnchor.constraint(equalToConstant: GlassDesign.brandIcon),
            appIconView.heightAnchor.constraint(equalToConstant: GlassDesign.brandIcon),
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
