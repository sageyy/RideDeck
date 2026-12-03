import UIKit
import UniformTypeIdentifiers

final class RDHTTPSSettingsViewController: RDSettingsPageHost, UIDocumentPickerDelegate {
    private let mode = ChoiceMenu(items: ["本机证书 / IP", "本机证书 / sslip.io", "DuckDNS / 公开证书"])
    private let domain = UITextField()
    private let token = UITextField()

    init() { super.init(title: "HTTPS 证书与域名") }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func viewDidLoad() {
        super.viewDidLoad()
        mode.selectedSegmentIndex = HTTPSConfiguration.mode.rawValue
        mode.addTarget(self, action: #selector(changeMode), for: .valueChanged)
        domain.text = HTTPSConfiguration.domain
        token.isSecureTextEntry = true
        [domain, token].forEach {
            $0.autocapitalizationType = .none
            $0.autocorrectionType = .no
            $0.addTarget(self, action: #selector(saveFields), for: .editingDidEnd)
        }
    }

    override func buildSections() -> [SettingsSection] {
        var sections = [SettingsSection("浏览器 HTTPS", footer: "设置在下次启动浏览器输出时生效。本机证书需在接收设备上安装并信任。", [
            .control("证书模式", mode)
        ])]
        if HTTPSConfiguration.mode == .duckDNS {
            sections.append(SettingsSection("DuckDNS", footer: "令牌不回显，保存在钥匙串。仅点“更新 DNS”时才向 DuckDNS 发送当前局域网 IP。", [
                .field("域名", domain, placeholder: "名称.duckdns.org"),
                .field("Token", token, placeholder: "留空则沿用已保存的 Token"),
                .action("导入 P12 证书") { [weak self] in self?.pickCertificate() },
                .action("更新 DNS") { [weak self] in self?.updateDNS() }
            ]))
        }
        return sections
    }

    @objc private func changeMode() {
        view.endEditing(true)
        HTTPSConfiguration.mode = HTTPSConfiguration.Mode(rawValue: mode.selectedSegmentIndex) ?? .local
        reloadPage()
    }

    @objc private func saveFields() {
        HTTPSConfiguration.domain = (domain.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let value = (token.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        do { try HTTPSConfiguration.saveSecret(Data(value.utf8), name: "duckToken"); token.text = nil }
        catch { showResult(error.localizedDescription) }
    }

    private func pickCertificate() {
        view.endEditing(true)
        guard HTTPSConfiguration.normalizedDomain(HTTPSConfiguration.domain) != nil else {
            showResult("请先填写有效的 DuckDNS 域名。"); return
        }
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [UTType(filenameExtension: "p12") ?? .data], asCopy: true)
        picker.delegate = self
        present(picker, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else { return }
        let prompt = UIAlertController(title: "导入 P12", message: "输入证书文件密码。", preferredStyle: .alert)
        prompt.addTextField { $0.isSecureTextEntry = true }
        prompt.addAction(UIAlertAction(title: "取消", style: .cancel))
        prompt.addAction(UIAlertAction(title: "导入", style: .default) { [weak self, weak prompt] _ in
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            do {
                let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                guard (1...(512 * 1024)).contains(size) else { throw ConfigurationError("证书为空或超过 512 KB。") }
                try HTTPSConfiguration.importCertificate(Data(contentsOf: url), password: prompt?.textFields?.first?.text ?? "")
                self?.showResult("证书已验证并保存到钥匙串。")
            } catch { self?.showResult(error.localizedDescription) }
        })
        present(prompt, animated: true)
    }

    private func updateDNS() {
        view.endEditing(true)
        guard let address = ReceiverConfiguration.wifiIPv4Address() else { showResult("请先连接 Wi-Fi。"); return }
        Task { [weak self] in
            do { try await HTTPSConfiguration.updateDNS(address: address); self?.showResult("DNS 已更新。") }
            catch { self?.showResult(error.localizedDescription) }
        }
    }

    private func showResult(_ message: String) {
        let alert = UIAlertController(title: "HTTPS 设置", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "好", style: .default))
        present(alert, animated: true)
    }
}
