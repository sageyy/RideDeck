import UIKit

/// 日志页：直接复用 DiagnosticLogStore 的日志/导出 API，支持复制、分享与清空。
/// 不引入任何新依赖，也不包含支持或反馈入口。
final class LogViewController: RDSettingsPageHost {

    private let logView = UITextView()

    init() { super.init(title: "日志") }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func viewDidLoad() {
        super.viewDidLoad()
        logView.isEditable = false
        logView.isSelectable = true
        logView.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        logView.textContainerInset = UIEdgeInsets(top: 8, left: 8, bottom: 8, right: 8)
        logView.layer.cornerRadius = Theme.smallRadius
        logView.layer.masksToBounds = true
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
            SettingsSection(footer: "显示当前会话日志；分享时会附带上次会话与崩溃报告。", [
                .view(logView)
            ]),
            SettingsSection("操作", [
                .info("日志大小", DiagnosticLogStore.shared.logSizeDescription()),
                .info("最近崩溃", DiagnosticLogStore.shared.latestCrashSummary()),
                .action("复制日志",
                        icon: ("doc.on.doc.fill", theme.blue),
                        detail: { "完整诊断文本" }) { [weak self] in
                    DiagnosticLogStore.shared.flush()
                    UIPasteboard.general.string = DiagnosticLogStore.shared.exportableText()
                    self?.showAlert("已复制", "完整诊断日志已复制到剪贴板。")
                },
                .action("分享完整诊断日志",
                        icon: ("square.and.arrow.up", theme.blue)) { [weak self] in
                    self?.shareDiagnostics()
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
        logView.backgroundColor = theme.card
        logView.layer.borderWidth = 1.0 / UIScreen.main.scale
        logView.layer.borderColor = theme.border.cgColor
    }

    private func refreshLogText() {
        // 界面只渲染最近一段：文件本身有 2 MB 上限，这里再限一次，避免大日志卡住主线程。
        let text = DiagnosticLogStore.shared.currentLogText(limit: 40_000)
        logView.text = text.isEmpty ? "暂无日志。" : text
        if !text.isEmpty {
            let location = max(0, text.utf16.count - 1)
            logView.scrollRangeToVisible(NSRange(location: location, length: 1))
        }
    }

    private func shareDiagnostics() {
        DiagnosticLogStore.shared.flush()
        let url = DiagnosticLogStore.shared.exportableReportURL()
        let text = DiagnosticLogStore.shared.exportableText()
        let activity = UIActivityViewController(activityItems: [url, text], applicationActivities: nil)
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
            DiagnosticLogStore.shared.clearLogs()
            self.refreshLogText()
            self.reloadPage()
            self.showAlert("已清空", "诊断日志已清空。")
        })
        present(alert, animated: true)
    }

    private func showAlert(_ title: String, _ message: String) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "好", style: .default))
        present(alert, animated: true)
    }
}
