import UIKit

/// 「仪表布局」编辑页：用 16:9 预览模拟 CarPlay 画面，四块面板可拖动并吸附到 2.5% 网格。
/// 坐标与 CarPlay 叠加层共用 TelemetryLayout，手机预览与车机显示保持一致。
final class TelemetryLayoutViewController: UIViewController {

    private let vehicleID: UUID
    private var layout: TelemetryLayout
    private var isLocked = false
    private var isStationary = true

    private let scrollView = UIScrollView()
    private let contentStack = UIStackView()
    private let preview = TelemetryPreviewSurface(frame: .zero)
    private let statusLabel = UIView.rd_label("", size: 13, weight: .semibold)
    private let lockButton = UIButton(type: .system)
    private let resetButton = UIButton(type: .system)
    private var optionsStack = UIStackView()

    init(vehicleID: UUID) {
        self.vehicleID = vehicleID
        self.layout = TelemetryLayoutStore.shared.layout(for: vehicleID)
        super.init(nibName: nil, bundle: nil)
        title = "仪表布局"
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.shared.background
        navigationItem.largeTitleDisplayMode = .never
        setupScroll()
        buildPreview()
        preview.makeScrollPanWait(scrollView.panGestureRecognizer)
        buildActions()
        buildOptions()
        preview.layout = layout
        preview.readout = currentReadout()
        preview.onPanelMoved = { [weak self] panel, frame in
            guard let self else { return }
            var config = self.layout.config(panel)
            config.frame = frame
            self.layout.set(config, for: panel)
            self.save()
        }
        applyStationaryState(RideRecorder.shared.snapshot.speed < 0.5)
        applyLockState()
        NotificationCenter.default.addObserver(self, selector: #selector(snapshotChanged),
                                               name: .rideSnapshotDidUpdate, object: nil)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(false, animated: animated)
        preview.readout = currentReadout()
        applyStationaryState(RideRecorder.shared.snapshot.speed < 0.5)
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    // MARK: - 构建界面

    private func setupScroll() {
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.alwaysBounceVertical = true
        scrollView.delaysContentTouches = false
        view.addSubview(scrollView)
        NSLayoutConstraint.activate([
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: view.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        contentStack.axis = .vertical
        contentStack.spacing = 16
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(contentStack)
        NSLayoutConstraint.activate([
            contentStack.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor, constant: 16),
            contentStack.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor, constant: -16),
            contentStack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: 16),
            contentStack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -28),
            contentStack.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor, constant: -32)
        ])
    }

    private func buildPreview() {
        let title = UIView.rd_label("模拟车机画面（16:9）", size: 15, weight: .bold)
        let hint = UIView.rd_label("拖动面板移动、拖右下角改大小，松手自动吸附网格；坐标与 CarPlay 输出一致。",
                                   size: 13, weight: .regular, color: Theme.shared.secondaryText)
        hint.numberOfLines = 0
        statusLabel.numberOfLines = 0
        statusLabel.textColor = Theme.shared.secondaryText

        preview.translatesAutoresizingMaskIntoConstraints = false
        preview.layer.cornerRadius = 14
        preview.layer.masksToBounds = true
        preview.accessibilityLabel = "CarPlay 仪表布局预览"

        let card = UIView.rd_card()
        let stack = UIStackView(arrangedSubviews: [title, preview, hint, statusLabel])
        stack.axis = .vertical
        stack.spacing = 10
        preview.heightAnchor.constraint(equalTo: preview.widthAnchor, multiplier: 9.0 / 16.0).isActive = true
        card.rd_fill(with: stack, insets: UIEdgeInsets(top: 16, left: 16, bottom: 16, right: 16))
        contentStack.addArrangedSubview(card)
    }

    private func buildActions() {
        styleAction(lockButton, title: "锁定布局", filled: false)
        styleAction(resetButton, title: "恢复默认布局", filled: false)
        lockButton.addTarget(self, action: #selector(toggleLock), for: .touchUpInside)
        resetButton.addTarget(self, action: #selector(resetLayout), for: .touchUpInside)
        let row = UIStackView(arrangedSubviews: [lockButton, resetButton])
        row.axis = .horizontal
        row.distribution = .fillEqually
        row.spacing = 12
        contentStack.addArrangedSubview(row)
    }

    private func styleAction(_ button: UIButton, title: String, filled: Bool) {
        var configuration = filled ? UIButton.Configuration.filled() : UIButton.Configuration.gray()
        configuration.title = title
        configuration.cornerStyle = .medium
        configuration.baseForegroundColor = Theme.shared.text
        if filled { configuration.baseBackgroundColor = Theme.shared.orange }
        button.configuration = configuration
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
    }

    private func buildOptions() {
        optionsStack.axis = .vertical
        optionsStack.spacing = 12
        contentStack.addArrangedSubview(optionsStack)
        rebuildOptions()
    }

    private func rebuildOptions() {
        optionsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        optionsStack.addArrangedSubview(buildScaleCard())
        for panel in TelemetryPanel.allCases {
            let config = layout.config(panel)
            var rows: [UIView] = [toggleRow("显示\(panel.displayName)模块", isOn: config.visible) { [weak self] on in
                guard let self else { return }
                var config = self.layout.config(panel)
                config.visible = on
                self.layout.set(config, for: panel)
                self.save()
            }]
            for content in TelemetryContent.allCases where content.panel == panel {
                rows.append(toggleRow(content.title, isOn: config.shows(content)) { [weak self] on in
                    guard let self else { return }
                    var config = self.layout.config(panel)
                    config.setShown(on, for: content)
                    self.layout.set(config, for: panel)
                    self.save()
                })
            }
            if panel == .speed {
                let note = UIView.rd_label("挡位由车型仪表提供，未接入时显示“—”。",
                                           size: 12, weight: .regular, color: Theme.shared.secondaryText)
                note.numberOfLines = 0
                rows.append(note)
            }
            optionsStack.addArrangedSubview(sectionCard(title: panel.displayName, rows: rows))
        }
    }

    private static let leanScalePresets: [Double] = [30, 45, 60]
    private static let speedScalePresets: [Double] = [60, 80, 100, 120, 150, 200]

    private func buildScaleCard() -> UIView {
        let units = SettingsStore.shared.unitSystem
        let leanSelected = Self.leanScalePresets.firstIndex(of: layout.leanScale) ?? 1
        let speedSelected = Self.speedScalePresets.enumerated().min {
            abs($0.element - layout.speedFullScaleKPH) < abs($1.element - layout.speedFullScaleKPH)
        }?.offset ?? 3
        let leanRow = menuRow("倾角刻度最大值",
                              options: Self.leanScalePresets.map { "±\(Int($0))°" },
                              selected: leanSelected) { [weak self] index in
            guard let self else { return }
            self.layout.leanScale = Self.leanScalePresets[index]
            self.save()
            DispatchQueue.main.async { self.rebuildOptions() }
        }
        let speedRow = menuRow("进度条满刻度",
                               options: Self.speedScalePresets.map {
                                   "\(units.formattedSpeed($0, digits: 0)) \(units.speedUnit)"
                               },
                               selected: speedSelected) { [weak self] index in
            guard let self else { return }
            self.layout.speedFullScaleKPH = Self.speedScalePresets[index]
            self.save()
            DispatchQueue.main.async { self.rebuildOptions() }
        }
        let note = UIView.rd_label("倾角刻度决定面板下方 ± 标尺；满刻度决定车速条填满时的速度。",
                                   size: 12, weight: .regular, color: Theme.shared.secondaryText)
        note.numberOfLines = 0
        return sectionCard(title: "刻度", rows: [leanRow, speedRow, note])
    }

    private func menuRow(_ title: String, options: [String], selected: Int,
                         onSelect: @escaping (Int) -> Void) -> UIView {
        let label = UIView.rd_label(title, size: 15, weight: .regular)
        label.numberOfLines = 0
        let button = UIButton(type: .system)
        var configuration = UIButton.Configuration.gray()
        configuration.title = options[min(max(0, selected), options.count - 1)]
        configuration.cornerStyle = .small
        configuration.baseForegroundColor = Theme.shared.text
        button.configuration = configuration
        button.showsMenuAsPrimaryAction = true
        button.menu = UIMenu(children: options.enumerated().map { index, text in
            UIAction(title: text, state: index == selected ? .on : .off) { _ in onSelect(index) }
        })
        let row = UIStackView(arrangedSubviews: [label, button])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 12
        label.setContentHuggingPriority(.defaultLow, for: .horizontal)
        button.setContentHuggingPriority(.required, for: .horizontal)
        return row
    }

    private func toggleRow(_ title: String, isOn: Bool, onChange: @escaping (Bool) -> Void) -> UIView {
        let label = UIView.rd_label(title, size: 15, weight: .regular)
        let toggle = UISwitch()
        toggle.isOn = isOn
        toggle.addAction(UIAction { [weak toggle] _ in
            guard let toggle else { return }
            onChange(toggle.isOn)
        }, for: .valueChanged)
        let row = UIStackView(arrangedSubviews: [label, toggle])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 12
        row.distribution = .equalSpacing
        return row
    }

    private func sectionCard(title: String, rows: [UIView]) -> UIView {
        let header = UIView.rd_label(title, size: 13, weight: .bold, color: Theme.shared.secondaryText)
        let stack = UIStackView(arrangedSubviews: [header] + rows)
        stack.axis = .vertical
        stack.spacing = 12
        let card = UIView.rd_card()
        card.rd_fill(with: stack, insets: UIEdgeInsets(top: 14, left: 16, bottom: 14, right: 16))
        return card
    }

    // MARK: - 状态

    private func currentReadout() -> TelemetryReadout {
        LargeReadoutOverlay.current().readout
    }

    @objc private func snapshotChanged() {
        guard view.window != nil else { return }
        applyStationaryState(RideRecorder.shared.snapshot.speed < 0.5)
        preview.readout = currentReadout()
    }

    private func applyStationaryState(_ stationary: Bool) {
        isStationary = stationary
        if !stationary, !isLocked {
            isLocked = true
            applyLockState()
        }
        statusLabel.text = stationary
            ? (isLocked ? "布局已锁定，解锁后可继续拖动和缩放。" : "停车中，可拖动面板或拖右下角调整大小。")
            : "检测到车辆行驶，布局已自动锁定。停车后再解锁。"
        preview.isLocked = isLocked
    }

    @objc private func toggleLock() {
        guard isStationary else { return }
        isLocked.toggle()
        applyLockState()
        applyStationaryState(isStationary)
    }

    private func applyLockState() {
        preview.isLocked = isLocked
        lockButton.configuration?.title = isLocked ? "解锁布局" : "锁定布局"
        lockButton.isEnabled = isStationary
        resetButton.isEnabled = isStationary
    }

    @objc private func resetLayout() {
        guard isStationary else { return }
        let alert = UIAlertController(title: "恢复默认布局？",
                                      message: "四块面板会回到默认位置、全部显示，并恢复全部读数项。",
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "恢复默认", style: .destructive) { [weak self] _ in
            guard let self else { return }
            self.layout = .standard
            TelemetryLayoutStore.shared.reset(for: self.vehicleID)
            self.preview.layout = self.layout
            self.rebuildOptions()
            self.applyStationaryState(self.isStationary)
        })
        present(alert, animated: true)
    }

    private var saveWorkItem: DispatchWorkItem?

    private func save() {
        // 拖动结束时立即保存，开关切换也复用同一路径；合并短时间内的连续改动。
        saveWorkItem?.cancel()
        let layout = self.layout
        let vehicleID = self.vehicleID
        let work = DispatchWorkItem { [weak self] in
            TelemetryLayoutStore.shared.save(layout, for: vehicleID)
            self?.preview.readout = self?.currentReadout()
        }
        saveWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
        preview.layout = layout
    }
}

