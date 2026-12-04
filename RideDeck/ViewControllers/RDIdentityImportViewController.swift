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
        return sections
    }

    private func statusRow() -> SettingsRow {
        switch status {
        case .idle:
            let title = identityReady ? "MFi 身份已就绪" : "尚未导入 MFi 身份"
            let message = identityReady ? "可回主页点“一键启动”。" : "CarPlay 需要导入你有权使用的配件身份。仅使用骑行记录无需导入。"
            return .guide(title, icon: (identityReady ? "checkmark.circle.fill" : "key", identityReady ? .systemGreen : .systemGray), message)
        case .picking:
            return .guide("等待文件选择", icon: ("doc", .systemBlue), "如果已返回但没有开始导入，请用下方的备用导入。")
        case .importing:
            return .guide("正在导入", icon: ("hourglass", .systemBlue), "正在读取并校验文件，请稍候。")
        case .imported:
            return .guide("导入成功", icon: ("checkmark.circle.fill", .systemGreen), "MFi 身份已保存到本机钥匙串。回主页点“一键启动”即可。")
        case .failed(let message):
            return .guide("导入失败", icon: ("exclamationmark.circle.fill", .systemOrange), message + "\n\n原文件未删除。" + (identityReady ? "当前仍有可用身份。" : "修正后可以重试。"))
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
            let ready = failure == nil || (try? AccessoryIdentityStore.load()) != nil || (try? AccessoryIdentityStore.loadFromBundle()) != nil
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
