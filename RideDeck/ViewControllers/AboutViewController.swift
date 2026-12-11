import UIKit
import SwiftUI

/// 关于页：版本、更新、开源来源和许可入口。
/// 沿用 CarWithin 关于页的分组/行样式，但不包含任何支持或反馈入口。
final class AboutViewController: RDSettingsPageHost {

    private let identityCard = UIView.rd_card()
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
                    GlassTabHostingController(rootView: NavigationStack {
                        ReleaseHistoryView(installed: Self.installedVersion, canDownload: { !CarPlayService.shared.isRunning })
                    })
                },
                .externalLink("GitHub 在线构建", icon: ("hammer", .systemGray), detail: "Actions") {
                    UIApplication.shared.open(URL(string: "https://github.com/sageyy/RideDeck/actions")!)
                }
            ]),
            SettingsSection("开源与鸣谢", [
                .externalLink("基于 CarWithin 开发", icon: ("link", .systemBlue)) {
                    UIApplication.shared.open(URL(string: "https://github.com/sageyy/CarWithin")!)
                },
                .page("开源许可", icon: ("doc.text", .systemGray), detail: { "AGPL-3.0" }) {
                    RDOpenSourceNoticesViewController()
                }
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
        appIconView.layer.cornerRadius = GlassDesign.insetRadius
        appIconView.layer.cornerCurve = .continuous
        appIconView.tintColor = Theme.shared.orange

        nameLabel.text = "RideDeck"
        nameLabel.rd_useFont(size: GlassDesign.pageTitle, weight: .semibold)
        nameLabel.numberOfLines = 0
        nameLabel.textAlignment = .center

        versionLabel.text = Self.versionText
        versionLabel.rd_useFont(size: GlassDesign.body)
        versionLabel.numberOfLines = 0
        versionLabel.textAlignment = .center

        introductionLabel.text = "摩托骑行记录 · CarPlay 投屏"
        introductionLabel.rd_useFont(size: GlassDesign.caption)
        introductionLabel.textAlignment = .center
        introductionLabel.numberOfLines = 0

        let stack = UIStackView(arrangedSubviews: [appIconView, nameLabel, versionLabel, introductionLabel])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = GlassDesign.tight
        stack.setCustomSpacing(GlassDesign.gap, after: appIconView)
        stack.setCustomSpacing(GlassDesign.gap, after: versionLabel)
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
                let service = AppReleaseService()
                let release: AppRelease
                do {
                    release = try await service.latest()
                } catch ReleaseError.missingMetadata {
                    // 公开版本可能尚未附带 ios-update.json；仍展示发布记录，不把缺失元数据当作检查失败。
                    release = try await service.publishedRelease()
                }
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

/// 将完整的版权、许可与源码入口集中到可从「关于」访问的页面。
private final class RDOpenSourceNoticesViewController: RDSettingsPageHost {
    init() { super.init(title: "开源许可") }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func buildSections() -> [SettingsSection] {
        [
            SettingsSection("版权与许可",
                            footer: "本软件按现状提供，不附带担保。可按 AGPL-3.0 条款修改和分发，详见许可全文。", [
                .guide("RideDeck", icon: ("doc.text", .systemOrange), "Copyright © 2026 RideDeck contributors"),
                .guide("CarWithin", icon: ("doc.text", .systemBlue), "Copyright © 2026 xmz28"),
                .externalLink("查看 AGPL-3.0 全文", icon: ("doc.text", .systemGray)) {
                    Self.openRepository(path: "/blob/main/LICENSE")
                },
                .externalLink("第三方授权与鸣谢", icon: ("list.bullet", .systemGray)) {
                    Self.openRepository(path: "/blob/main/THIRD_PARTY_NOTICES.txt")
                },
                .externalLink("RideDeck 源码", icon: ("chevron.left.forwardslash.chevron.right", .systemBlue)) {
                    Self.openRepository(path: "")
                }
            ])
        ]
    }

    private static func openRepository(path: String) {
        if let url = URL(string: "https://github.com/sageyy/RideDeck" + path) {
            UIApplication.shared.open(url)
        }
    }
}
