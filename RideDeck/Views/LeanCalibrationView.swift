import UIKit

/// 起骑前选择标准安装方向，或进行直立 / 左倾采样。
/// 这里只负责展示与动画，采样和判定都在 TelemetryService。
final class LeanCalibrationView: UIView {

    /// 用户点了「跳过校准」。
    var onSkip: ((LeanMountPreset?) -> Void)?
    var onUsePreset: ((LeanMountPreset) -> Void)?
    var onCustomCalibration: (() -> Void)?
    var onBackToMounts: (() -> Void)?
    var onConfirmUpright: (() -> Void)?
    var onStartRide: (() -> Void)?

    private let card = UIView()
    private let content = UIStackView()
    private let mountGrid = RDAdaptiveGrid()
    private let buttons = UIStackView()
    private var mountTiles: [LeanMountTile] = []
    private var selectedPreset: LeanMountPreset?
    private let titleLabel = UIView.rd_label("校准倾角", size: GlassDesign.pageTitle, weight: .semibold, color: Theme.color(GlassDesign.Focus.palette.text), lines: 0)
    private let hintLabel = UIView.rd_label("", size: GlassDesign.sectionTitle, weight: .semibold, color: Theme.color(GlassDesign.Focus.palette.lean), lines: 0)
    private let detailLabel = UIView.rd_label("", size: GlassDesign.caption, color: Theme.color(GlassDesign.Focus.palette.secondary), lines: 0)

    private let dial = UIView()
    private let ringBase = CAShapeLayer()
    private let ringFill = CAShapeLayer()
    private let phone = UIImageView(image: UIImage(systemName: "iphone"))
    private let arrow = UIImageView(image: UIImage(systemName: "arrow.left"))
    private var renderedPhase: LeanCalibrationPhase?

    private let stepRow = UIStackView()
    private var stepChips: [UIView] = []
    private var stepLabels: [UILabel] = []

    private let customButton = UIButton(type: .system)
    private let skipButton = UIButton(type: .system)
    private let actionButton = UIButton(type: .system)

    private let dialSize: CGFloat = 196
    private let arrowSpread: CGFloat = 62

    // MARK: - 初始化

