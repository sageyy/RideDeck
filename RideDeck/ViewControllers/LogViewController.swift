import UIKit

/// 日志页：直接复用 DiagnosticLogStore 的日志/导出 API，支持复制、分享与清空。
/// 不引入任何新依赖，也不包含支持或反馈入口。
final class LogViewController: RDSettingsPageHost {

    private let logCard = UIView.rd_card(radius: GlassDesign.controlRadius, role: .inset)
    private let logView = UITextView()
    private let logQueue = DispatchQueue(label: "RideDeck.log.page", qos: .utility)
    private var refreshing = false
    private var refreshAgain = false
    private var exporting = false
    private var logSize = "—"
    private var crashSummary = "—"

    init() { super.init(title: "日志") }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func viewDidLoad() {
        super.viewDidLoad()
        logView.text = "正在读取日志…"
        logView.isEditable = false
        logView.isSelectable = true
        logView.font = UIFontMetrics(forTextStyle: .footnote).scaledFont(
            for: .monospacedSystemFont(ofSize: GlassDesign.caption, weight: .regular))
        logView.adjustsFontForContentSizeCategory = true
        logView.textContainerInset = .init(top: GlassDesign.small, left: GlassDesign.small,
                                           bottom: GlassDesign.small, right: GlassDesign.small)
        logView.backgroundColor = .clear
        logCard.rd_fill(with: logView)
        // 固定高度约束，保证 SettingsRow.view 在 insetGrouped 单元格中正确排版。
        logView.heightAnchor.constraint(equalToConstant: 360).isActive = true
        applyTheme()
    }

    override func viewWillAppear(_ animated: Bool) {
        refreshLogText()
        super.viewWillAppear(animated)
    }

    override func buildSections() -> [SettingsSection] {
        let theme = Theme.shared
        return [
            SettingsSection(footer: "显示当前会话日志。复现后可点刷新；分享时会附带上次会话与崩溃报告。", [
                .view(logCard)
            ]),
            SettingsSection("操作", [
                .info("日志大小", detail: { [weak self] in self?.logSize ?? "—" }),
                .info("最近崩溃", detail: { [weak self] in self?.crashSummary ?? "—" }),
                .action("刷新日志", icon: ("arrow.clockwise", theme.blue)) { [weak self] in
                    self?.refreshLogText()
                },
                .action("复制日志",
                        icon: ("doc.on.doc.fill", theme.blue),
                        detail: { "完整诊断文本" }) { [weak self] in
                    self?.exportDiagnostics(sharing: false)
                },
                .action("分享完整诊断日志",
                        icon: ("square.and.arrow.up", theme.blue)) { [weak self] in
                    self?.exportDiagnostics(sharing: true)
                },
                .action("清空日志",
                        icon: ("trash", theme.destructive),
                        destructive: true) { [weak self] in
                    self?.confirmClearLogs()
                }
            ])
        ]
    }

    override func applyTheme() {
        super.applyTheme()
        let theme = Theme.shared
        logView.textColor = theme.text
    }

    private func refreshLogText() {
        // Coalesce repeated refreshes. Read the disk on demand, never from a polling timer.
        guard !refreshing else { refreshAgain = true; return }
        refreshing = true
        logQueue.async { [weak self] in
            let store = DiagnosticLogStore.shared
            let text = store.currentLogText(limit: 40_000)
            let size = store.logSizeDescription()
            let crash = store.latestCrashSummary()
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.refreshing = false
                if self.refreshAgain {
                    self.refreshAgain = false
                    self.refreshLogText()
                    return
                }
                self.logSize = size
                self.crashSummary = crash
                self.logView.text = text.isEmpty ? "暂无日志。" : text
                if !text.isEmpty {
                    self.logView.scrollRangeToVisible(NSRange(location: text.utf16.count - 1, length: 1))
                }
                self.refreshPageDetails()
            }
        }
    }

    private func exportDiagnostics(sharing: Bool) {
        guard !exporting else { return }
        exporting = true
        logQueue.async { [weak self] in
            let store = DiagnosticLogStore.shared
            store.flush()
            let text = store.exportableText()
            let url = sharing ? store.exportableReportURL(text: text) : nil
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.exporting = false
                guard self.viewIfLoaded?.window != nil else { return }
                if sharing {
                    self.shareDiagnostics(text: text, url: url)
                } else {
                    UIPasteboard.general.string = text
                    self.showAlert("已复制", "完整诊断日志已复制到剪贴板。")
                }
            }
        }
    }

    private func shareDiagnostics(text: String, url: URL?) {
        let items: [Any] = url.map { [$0 as Any] } ?? [text]
        let activity = UIActivityViewController(activityItems: items, applicationActivities: nil)
        activity.popoverPresentationController?.sourceView = view
        activity.popoverPresentationController?.sourceRect = CGRect(x: view.bounds.midX,
                                                                     y: view.bounds.midY,
                                                                     width: 1, height: 1)
        present(activity, animated: true)
    }

    private func confirmClearLogs() {
        let alert = UIAlertController(title: "清空日志",
                                      message: "将删除当前日志、上次会话日志和崩溃报告，此操作无法撤销。",
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "清空", style: .destructive) { [weak self] _ in
            guard let self else { return }
            self.logQueue.async { [weak self] in
                DiagnosticLogStore.shared.clearLogs()
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.viewIfLoaded?.window != nil else { return }
                    self.refreshLogText()
                    self.showAlert("已清空", "诊断日志已清空。")
                }
            }
        })
        present(alert, animated: true)
    }

    private func showAlert(_ title: String, _ message: String) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "好", style: .default))
        present(alert, animated: true)
    }
}
