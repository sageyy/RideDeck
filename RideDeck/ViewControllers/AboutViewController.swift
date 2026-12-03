import UIKit
import SwiftUI

/// 关于页：版本号、AGPL-3.0 许可、来源与版权声明、数据边界说明。
/// 沿用 CarWithin 关于页的分组/行样式，但不包含任何支持或反馈入口。
final class AboutViewController: RDSettingsPageHost {

    private let identityCard = UIView()
    private let appIconView = UIImageView(image: UIImage(named: "Logo") ?? UIImage(systemName: "car.fill"))
    private let nameLabel = UILabel()
    private let versionLabel = UILabel()
    private let introductionLabel = UILabel()

    init() { super.init(title: "关于") }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func viewDidLoad() {
        super.viewDidLoad()
        buildIdentityCard()
        applyTheme()
    }

    override func buildSections() -> [SettingsSection] {
        [
            SettingsSection([.view(identityCard)]),
            SettingsSection("版本与更新", [
                .action("检查更新", icon: ("arrow.triangle.2.circlepath", .systemBlue)) { [weak self] in self?.checkUpdates() },
                .page("版本历史", icon: ("clock.arrow.circlepath", .systemIndigo)) {
                    UIHostingController(rootView: NavigationStack {
                        ReleaseHistoryView(installed: Self.installedVersion, canDownload: { !CarPlayService.shared.isRunning })
                    })
                },
                .externalLink("GitHub 在线构建", icon: ("hammer", .systemGray), detail: "Actions") {
                    UIApplication.shared.open(URL(string: "https://github.com/sageyy/RideDeck/actions")!)
                }
            ]),
            SettingsSection("许可与来源", [
                .info("应用名称", "RideDeck"),
                .info("版本", Self.versionText),
                .info("开源许可", "AGPL-3.0"),
                .info("来源声明", "源自 sageyy/CarWithin"),
                .externalLink("原项目、鸣谢与反馈", icon: ("link", .systemBlue), detail: "CarWithin") {
                    UIApplication.shared.open(URL(string: "https://github.com/sageyy/CarWithin")!)
                }
            ]),
            SettingsSection(footer: "RideDeck 与复制的 CarWithin 代码均遵循 AGPL-3.0，详见仓库 LICENSE 与 THIRD_PARTY_NOTICES.txt。", [
                .guide("版权说明",
                       icon: ("hand.raised.fill", .systemOrange),
                       "Copyright © 2026 RideDeck contributors；原项目 Copyright © 2026 xmz28。"),
                .guide("仅使用 iPhone 传感器与定位",
                       icon: ("location.fill", .systemBlue),
                       "通过 CoreMotion / CoreLocation 读取 iPhone 的倾角、G 值、气压海拔、速度、里程与轨迹。"),
                .guide("不读取车辆 OBD",
                       icon: ("car.fill", .systemGray),
                       "不读 OBD，也没有车辆远程控制能力。只有用户主动开启蚂蚁 ANT BMS 后才通过蓝牙读取该 BMS 的电池数据。")
            ])
        ]
    }

    override func applyTheme() {
        super.applyTheme()
        let theme = Theme.shared
        appIconView.tintColor = theme.orange
        nameLabel.textColor = theme.text
        versionLabel.textColor = theme.secondaryText
        introductionLabel.textColor = theme.secondaryText
    }

    // MARK: - 应用标识卡片（纯 Auto Layout）

    private func buildIdentityCard() {
        appIconView.contentMode = .scaleAspectFill
        appIconView.clipsToBounds = true
        appIconView.layer.cornerRadius = 16
        appIconView.layer.cornerCurve = .continuous
        appIconView.tintColor = Theme.shared.orange

        nameLabel.text = "RideDeck"
        nameLabel.font = .systemFont(ofSize: 22, weight: .heavy)
        nameLabel.textAlignment = .center

        versionLabel.text = Self.versionText
        versionLabel.font = .preferredFont(forTextStyle: .subheadline)
        versionLabel.textAlignment = .center

        introductionLabel.text = "摩托骑行记录 · CarPlay 投屏"
        introductionLabel.font = .preferredFont(forTextStyle: .footnote)
        introductionLabel.textAlignment = .center
        introductionLabel.numberOfLines = 0

        let stack = UIStackView(arrangedSubviews: [appIconView, nameLabel, versionLabel, introductionLabel])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 4
        stack.setCustomSpacing(12, after: appIconView)
        stack.setCustomSpacing(10, after: versionLabel)
        stack.isLayoutMarginsRelativeArrangement = true
        stack.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 18, leading: 8,
                                                                  bottom: 18, trailing: 8)
        identityCard.rd_fill(with: stack)
        NSLayoutConstraint.activate([
            appIconView.widthAnchor.constraint(equalToConstant: 72),
            appIconView.heightAnchor.constraint(equalToConstant: 72),
            identityCard.heightAnchor.constraint(greaterThanOrEqualToConstant: 180)
        ])
    }

    private static var installedVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }
    private var checking = false

    private func checkUpdates() {
        guard !checking else { return }
        checking = true
        Task { [weak self] in
            do {
                let release = try await AppReleaseService().latest()
                guard let self else { return }
                self.checking = false
                guard self.viewIfLoaded?.window != nil else { return }
                let details = ReleaseDetailView(release: release, installed: Self.installedVersion,
                                                latestTag: release.tag_name, canDownload: { !CarPlayService.shared.isRunning })
                self.present(UIHostingController(rootView: NavigationStack { details }), animated: true)
            } catch {
                guard let self else { return }
                self.checking = false
                guard self.viewIfLoaded?.window != nil else { return }
                let alert = UIAlertController(title: "检查更新", message: error.localizedDescription, preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "好", style: .default))
                self.present(alert, animated: true)
            }
        }
    }

    private static var versionText: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "-"
        let build = info?["CFBundleVersion"] as? String ?? "-"
        return "版本 \(version)（\(build)）"
    }
}
