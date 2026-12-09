import UIKit

/// Standalone display for users who do not want to start a telemetry recording.
final class RDCarPlayDisplayViewController: UIViewController {
    private let canvas = UIView()
    private let status = UILabel()
    private lazy var startStop = button("播放 / 停止", "play.circle") { CarPlayService.shared.toggle() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        status.rd_useFont(size: GlassDesign.caption)
        status.textColor = Theme.color(GlassDesign.Focus.palette.text)
        status.numberOfLines = 0
        status.textAlignment = .center
        let close = button("关闭显示", "xmark.circle") { [weak self] in self?.dismiss(animated: true) }
        let pip = button("画中画", "pip") { _ = CarPlayService.shared.startPictureInPicture() }
        let bar = UIStackView(arrangedSubviews: [close, status, startStop, pip])
        bar.alignment = .center; bar.spacing = 8
        let controls = [CarPlayControl.home, .back, .previous, .playPause, .next, .siri]
        let transport = UIStackView(arrangedSubviews: controls.map { control in
            button(control.title, control.symbol) { CarPlayService.shared.press(control) }
        })
        transport.distribution = .fillEqually
        let stack = UIStackView(arrangedSubviews: [bar, canvas, transport])
        stack.axis = .vertical; stack.spacing = 8
        view.addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: safe.topAnchor, constant: 6),
            stack.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -6),
            stack.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 8),
            stack.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -8)
        ])
        canvas.rd_fill(with: CarPlayService.shared.screenView)
        NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: .carPlayStatusChanged, object: nil)
        refresh()
    }

    @objc private func refresh() {
        let service = CarPlayService.shared
        status.text = service.statusMessage
        startStop.accessibilityLabel = service.isRunning ? "停止 CarPlay" : "启动 CarPlay"
        startStop.setImage(UIImage(systemName: service.isRunning ? "stop.circle" : "play.circle"), for: .normal)
    }

    private func button(_ title: String, _ icon: String, run: @escaping () -> Void) -> UIButton {
        let button = UIButton(type: .system)
        button.rd_style(.focusIcon)
        button.accessibilityLabel = title
        button.setImage(UIImage(systemName: icon), for: .normal)
        button.addAction(UIAction { _ in run() }, for: .touchUpInside)
        NSLayoutConstraint.activate([button.widthAnchor.constraint(greaterThanOrEqualToConstant: GlassDesign.minimumTarget),
                                     button.heightAnchor.constraint(equalToConstant: GlassDesign.minimumTarget)])
        return button
    }
}
