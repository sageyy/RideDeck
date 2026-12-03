import UIKit

/// 起骑前的倾角校准向导：动画提示「放好手机 → 向左倾斜 → 向右倾斜」。
/// 这里只负责展示与动画，采样和判定都在 TelemetryService。
final class LeanCalibrationView: UIView {

    /// 用户点了「跳过校准」。
    var onSkip: (() -> Void)?
    /// 用户在校准失败后点了「重新校准」。
    var onRetry: (() -> Void)?

    private let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterialDark))
    private let card = UIView()
    private let titleLabel = UIView.rd_label("校准倾角", size: 22, weight: .heavy, color: .white)
    private let hintLabel = UIView.rd_label("", size: 17, weight: .bold, color: Theme.shared.orange)
    private let detailLabel = UIView.rd_label("", size: 12, weight: .regular,
                                              color: UIColor.white.withAlphaComponent(0.6))

    private let dial = UIView()
    private let ringBase = CAShapeLayer()
    private let ringFill = CAShapeLayer()
    private let phone = UIImageView(image: UIImage(systemName: "iphone"))
    private let arrow = UIImageView(image: UIImage(systemName: "arrow.left"))
    private var renderedPhase: LeanCalibrationPhase?

    private let stepRow = UIStackView()
    private var stepChips: [UIView] = []
    private var stepLabels: [UILabel] = []

    private let skipButton = UIButton(type: .system)
    private let retryButton = UIButton(type: .system)

    private let dialSize: CGFloat = 196
    private let arrowSpread: CGFloat = 62

    // MARK: - 初始化

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor.black.withAlphaComponent(0.55)
        isUserInteractionEnabled = true
        setup()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func setup() {
        blur.isUserInteractionEnabled = false
        addSubview(blur)
        blur.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            blur.leadingAnchor.constraint(equalTo: leadingAnchor),
            blur.trailingAnchor.constraint(equalTo: trailingAnchor),
            blur.topAnchor.constraint(equalTo: topAnchor),
            blur.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])

        card.backgroundColor = UIColor(white: 0.09, alpha: 0.96)
        card.layer.cornerRadius = 26
        card.layer.borderWidth = 1.0 / UIScreen.main.scale
        card.layer.borderColor = UIColor.white.withAlphaComponent(0.1).cgColor
        addSubview(card)
        card.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            card.centerXAnchor.constraint(equalTo: centerXAnchor),
            card.centerYAnchor.constraint(equalTo: centerYAnchor),
            card.widthAnchor.constraint(equalToConstant: min(330, UIScreen.main.bounds.width - 40))
        ])

        setupDial()
        setupSteps()
        setupButtons()

        titleLabel.textAlignment = .center
        hintLabel.textAlignment = .center
        hintLabel.numberOfLines = 2
        detailLabel.textAlignment = .center
        detailLabel.numberOfLines = 2

        let stack = UIStackView(arrangedSubviews: [titleLabel, hintLabel, dial, stepRow,
                                                   detailLabel, buttonRow()])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 10
        stack.setCustomSpacing(16, after: hintLabel)
        stack.setCustomSpacing(16, after: dial)
        stack.setCustomSpacing(14, after: stepRow)
        card.addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -20),
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 24),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -18)
        ])

        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.35
        layer.shadowRadius = 24
        layer.shadowOffset = CGSize(width: 0, height: 10)

        render(phase: .upright, progress: 0)
    }

    private func setupDial() {
        dial.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            dial.widthAnchor.constraint(equalToConstant: dialSize),
            dial.heightAnchor.constraint(equalToConstant: dialSize)
        ])

        ringBase.fillColor = UIColor.clear.cgColor
        ringBase.strokeColor = UIColor.white.withAlphaComponent(0.12).cgColor
        ringBase.lineWidth = 7
        dial.layer.addSublayer(ringBase)

        ringFill.fillColor = UIColor.clear.cgColor
        ringFill.strokeColor = Theme.shared.orange.cgColor
        ringFill.lineWidth = 7
        ringFill.lineCap = .round
        ringFill.strokeEnd = 0
        dial.layer.addSublayer(ringFill)

        phone.contentMode = .scaleAspectFit
        phone.tintColor = .white
        phone.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 62, weight: .light)
        dial.addSubview(phone)
        phone.translatesAutoresizingMaskIntoConstraints = false

        arrow.contentMode = .scaleAspectFit
        arrow.tintColor = Theme.shared.orange
        arrow.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 26, weight: .bold)
        dial.addSubview(arrow)
        arrow.translatesAutoresizingMaskIntoConstraints = false

        NSLayoutConstraint.activate([
            phone.centerXAnchor.constraint(equalTo: dial.centerXAnchor),
            phone.centerYAnchor.constraint(equalTo: dial.centerYAnchor),
            phone.widthAnchor.constraint(equalToConstant: 60),
            phone.heightAnchor.constraint(equalToConstant: 88),
            arrow.centerXAnchor.constraint(equalTo: dial.centerXAnchor),
            arrow.centerYAnchor.constraint(equalTo: dial.centerYAnchor),
            arrow.widthAnchor.constraint(equalToConstant: 30),
            arrow.heightAnchor.constraint(equalToConstant: 30)
        ])
    }

    private func setupSteps() {
        stepRow.axis = .horizontal
        stepRow.alignment = .center
        stepRow.spacing = 8
        ["1 放好手机", "2 向左倾斜", "3 向右倾斜"].forEach { stepRow.addArrangedSubview(makeChip($0)) }
    }

    private func makeChip(_ text: String) -> UIView {
        let chip = UIView()
        chip.layer.cornerRadius = 11
        chip.backgroundColor = UIColor.white.withAlphaComponent(0.07)
        let label = UIView.rd_label(text, size: 11, weight: .semibold,
                                    color: UIColor.white.withAlphaComponent(0.6))
        chip.rd_fill(with: label, insets: UIEdgeInsets(top: 5, left: 9, bottom: 5, right: 9))
        stepChips.append(chip)
        stepLabels.append(label)
        return chip
    }

    private func setupButtons() {
        skipButton.setTitle("跳过校准", for: .normal)
        skipButton.setTitleColor(UIColor.white.withAlphaComponent(0.55), for: .normal)
        skipButton.titleLabel?.font = .systemFont(ofSize: 14, weight: .semibold)
        skipButton.addTarget(self, action: #selector(skipTapped), for: .touchUpInside)

        retryButton.setTitle("重新校准", for: .normal)
        retryButton.setTitleColor(Theme.shared.orange, for: .normal)
        retryButton.titleLabel?.font = .systemFont(ofSize: 15, weight: .bold)
        retryButton.addTarget(self, action: #selector(retryTapped), for: .touchUpInside)
        retryButton.isHidden = true
    }

    private func buttonRow() -> UIStackView {
        let row = UIStackView(arrangedSubviews: [retryButton, skipButton])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 28
        return row
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let center = CGPoint(x: dial.bounds.midX, y: dial.bounds.midY)
        let radius = min(dial.bounds.width, dial.bounds.height) / 2 - 10
        guard radius > 0 else { return }
        let path = UIBezierPath(arcCenter: center, radius: radius,
                                startAngle: -.pi / 2, endAngle: .pi * 1.5, clockwise: true)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ringBase.path = path.cgPath
        ringFill.path = path.cgPath
        CATransaction.commit()
    }

    // MARK: - 展示状态

    /// 当前阶段与进度（0...1）。由 TelemetryService 在主线程 30 Hz 回调，
    /// 所以提示动画只在阶段变化时重建，其余帧只更新进度环与文案。
    func render(phase: LeanCalibrationPhase, progress: Double) {
        let clamped = CGFloat(min(1, max(0, progress)))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ringFill.strokeEnd = clamped
        CATransaction.commit()
        ringFill.strokeColor = Theme.shared.orange.cgColor

        let phaseChanged = renderedPhase != phase
        renderedPhase = phase

        switch phase {
        case .upright:
            if phaseChanged {
                hintLabel.text = "把手机固定在车上，保持车身直立"
                highlightStep(0)
                animatePhone(direction: 0)
                animateArrow(direction: 0)
            }
            detailLabel.text = "保持约 1 秒，不要手持晃动"
        case .left, .right:
            let direction: CGFloat = phase == .left ? -1 : 1
            if phaseChanged {
                hintLabel.text = phase == .left ? "向左倾斜车身" : "向右倾斜车身"
                highlightStep(phase == .left ? 1 : 2)
                animatePhone(direction: direction)
                animateArrow(direction: direction)
            }
            detailLabel.text = "倾斜 12° 以上并保持，进度 \(Int(clamped * 100))%"
        case .finished:
            if phaseChanged {
                hintLabel.text = "校准完成"
                highlightStep(2)
                stopAnimations()
                phone.image = UIImage(systemName: "checkmark.circle.fill")
                phone.tintColor = Theme.shared.green
                arrow.isHidden = true
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            }
            detailLabel.text = "倾角与 G 值已就绪"
        }
    }

    /// 校准失败：停在当前画面，给出原因和「重新校准」。
    func render(failure message: String) {
        stopAnimations()
        renderedPhase = nil
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ringFill.strokeColor = Theme.shared.destructive.cgColor
        CATransaction.commit()
        hintLabel.text = "校准失败"
        detailLabel.text = message
        retryButton.isHidden = false
        phone.image = UIImage(systemName: "exclamationmark.circle")
        phone.tintColor = Theme.shared.destructive
        arrow.isHidden = true
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
    }

    // MARK: - 动画

    private func highlightStep(_ active: Int) {
        for (index, chip) in stepChips.enumerated() {
            let isActive = index == active
            chip.backgroundColor = isActive
                ? Theme.shared.orange.withAlphaComponent(0.9)
                : UIColor.white.withAlphaComponent(0.07)
            stepLabels[index].textColor = isActive
                ? .white
                : UIColor.white.withAlphaComponent(0.6)
        }
    }

    private func animatePhone(direction: CGFloat) {
        stopAnimations()
        phone.image = UIImage(systemName: "iphone")
        phone.transform = .identity
        // 直立阶段轻微上下浮动，倾斜阶段左右摆动，形成持续可见的提示。
        UIView.animate(withDuration: 0.85, delay: 0.1,
                       options: [.repeat, .autoreverse, .curveEaseInOut, .allowUserInteraction],
                       animations: { [weak self] in
            guard let self else { return }
            if direction == 0 {
                self.phone.transform = CGAffineTransform(translationX: 0, y: 6)
            } else {
                self.phone.transform = CGAffineTransform(rotationAngle: direction * 22 * .pi / 180)
                    .translatedBy(x: direction * 8, y: 0)
            }
        })
    }

    private func animateArrow(direction: CGFloat) {
        arrow.layer.removeAllAnimations()
        guard direction != 0 else {
            arrow.isHidden = true
            arrow.transform = .identity
            return
        }
        arrow.isHidden = false
        arrow.image = UIImage(systemName: direction < 0 ? "arrow.left" : "arrow.right")
        let base = CGAffineTransform(translationX: direction * arrowSpread, y: 0)
        arrow.transform = base
        UIView.animate(withDuration: 0.7, delay: 0,
                       options: [.repeat, .autoreverse, .curveEaseInOut, .allowUserInteraction],
                       animations: { [weak self] in
            guard let self else { return }
            self.arrow.transform = base.translatedBy(x: direction * 14, y: 0)
        })
    }

    private func stopAnimations() {
        phone.layer.removeAllAnimations()
        phone.transform = .identity
        arrow.layer.removeAllAnimations()
        arrow.transform = .identity
    }

    // MARK: - 交互

    @objc private func skipTapped() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        onSkip?()
    }

    @objc private func retryTapped() {
        retryButton.isHidden = true
        arrow.isHidden = true
        render(phase: .upright, progress: 0)
        onRetry?()
    }
}
