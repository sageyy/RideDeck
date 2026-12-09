import Photos
import UIKit

/// Optional payment handoffs; the QR image is loaded only when this page is opened.
final class CoffeeSupportViewController: RDSettingsPageHost {
    private lazy var qrPreview = makeQRPreview()
    private var savingCode = false

    init() { super.init(title: CWL("请我喝杯咖啡")) }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func buildSections() -> [SettingsSection] {
        let alipay = SettingsSection(CWL("支付宝"), [
            .externalLink(CWL("打开支付宝"), icon: ("arrow.up.right.square", .systemBlue)) { [weak self] in
                self?.openAlipay()
            },
            .action(CWL("复制支付宝账号"), icon: ("doc.on.doc", .systemBlue)) { [weak self] in
                self?.copyAlipayAccount()
            }
        ])
        guard let qrPreview else {
            return [alipay, SettingsSection(CWL("微信"), [.info(CWL("微信收款码"), CWL("暂不可用"))])]
        }
        let weChat = SettingsSection(CWL("微信"), footer: CWL("可在微信「扫一扫」中从相册选择这张收款码。"), [
            .view(qrPreview),
            .action(CWL("保存到相册"), icon: ("square.and.arrow.down", .systemGreen)) { [weak self] in
                self?.saveWeChatCode()
            }
        ])
        return [alipay, weChat]
    }

    private func openAlipay() {
        // Open the recipient-specific URL on every explicit tap. iOS can report opening the
        // app, but it cannot report whether Alipay showed or blocked the transfer screen.
        Task { @MainActor [weak self] in
            let opened = await UIApplication.shared.open(CoffeeSupport.alipayURL)
            if !opened {
                self?.showNotice(CWL("未能打开支付宝"), message: CWL("请确认已安装支付宝后重试。"))
            }
        }
    }

    private func copyAlipayAccount() {
        UIPasteboard.general.setItems([["public.utf8-plain-text": CoffeeSupport.alipayAccount]],
                                      options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(600)])
        showNotice(CWL("已复制"), message: CWL("可在支付宝转账中粘贴该账号。"))
    }

    private func makeQRPreview() -> UIView? {
        guard let url = CoffeeSupport.weChatCodeURL, let image = UIImage(contentsOfFile: url.path) else { return nil }
        let preview = UIView()
        let code = UIImageView(image: image)
        code.contentMode = .scaleAspectFit
        code.accessibilityIgnoresInvertColors = true
        code.isAccessibilityElement = true
        code.accessibilityLabel = CWL("微信收款码")
        code.translatesAutoresizingMaskIntoConstraints = false
        preview.addSubview(code)
        let preferredWidth = code.widthAnchor.constraint(equalToConstant: 248)
        preferredWidth.priority = UILayoutPriority(999)
        NSLayoutConstraint.activate([
            code.centerXAnchor.constraint(equalTo: preview.centerXAnchor),
            code.widthAnchor.constraint(lessThanOrEqualTo: preview.widthAnchor),
            preferredWidth,
            code.heightAnchor.constraint(equalTo: code.widthAnchor, multiplier: image.size.height / image.size.width),
            code.topAnchor.constraint(equalTo: preview.topAnchor, constant: 8),
            code.bottomAnchor.constraint(equalTo: preview.bottomAnchor, constant: -8)
        ])
        return preview
    }

    private func saveWeChatCode() {
        guard !savingCode, let url = CoffeeSupport.weChatCodeURL else { return }
        savingCode = true
        Task { @MainActor [weak self] in
            let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            guard let self else { return }
            defer { savingCode = false }
            guard status == .authorized || status == .limited else {
                showNotice(CWL("需要保存照片的权限"), message: CWL("请在系统设置中允许 RideDeck 添加照片，然后重试。"),
                           offerSettings: status == .denied)
                return
            }
            do {
                // Save the bundled image at full size, not a screenshot of the displayed row.
                try await PHPhotoLibrary.shared().performChanges {
                    PHAssetCreationRequest.forAsset().addResource(with: .photo, fileURL: url, options: nil)
                }
                showNotice(CWL("已保存到相册"))
            } catch {
                showNotice(CWL("保存失败"), message: CWL("请稍后重试，或检查相册权限及可用存储空间。"))
            }
        }
    }

    private func showNotice(_ title: String, message: String? = nil, offerSettings: Bool = false) {
        guard viewIfLoaded?.window != nil, navigationController?.topViewController === self,
              presentedViewController == nil else { return }
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        if offerSettings {
            alert.addAction(UIAlertAction(title: CWL("取消"), style: .cancel))
            alert.addAction(UIAlertAction(title: CWL("打开设置"), style: .default) { _ in
                guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
                UIApplication.shared.open(url)
            })
        } else {
            alert.addAction(UIAlertAction(title: CWL("好"), style: .default))
        }
        present(alert, animated: true)
    }
}
