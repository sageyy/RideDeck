import UIKit
import UniformTypeIdentifiers

final class RDIdentityImportViewController: RDSettingsPageHost, UIDocumentPickerDelegate {
    private enum Status {
        case idle, picking, importing, imported, failed(String)
    }

    private enum Source: Sendable {
        case copies([URL])
        case stagingDirectory
    }

    private static let importQueue = DispatchQueue(label: "app.ridedeck.identity-import", qos: .userInitiated)
    private weak var activePicker: UIDocumentPickerViewController?
    private var status = Status.idle
    private var identityReady: Bool
    private let updateReadiness: (Bool) -> Void

    init(identityReady: Bool, updateReadiness: @escaping (Bool) -> Void) {
        self.identityReady = identityReady
        self.updateReadiness = updateReadiness
        super.init(title: "导入 MFi 身份")
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func buildSections() -> [SettingsSection] {
        var sections = [SettingsSection([statusRow()])]
        if case .importing = status { return sections }
        sections.append(SettingsSection("从文件选取", footer: "将 \(AccessoryIdentityImportFiles.filenameList) 放在同一个文件夹，一次选齐后点“打开”。不会删除选择的原文件。", [
            .action("选择文件", icon: ("doc.on.doc", .systemBlue)) { [weak self] in self?.presentPicker() }
        ]))
        sections.append(SettingsSection("备用导入", footer: "如果“打开”后没有反应，先取消文件选择。在“文件 → 我的 iPhone → RideDeck → IdentityImport”中放齐三个文件，再点上方按钮。目录不存在时可手动创建。", [
            .action("从 IdentityImport 导入", icon: ("folder", .systemOrange)) { [weak self] in
                self?.importIdentity(from: .stagingDirectory)
            }
        ]))
        sections.append(SettingsSection("使用 App 内置身份", footer: "不想再用自己导入的身份时，清除本机钥匙串里的自定义身份即可；下次启动会自动改用 App 内置身份。骑行记录不受影响。", [
            .action("恢复 App 内置身份", icon: ("arrow.clockwise", .systemGreen)) { [weak self] in
                self?.restoreBundledIdentity()
            }
        ]))
        return sections
    }

    private func statusRow() -> SettingsRow {
        switch status {
        case .idle:
            let source = AccessoryIdentityStore.activeSource
            let title: String
            let message: String
            switch source {
            case .custom:
                title = "当前使用用户导入的 MFi 身份"
                message = "可导入新文件覆盖；不想用时点下方“恢复 App 内置身份”。"
            case .bundled:
                title = "当前使用 App 内置 MFi 身份"
                message = "可回主页点“一键启动”。也可以导入自己的身份覆盖内置身份。"
            case .unavailable:
                title = "MFi 身份不可用"
                message = "CarPlay 需要配件身份，请导入你有权使用的三份文件。仅使用骑行记录无需导入。"
            }
            let ready = source.isReady
            return .guide(title, icon: (ready ? "checkmark.circle.fill" : "key", ready ? .systemGreen : .systemGray), message)
        case .picking:
            return .guide("等待文件选择", icon: ("doc", .systemBlue), "如果已返回但没有开始导入，请用下方的备用导入。")
        case .importing:
            return .guide("正在导入", icon: ("hourglass", .systemBlue), "正在读取并校验文件，请稍候。")
        case .imported:
            let source = AccessoryIdentityStore.activeSource.title
            return .guide("导入成功", icon: ("checkmark.circle.fill", .systemGreen), "当前使用\(source)。MFi 身份已保存到本机钥匙串并优先使用。回主页点“一键启动”；随时可点下方“恢复 App 内置身份”。")
        case .failed(let message):
            let ready = AccessoryIdentityStore.activeSource.isReady
            return .guide("导入失败", icon: ("exclamationmark.circle.fill", .systemOrange), message + "\n\n原文件未删除。" + (ready ? "当前仍有可用身份。" : "修正后可以重试。"))
        }
    }

    private func presentPicker() {
        guard activePicker == nil, presentedViewController == nil else { return }
        // Use import mode so the provider hands off a local copy rather than opening in place.
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: true)
        picker.allowsMultipleSelection = true
        picker.delegate = self
        activePicker = picker
        status = .picking
        reloadPage()
        present(picker, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard controller === activePicker else { return }
        activePicker = nil
        importIdentity(from: .copies(urls))
        // The result is on this page, not in an alert competing with picker dismissal.
        if controller.presentingViewController != nil, !controller.isBeingDismissed {
            controller.dismiss(animated: true)
        }
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        guard controller === activePicker else { return }
        activePicker = nil
        status = .idle
        reloadPage()
    }

    /// 清除用户导入的身份，回到随 App 分发的默认身份（不删除任何用户文件）。
    private func restoreBundledIdentity() {
        AccessoryIdentityStore.deleteStoredIdentity()
        DiagnosticLogStore.shared.append("[MFi] 已清除自定义身份，改用 App 内置身份")
        identityReady = AccessoryIdentityStore.activeSource.isReady
        status = .idle
        updateReadiness(identityReady)
        reloadPage()
        UIAccessibility.post(notification: .announcement, argument: "已恢复 App 内置身份")
    }

    private func importIdentity(from source: Source) {
        if case .importing = status { return }
        status = .importing
        reloadPage()
        let notify = updateReadiness
        Self.importQueue.async { [weak self] in
            let failure: String?
            do {
                switch source {
                case .copies(let urls): _ = try AccessoryIdentityStore.importPickerCopies(urls)
                case .stagingDirectory: _ = try AccessoryIdentityStore.importFromDocuments()
                }
                failure = nil
            } catch {
                failure = error.localizedDescription
            }
            let ready = failure == nil || AccessoryIdentityStore.activeSource.isReady
            DispatchQueue.main.async { [weak self] in
                DiagnosticLogStore.shared.append(failure.map { "MFi 身份导入失败：\($0)" } ?? "MFi 身份导入成功")
                notify(ready)
                guard let self else { return }
                self.identityReady = ready
                self.status = failure.map(Status.failed) ?? .imported
                self.reloadPage()
                UIAccessibility.post(notification: .announcement, argument: failure == nil ? "导入成功" : "导入失败")
            }
        }
    }
}