    override init(frame: CGRect) {
        super.init(frame: frame)
        refreshMaterial()
        isUserInteractionEnabled = true
        setup()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        NotificationCenter.default.removeObserver(self)
        guard window != nil else { stopAnimations(); return }
        for name in [UIAccessibility.reduceTransparencyStatusDidChangeNotification,
                     UIAccessibility.reduceMotionStatusDidChangeNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(refreshMaterial), name: name, object: nil)
        }
        refreshMaterial()
    }

    @objc private func refreshMaterial() {
        let reduced = UIAccessibility.isReduceTransparencyEnabled || UIAccessibility.isReduceMotionEnabled
        backgroundColor = reduced ? Theme.color(GlassDesign.Focus.palette.canvas)
                                  : UIColor.black.withAlphaComponent(GlassDesign.Focus.scrimOpacity)
        if UIAccessibility.isReduceMotionEnabled {
            phone.layer.removeAllAnimations()
            arrow.layer.removeAllAnimations()
        }
    }

    private func setup() {
        card.rd_applyCardStyle(radius: GlassDesign.cardRadius, role: .focusCard)
        let scroll = UIScrollView()
        scroll.alwaysBounceVertical = false
        scroll.contentInsetAdjustmentBehavior = .never
        addSubview(scroll)
        scroll.translatesAutoresizingMaskIntoConstraints = false
        let stage = UIView()
        scroll.addSubview(stage)
        stage.translatesAutoresizingMaskIntoConstraints = false
        stage.addSubview(card)
        card.translatesAutoresizingMaskIntoConstraints = false
        let preferredHeight = stage.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor)
        preferredHeight.priority = .defaultLow
        let preferredWidth = card.widthAnchor.constraint(equalToConstant: 330)
        preferredWidth.priority = .defaultHigh
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: safeAreaLayoutGuide.bottomAnchor),
            stage.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            stage.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            stage.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            stage.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            stage.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
            stage.heightAnchor.constraint(greaterThanOrEqualTo: scroll.frameLayoutGuide.heightAnchor),
            card.centerXAnchor.constraint(equalTo: stage.centerXAnchor),
            card.centerYAnchor.constraint(equalTo: stage.centerYAnchor),
            card.leadingAnchor.constraint(greaterThanOrEqualTo: stage.leadingAnchor, constant: 14),
            card.topAnchor.constraint(greaterThanOrEqualTo: stage.topAnchor, constant: 10),
            preferredWidth, preferredHeight
        ])

        setupDial()
        setupSteps()
        setupMountGrid()
        setupButtons()

        titleLabel.textAlignment = .center
        hintLabel.textAlignment = .center
        hintLabel.numberOfLines = 0
        detailLabel.textAlignment = .center
        detailLabel.numberOfLines = 0

        [titleLabel, hintLabel, detailLabel, buttonRow()].forEach { content.addArrangedSubview($0) }
        for view in [titleLabel, hintLabel, detailLabel, buttons] as [UIView] {
            view.widthAnchor.constraint(equalTo: content.widthAnchor).isActive = true
        }
        content.axis = .vertical
        content.alignment = .center
        content.spacing = GlassDesign.gap
        content.setCustomSpacing(GlassDesign.inset, after: hintLabel)
        card.rd_fill(with: content, insets: .init(top: GlassDesign.cardInset, left: GlassDesign.inset,
                                                   bottom: GlassDesign.inset, right: GlassDesign.inset))

        showMounts(selected: nil)
    }

    private func setupDial() {
        dial.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            dial.widthAnchor.constraint(equalToConstant: dialSize),
            dial.heightAnchor.constraint(equalToConstant: dialSize)
        ])

        ringBase.fillColor = UIColor.clear.cgColor
        ringBase.strokeColor = Theme.color(GlassDesign.Focus.palette.separator).cgColor
        ringBase.lineWidth = 7
        dial.layer.addSublayer(ringBase)

        ringFill.fillColor = UIColor.clear.cgColor
        ringFill.strokeColor = Theme.color(GlassDesign.Focus.palette.lean).cgColor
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
        ["1 直立取样", "2 左倾取样"].forEach { stepRow.addArrangedSubview(makeChip($0)) }
    }

    private func makeChip(_ text: String) -> UIView {
        let chip = UIView.rd_card(radius: GlassDesign.controlRadius, role: .focusInset)
        let label = UIView.rd_label(text, size: GlassDesign.caption, weight: .semibold,
                                   color: Theme.color(GlassDesign.Focus.palette.secondary), lines: 0)
        chip.rd_fill(with: label, insets: .init(top: GlassDesign.tight, left: GlassDesign.small,
                                                bottom: GlassDesign.tight, right: GlassDesign.small))
        stepChips.append(chip)
        stepLabels.append(label)
        return chip
    }

    private func setupMountGrid() {
        mountGrid.gridSpacing = GlassDesign.small
        mountTiles = LeanMountPreset.allCases.map { preset in
            let tile = LeanMountTile(preset: preset)
            tile.addTarget(self, action: #selector(presetTapped(_:)), for: .touchUpInside)
            return tile
        }
        mountGrid.setItems(mountTiles, columns: 2)
    }

    private func setupButtons() {
        customButton.rd_style(.focusSecondary)
        customButton.addTarget(self, action: #selector(customTapped), for: .touchUpInside)
        skipButton.setTitle("跳过", for: .normal)
        skipButton.rd_style(.focusQuiet)
        skipButton.addTarget(self, action: #selector(skipTapped), for: .touchUpInside)

        actionButton.setTitle("确认直立", for: .normal)
        actionButton.rd_style(.primary)
        actionButton.setTitleColor(Theme.color(GlassDesign.Focus.palette.muted), for: .disabled)
        actionButton.addTarget(self, action: #selector(actionTapped), for: .touchUpInside)
        actionButton.isHidden = true
    }

    private func buttonRow() -> UIStackView {
        [customButton, actionButton, skipButton].forEach { buttons.addArrangedSubview($0) }
        buttons.axis = .horizontal
        buttons.distribution = .fillEqually
        buttons.spacing = GlassDesign.small
        return buttons
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let large = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        let axis: NSLayoutConstraint.Axis = large || card.bounds.width < 300 ? .vertical : .horizontal
        if buttons.axis != axis { buttons.axis = axis }
        if stepRow.axis != axis { stepRow.axis = axis }
        mountGrid.setColumns(large ? 1 : 2)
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

    func showMounts(selected: LeanMountPreset?) {
        stopAnimations()
        selectedPreset = selected
        renderedPhase = .mountSelection
        dial.removeFromSuperview()
        stepRow.removeFromSuperview()
        if mountGrid.superview == nil {
            content.insertArrangedSubview(mountGrid, at: 2)
            mountGrid.widthAnchor.constraint(equalTo: content.widthAnchor).isActive = true
        }
        titleLabel.text = "选择手机安装方向"
        hintLabel.text = "从骑手视角看手机屏幕"
        customButton.setTitle("自定义校准", for: .normal)
        skipButton.isHidden = false
        actionButton.setTitle("开始骑行", for: .normal)
        actionButton.isHidden = false
        updateMountSelection()
    }

    private func updateMountSelection() {
        mountTiles.forEach { $0.isSelected = $0.preset == selectedPreset }
        actionButton.isEnabled = selectedPreset != nil
        detailLabel.text = selectedPreset.map { "已选\($0.title)，可直接骑行。斜装或支架有侧偏，请用自定义校准。" }
            ?? "橙色标记是手机顶部。跳过且未选方向时，只记录参考倾角，不区分左右。"
    }

    private func showCalibrationContent() {
        mountGrid.removeFromSuperview()
        if dial.superview == nil {
            content.insertArrangedSubview(dial, at: 2)
            content.insertArrangedSubview(stepRow, at: 3)
        }
        titleLabel.text = "自定义倾角校准"
        customButton.setTitle("返回", for: .normal)
        skipButton.isHidden = false
    }

    /// 只有阶段变化时重建动画，其余采样更新进度及相对直立的角度。
    func render(phase: LeanCalibrationPhase, progress: Double, leanFromUpright: Double? = nil) {
        guard phase != .mountSelection else { showMounts(selected: selectedPreset); return }
        if renderedPhase == .mountSelection { showCalibrationContent() }
        let clamped = CGFloat(min(1, max(0, progress)))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ringFill.strokeEnd = clamped
        CATransaction.commit()
        ringFill.strokeColor = Theme.color(GlassDesign.Focus.palette.lean).cgColor

        let phaseChanged = renderedPhase != phase
        renderedPhase = phase

        switch phase {
        case .mountSelection: break
        case .position:
            if phaseChanged {
                hintLabel.text = "停车后固定手机，扶正车身"
                highlightStep(0)
                animatePhone(direction: 0)
                animateArrow(direction: 0)
            }
            detailLabel.text = "准备好再点「确认直立」，不会自动开始。"
            actionButton.setTitle("确认直立", for: .normal)
            actionButton.isHidden = false
            actionButton.isEnabled = true
        case .upright:
            hintLabel.text = "保持车身直立，不要晃动"
            detailLabel.text = "稳定取样约 2 秒 · \(Int(clamped * 100))%"
            actionButton.isHidden = true
        case .left:
            if phaseChanged {
                hintLabel.text = "缓慢向左倾斜车身"
                highlightStep(1)
                animatePhone(direction: -1)
                animateArrow(direction: -1)
            }
            if let angle = leanFromUpright, LeanReference.leftRange.contains(angle) {
                detailLabel.text = "已倾斜约 \(Int(angle.rounded()))°，保持不动约 2.5 秒 · \(Int(clamped * 100))%"
            } else {
                detailLabel.text = "建议轻轻左倾约 10°–20°。看到进度后保持不动，无需改变手机方向。"
            }
            actionButton.isHidden = true
        case .finished:
            if phaseChanged {
                hintLabel.text = "校准完成，请扶正车身"
                highlightStep(1)
                stopAnimations()
                phone.image = UIImage(systemName: "checkmark.circle.fill")
                phone.tintColor = Theme.shared.green
                arrow.isHidden = true
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            }
            detailLabel.text = "不用再向右倾。准备好后点「开始骑行」。"
            actionButton.setTitle("开始骑行", for: .normal)
            actionButton.isHidden = false
            actionButton.isEnabled = true
            skipButton.isHidden = true
        }
    }

    func updateLeanCheck(signedDegrees: Double?) {
        guard renderedPhase == .finished, let signedDegrees else { return }
        let angle = Int(signedDegrees.rounded())
        let direction = angle < 0 ? "左倾 " : angle > 0 ? "右倾 " : ""
        detailLabel.text = "当前 \(direction)\(abs(angle))°。扶正后应接近 0°，准备好再开始骑行。"
    }

    func render(failure message: String) {
        showCalibrationContent()
        stopAnimations()
        renderedPhase = nil
        let danger = Theme.shared.destructive
        ringFill.strokeColor = danger.resolvedColor(with: traitCollection).cgColor
        hintLabel.text = "无法校准"
        detailLabel.text = message
        actionButton.isHidden = true
        phone.image = UIImage(systemName: "exclamationmark.circle")
        phone.tintColor = danger
        arrow.isHidden = true
    }

    // MARK: - 动画

    private func highlightStep(_ active: Int) {
        for (index, chip) in stepChips.enumerated() {
            let isActive = index == active
            chip.rd_applyCardStyle(radius: GlassDesign.controlRadius, role: isActive ? .focusSelection : .focusInset)
            stepLabels[index].textColor = Theme.color(isActive ? GlassDesign.Focus.palette.lean
                                                               : GlassDesign.Focus.palette.secondary)
        }
    }

    private func animatePhone(direction: CGFloat) {
        stopAnimations()
        phone.image = UIImage(systemName: "iphone")
        phone.tintColor = .white
        phone.transform = .identity
        if UIAccessibility.isReduceMotionEnabled {
            phone.transform = CGAffineTransform(rotationAngle: direction * 22 * .pi / 180)
            return
        }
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
        guard !UIAccessibility.isReduceMotionEnabled else { return }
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
        onSkip?(selectedPreset)
    }

    @objc private func presetTapped(_ tile: LeanMountTile) {
        selectedPreset = tile.preset
        updateMountSelection()
    }

    @objc private func customTapped() {
        if renderedPhase == .mountSelection { onCustomCalibration?() }
        else {
            onBackToMounts?()
            showMounts(selected: selectedPreset)
        }
    }

    @objc private func actionTapped() {
        if renderedPhase == .mountSelection, let selectedPreset { onUsePreset?(selectedPreset) }
        else if renderedPhase == .finished { onStartRide?() }
        else if renderedPhase == .position {
            actionButton.isEnabled = false
            onConfirmUpright?()
        }
    }
}

/// A rotated phone outline, with a coloured earpiece to disambiguate the two landscape poses.
private final class LeanMountGlyph: UIView {
    private let preset: LeanMountPreset

    init(preset: LeanMountPreset) {
        self.preset = preset
        super.init(frame: .zero)
        isOpaque = false
        isAccessibilityElement = false
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: bounds.midX, y: bounds.midY)
        context.rotate(by: CGFloat(preset.clockwiseQuarterTurns) * .pi / 2)
        let outline = UIBezierPath(roundedRect: CGRect(x: -11, y: -19, width: 22, height: 38), cornerRadius: 5)
        outline.lineWidth = 1.8
        UIColor.white.withAlphaComponent(0.86).setStroke()
        outline.stroke()
        let top = UIBezierPath(roundedRect: CGRect(x: -5.5, y: -15.5, width: 11, height: 3), cornerRadius: 1.5)
        Theme.shared.orange.setFill()
        top.fill()
    }
}

private final class LeanMountTile: UIButton {
    let preset: LeanMountPreset

    init(preset: LeanMountPreset) {
        self.preset = preset
        super.init(frame: .zero)
        isAccessibilityElement = true
        accessibilityLabel = preset.title
        heightAnchor.constraint(greaterThanOrEqualToConstant: GlassDesign.minimumTarget).isActive = true
        let glyph = LeanMountGlyph(preset: preset)
        let name = UIView.rd_label(preset.title, size: GlassDesign.caption, weight: .semibold, color: Theme.color(GlassDesign.Focus.palette.text), lines: 0)
        let stack = UIStackView(arrangedSubviews: [glyph, name])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 3
        stack.isUserInteractionEnabled = false
        stack.accessibilityElementsHidden = true
        rd_fill(with: stack, insets: UIEdgeInsets(top: 7, left: 4, bottom: 7, right: 4))
        NSLayoutConstraint.activate([glyph.widthAnchor.constraint(equalToConstant: 42),
                                     glyph.heightAnchor.constraint(equalToConstant: 42)])
        refreshSelection()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isSelected: Bool { didSet { refreshSelection() } }

    private func refreshSelection() {
        rd_applyCardStyle(radius: GlassDesign.controlRadius, role: isSelected ? .focusSelection : .focusInset)
        accessibilityTraits = isSelected ? [.button, .selected] : [.button]
    }
}