/// 16:9 预览画布：在归一化坐标与屏幕坐标之间转换，并处理拖拽吸附。
final class TelemetryPreviewSurface: UIView {
    var layout: TelemetryLayout = .standard {
        didSet { setNeedsLayout() }
    }
    var readout: TelemetryReadout? {
        didSet { refreshPanels() }
    }
    var isLocked = false {
        didSet { refreshPanels() }
    }
    var onPanelMoved: ((TelemetryPanel, TelemetryFrame) -> Void)?

    private var panels: [TelemetryPanel: TelemetryPanelPreviewView] = [:]

    /// 让编辑页的滚动手势等待面板手势失败：在面板上拖动或缩放时页面不会跟着滚动。
    func makeScrollPanWait(_ scrollPan: UIPanGestureRecognizer) {
        for view in panels.values {
            for gesture in view.dragGestures {
                scrollPan.require(toFail: gesture)
            }
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = true
        contentMode = .redraw
        backgroundColor = UIColor(red: 0.02, green: 0.04, blue: 0.06, alpha: 1)
        for panel in TelemetryPanel.allCases {
            let view = TelemetryPanelPreviewView(panel: panel)
            view.onMoved = { [weak self] panel, frame in
                self?.onPanelMoved?(panel, frame)
            }
            addSubview(view)
            panels[panel] = view
        }
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 1, bounds.height > 1 else { return }
        for panel in TelemetryPanel.allCases {
            guard let view = panels[panel] else { continue }
            let config = layout.config(panel)
            view.config = config
            view.readout = readout
            view.isLocked = isLocked
            view.isHidden = !config.visible
            view.frame = config.frame.rect(in: bounds.size)
            view.setNeedsDisplay()
        }
    }

    private func refreshPanels() {
        for panel in TelemetryPanel.allCases {
            guard let view = panels[panel] else { continue }
            view.config = layout.config(panel)
            view.readout = readout
            view.isLocked = isLocked
            view.setNeedsDisplay()
        }
    }

    override func draw(_ rect: CGRect) {
        super.draw(rect)
        guard let context = UIGraphicsGetCurrentContext() else { return }
        context.setStrokeColor(UIColor(red: 0.13, green: 0.83, blue: 0.93, alpha: 0.10).cgColor)
        context.setLineWidth(1)
        let step = bounds.width / 16
        guard step > 4 else { return }
        var x = step
        while x < bounds.width {
            context.move(to: CGPoint(x: x, y: 0)); context.addLine(to: CGPoint(x: x, y: bounds.height))
            x += step
        }
        var y = step
        while y < bounds.height {
            context.move(to: CGPoint(x: 0, y: y)); context.addLine(to: CGPoint(x: bounds.width, y: y))
            y += step
        }
        context.strokePath()
    }
}

/// 预览中的单块面板，负责拖动、右下角缩放与松手吸附。
final class TelemetryPanelPreviewView: UIView {
    let panel: TelemetryPanel
    var config = TelemetryPanelConfig.standard(.speed)
    var readout: TelemetryReadout? { didSet { setNeedsDisplay() } }
    var isLocked = false {
        didSet {
            panGesture.isEnabled = !isLocked
            resizeGesture.isEnabled = !isLocked
            resizeHandle.isHidden = isLocked
            setNeedsLayout()
        }
    }
    var onMoved: ((TelemetryPanel, TelemetryFrame) -> Void)?

    private lazy var panGesture = UIPanGestureRecognizer(target: self, action: #selector(handlePan))
    private lazy var resizeGesture = UIPanGestureRecognizer(target: self, action: #selector(handleResize))
    /// 编辑页用来让滚动手势等待这些手势失败。
    var dragGestures: [UIGestureRecognizer] { [resizeGesture, panGesture] }
    private let resizeHandle = UIView()
    private var startOrigin: CGPoint = .zero
    private var startSize: CGSize = .zero

    /// 右下角热区，比视觉方块大得多，手不用精准对准小方块。
    private var handleHitSize: CGFloat {
        let side = min(bounds.width, bounds.height)
        return max(30, min(48, side * 0.45))
    }

    init(panel: TelemetryPanel) {
        self.panel = panel
        super.init(frame: .zero)
        backgroundColor = .clear
        isOpaque = false
        contentMode = .redraw
        isAccessibilityElement = true
        accessibilityLabel = panel.displayName
        // 不设置 delegate：UIKit 会回调 UIView.gestureRecognizerShouldBegin(_:)，
        // 由下面的 override 决定移动还是缩放，避免与代理方法签名冲突。
        addGestureRecognizer(panGesture)
        addGestureRecognizer(resizeGesture)
        resizeHandle.backgroundColor = UIColor.white.withAlphaComponent(0.22)
        resizeHandle.layer.cornerRadius = 6
        resizeHandle.layer.borderWidth = 1
        resizeHandle.layer.borderColor = UIColor.white.withAlphaComponent(0.45).cgColor
        resizeHandle.isUserInteractionEnabled = false
        addSubview(resizeHandle)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let side = max(18, min(30, min(bounds.width, bounds.height) * 0.30))
        resizeHandle.frame = CGRect(x: max(0, bounds.width - side - 5),
                                    y: max(0, bounds.height - side - 5),
                                    width: side, height: side)
        resizeHandle.isHidden = isLocked
    }

    /// 右下角热区内只缩放，其他区域只移动，两个手势不会同时生效。
    override func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        guard !isLocked, let parent = superview, parent.bounds.width > 1 else { return false }
        let point = gesture.location(in: self)
        let inCorner = point.x >= bounds.width - handleHitSize && point.y >= bounds.height - handleHitSize
        if gesture === resizeGesture { return inCorner }
        if gesture === panGesture { return !inCorner }
        return true
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext(), let readout else { return }
        TelemetryPanelRenderer.draw(panel: panel, config: config, readout: readout,
                                    in: bounds, context: context)
    }

    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
        guard !isLocked, let parent = superview, parent.bounds.width > 1 else { return }
        switch gesture.state {
        case .began:
            startOrigin = frame.origin
        case .changed:
            let translation = gesture.translation(in: parent)
            var origin = CGPoint(x: startOrigin.x + translation.x, y: startOrigin.y + translation.y)
            origin.x = max(0, min(parent.bounds.width - frame.width, origin.x))
            origin.y = max(0, min(parent.bounds.height - frame.height, origin.y))
            frame.origin = origin
        case .ended, .cancelled:
            var normalized = TelemetryFrame(x: Double(frame.minX / parent.bounds.width),
                                            y: Double(frame.minY / parent.bounds.height),
                                            w: Double(frame.width / parent.bounds.width),
                                            h: Double(frame.height / parent.bounds.height))
            normalized = normalized.snappedAndClamped()
            config.frame = normalized
            frame = normalized.rect(in: parent.bounds.size)
            onMoved?(panel, normalized)
            setNeedsDisplay()
        default:
            break
        }
    }

    @objc private func handleResize(_ gesture: UIPanGestureRecognizer) {
        guard !isLocked, let parent = superview, parent.bounds.width > 1 else { return }
        switch gesture.state {
        case .began:
            startSize = frame.size
        case .changed:
            let translation = gesture.translation(in: parent)
            let minWidth = parent.bounds.width * 0.12
            let minHeight = parent.bounds.height * 0.12
            let width = max(minWidth, min(parent.bounds.width - frame.minX, startSize.width + translation.x))
            let height = max(minHeight, min(parent.bounds.height - frame.minY, startSize.height + translation.y))
            frame.size = CGSize(width: width, height: height)
            setNeedsLayout()
            setNeedsDisplay()
        case .ended, .cancelled:
            let normalized = TelemetryFrame(x: Double(frame.minX / parent.bounds.width),
                                            y: Double(frame.minY / parent.bounds.height),
                                            w: Double(frame.width / parent.bounds.width),
                                            h: Double(frame.height / parent.bounds.height)).snappedAndClamped()
            config.frame = normalized
            frame = normalized.rect(in: parent.bounds.size)
            onMoved?(panel, normalized)
            setNeedsDisplay()
        default:
            break
        }
    }
}
