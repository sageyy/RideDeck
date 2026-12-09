import UIKit

/// Uses the selected vehicle's actual projection canvas and normalized output coordinates.
final class TelemetryLayoutViewController: UIViewController, UIScrollViewDelegate {

    private let output: VehicleOutputSettings
    private var vehicleID: UUID { output.vehicleID }
    private var layout: TelemetryLayout
    private var isLocked = false

    private let scrollView = UIScrollView()
    private let contentStack = UIStackView()
    private let preview = TelemetryPreviewSurface(frame: .zero)
    private let previewTitle = UIView.rd_label("", size: 15, weight: .bold)
    private var previewAspect: NSLayoutConstraint?
    private var previewPixels = CGSize.zero
    private var pageVisible = false
    private var inForeground = true
    private var refreshGate = TelemetryPreviewRefreshGate()
    private let statusLabel = UIView.rd_label("", size: 13, weight: .semibold)
    private let lockButton = UIButton(type: .system)
    private let resetButton = UIButton(type: .system)
    private var optionsStack = UIStackView()

    init(output: VehicleOutputSettings) {
        self.output = output
        self.layout = TelemetryLayoutStore.shared.layout(for: output.vehicleID)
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
        preview.onSelection = { [weak self] in self?.applyLockState() }
        preview.onEditingChanged = { [weak self] editing in
            guard let self else { return }
            self.refreshGate.isEditing = editing
            if !editing { self.refreshReadout(force: true) }
        }
        preview.onPanelMoved = { [weak self] panel, frame in
            guard let self else { return }
            var config = self.layout.config(panel)
            config.frame = frame
            self.layout.set(config, for: panel)
            self.save()
        }
        updateBackdrop(attachLive: false)
        applyLockState()
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(snapshotChanged), name: .rideSnapshotDidUpdate, object: nil)
        center.addObserver(self, selector: #selector(projectionChanged), name: .carPlayStatusChanged, object: nil)
        center.addObserver(self, selector: #selector(willResignActive), name: UIApplication.willResignActiveNotification, object: nil)
        center.addObserver(self, selector: #selector(didBecomeActive), name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(false, animated: animated)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        pageVisible = true
        inForeground = UIApplication.shared.applicationState == .active
        updatePreviewVisibility(force: true)
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        pageVisible = false
        updatePreviewVisibility()
        if let pending = saveWorkItem {
            pending.cancel(); saveWorkItem = nil
            TelemetryLayoutStore.shared.save(layout, for: vehicleID)
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        scrollView.rd_reserveDock(in: self)
        updatePreviewVisibility()
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) { updatePreviewVisibility() }

    deinit { NotificationCenter.default.removeObserver(self) }

    // MARK: - 构建界面

    private func setupScroll() {
        scrollView.contentInsetAdjustmentBehavior = .always
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.alwaysBounceVertical = true
        scrollView.delaysContentTouches = false
        scrollView.delegate = self
        view.addSubview(scrollView)
        NSLayoutConstraint.activate([
            scrollView.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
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
        previewTitle.numberOfLines = 0
        let hint = UIView.rd_label("点击或拖动面板；拖右下角箭头缩放，松手吸附。打开 CarPlay 地图可预览实际画面；使用示例地图时，未标定的 G 值仅作演示。",
                                   size: 13, weight: .regular, color: Theme.shared.secondaryText)
        hint.numberOfLines = 0
        statusLabel.numberOfLines = 0
        statusLabel.textColor = Theme.shared.secondaryText

        let previewHost = UIView()
        previewHost.addSubview(preview)
        preview.translatesAutoresizingMaskIntoConstraints = false
        preview.layer.cornerRadius = GlassDesign.badgeRadius
        preview.layer.masksToBounds = true
        preview.accessibilityLabel = "CarPlay 仪表布局预览"
        let card = UIView.rd_card()
        let stack = UIStackView(arrangedSubviews: [previewTitle, previewHost, hint, statusLabel])
        stack.axis = .vertical
        stack.spacing = 10
        card.rd_fill(with: stack, insets: UIEdgeInsets(top: 16, left: 16, bottom: 16, right: 16))
        contentStack.addArrangedSubview(card)

        let fullWidth = preview.widthAnchor.constraint(equalTo: previewHost.widthAnchor)
        fullWidth.priority = .defaultHigh
        NSLayoutConstraint.activate([
            fullWidth,
            preview.widthAnchor.constraint(lessThanOrEqualTo: previewHost.widthAnchor),
            preview.heightAnchor.constraint(lessThanOrEqualTo: view.safeAreaLayoutGuide.heightAnchor, multiplier: 0.72),
            preview.heightAnchor.constraint(lessThanOrEqualToConstant: 480),
            preview.centerXAnchor.constraint(equalTo: previewHost.centerXAnchor),
            preview.topAnchor.constraint(equalTo: previewHost.topAnchor),
            preview.bottomAnchor.constraint(equalTo: previewHost.bottomAnchor)
        ])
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
        var configuration = UIButton.Configuration.plain()
        configuration.title = title
        configuration.titleLineBreakMode = .byWordWrapping
        button.configuration = configuration
        button.rd_style(filled ? .primary : .secondary)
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
            if panel == .gravity { rows.append(gravityFillRow(percent: config.gravityFill)) }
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
        var configuration = UIButton.Configuration.plain()
        configuration.title = options[min(max(0, selected), options.count - 1)]
        configuration.titleLineBreakMode = .byWordWrapping
        button.configuration = configuration
        button.rd_style(.secondary)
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
        label.numberOfLines = 0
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

    private func updatePreviewVisibility(force: Bool = false) {
        let onScreen = pageVisible && preview.window != nil && !preview.bounds.isEmpty
            && scrollView.bounds.intersects(preview.convert(preview.bounds, to: scrollView))
        let visible = onScreen && inForeground
        let changed = visible != refreshGate.isVisible
        refreshGate.isVisible = visible
        preview.mayRasterize = visible
        if visible {
            if changed || force {
                updateBackdrop(attachLive: true)
                refreshReadout(force: true)
            }
        } else if !onScreen {
            _ = preview.showLive(nil)
        }
    }

    private func updateBackdrop(attachLive: Bool) {
        let source = CarPlayService.shared.layoutPreview(for: output)
        guard source.size.width > 0, source.size.height > 0 else { return }
        if source.size != previewPixels {
            previewPixels = source.size
            previewAspect?.isActive = false
            let aspect = preview.heightAnchor.constraint(equalTo: preview.widthAnchor, multiplier: source.size.height / source.size.width)
            aspect.isActive = true
            previewAspect = aspect
        }
        preview.configureVideo(canvas: source.size, sourceSize: source.sourceSize,
                               insets: source.videoInsets, rightHandDrive: source.rightHandDrive)
        let live = preview.showLive(attachLive ? source.liveView : nil)
        let title = "\(live ? "实时 CarPlay" : "CarPlay 地图示例") · \(Int(source.size.width)) × \(Int(source.size.height))"
        if previewTitle.text != title { previewTitle.text = title }
    }

    private func refreshReadout(force: Bool = false) {
        guard refreshGate.allow(at: ProcessInfo.processInfo.systemUptime, force: force) else { return }
        preview.updateReadout(LargeReadoutOverlay.liveReadout(layout: layout))
    }

    @objc private func snapshotChanged() { refreshReadout() }
    @objc private func projectionChanged() { if refreshGate.isVisible { updatePreviewVisibility(force: true) } }
    @objc private func willResignActive() { inForeground = false; updatePreviewVisibility() }
    @objc private func didBecomeActive() { inForeground = true; updatePreviewVisibility(force: true) }

    @objc private func toggleLock() {
        isLocked.toggle()
        applyLockState()
    }

    private func applyLockState() {
        preview.isLocked = isLocked
        lockButton.configuration?.title = isLocked ? "解锁布局" : "锁定布局"
        let selected = preview.selectedPanel.map { "已选中：\($0.displayName)" }
        statusLabel.text = isLocked ? "布局已锁定" : (selected ?? "未选择面板")
        statusLabel.textColor = !isLocked && selected != nil ? Theme.shared.orange : Theme.shared.secondaryText
    }

    @objc private func resetLayout() {
        let alert = UIAlertController(title: "恢复默认布局？",
                                      message: "四块面板会回到默认位置、全部显示，并恢复全部读数项。",
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "恢复默认", style: .destructive) { [weak self] _ in
            guard let self else { return }
            self.saveWorkItem?.cancel(); self.saveWorkItem = nil
            self.layout = .standard
            self.preview.clearSelection()
            TelemetryLayoutStore.shared.reset(for: self.vehicleID)
            self.preview.layout = self.layout
            self.rebuildOptions()
            self.applyLockState()
            self.refreshReadout(force: true)
        })
        present(alert, animated: true)
    }

    private var saveWorkItem: DispatchWorkItem?

    private func save() {
        preview.layout = layout
        refreshReadout(force: true)
        // Commit once on release; the stored layout and live output are untouched while dragging.
        saveWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.saveWorkItem = nil
            TelemetryLayoutStore.shared.save(self.layout, for: self.vehicleID)
        }
        saveWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
    }

    private func gravityFillRow(percent: Int) -> UIView {
        let title = UIView.rd_label("圆内底色", size: 15, weight: .regular)
        let value = UIView.rd_label("\(percent)%", size: 14, weight: .semibold, color: Theme.shared.secondaryText)
        let header = UIStackView(arrangedSubviews: [title, UIView(), value])
        let slider = UISlider()
        slider.minimumValue = 0; slider.maximumValue = 100
        slider.value = Float(percent)
        slider.accessibilityLabel = "G 值圆内底色"
        slider.accessibilityValue = value.text
        slider.addAction(UIAction { [weak self, weak slider, weak value] _ in
            guard let self, let slider else { return }
            let percent = Int(slider.value.rounded())
            value?.text = "\(percent)%"
            slider.accessibilityValue = value?.text
            var config = self.layout.config(.gravity)
            guard config.gravityFill != percent else { return }
            config.gravityFillPercent = percent == 100 ? nil : percent
            self.layout.set(config, for: .gravity)
            self.preview.layout = self.layout
            if !slider.isTracking { self.save() }
        }, for: .valueChanged)
        slider.addAction(UIAction { [weak self] _ in self?.save() }, for: [.touchUpInside, .touchUpOutside, .touchCancel])
        let note = UIView.rd_label("0% 透出地图，100% 覆盖圆内地图；不影响圆环、读数和圆点。",
                                   size: 12, weight: .regular, color: Theme.shared.secondaryText)
        note.numberOfLines = 0
        let row = UIStackView(arrangedSubviews: [header, slider, note])
        row.axis = .vertical; row.spacing = 4
        return row
    }
}

/// Owns the preview only while on screen. The native display layer is borrowed, not decoded again.
private final class TelemetryPreviewSurface: UIView {
    var layout: TelemetryLayout = .standard {
        didSet {
            guard oldValue != layout else { return }
            if let selectedPanel, !layout.config(selectedPanel).visible { select(nil) }
            setNeedsLayout()
        }
    }
    var isLocked = false {
        didSet {
            guard oldValue != isLocked else { return }
            for panel in panels.values { panel.isLocked = isLocked }
        }
    }
    var mayRasterize = false {
        didSet {
            guard oldValue != mayRasterize else { return }
            for panel in panels.values { panel.mayRasterize = mayRasterize }
        }
    }
    private(set) var selectedPanel: TelemetryPanel?
    var onSelection: (() -> Void)?
    var onEditingChanged: ((Bool) -> Void)?
    var onPanelMoved: ((TelemetryPanel, TelemetryFrame) -> Void)?

    private let background = UIView()
    private let map = TelemetryMapBackdrop(frame: .zero)
    private let videoMount = UIView()
    private weak var mountedVideo: UIView?
    private var videoInsets = UIEdgeInsets.zero
    private var videoCanvas = CGSize.zero
    private var sourceSize = CGSize.zero
    private var panels: [TelemetryPanel: TelemetryPanelPreviewView] = [:]

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        background.addSubview(map)
        background.addSubview(videoMount)
        videoMount.isUserInteractionEnabled = false
        videoMount.isHidden = true
        background.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(clearSelection)))
        addSubview(background)
        for panel in TelemetryPanel.renderingOrder {
            let view = TelemetryPanelPreviewView(panel: panel)
            view.onSelect = { [weak self] in self?.select(panel) }
            view.onEditingChanged = { [weak self] editing in self?.onEditingChanged?(editing) }
            view.onMoved = { [weak self] frame in self?.onPanelMoved?(panel, frame) }
            addSubview(view)
            panels[panel] = view
        }
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func configureVideo(canvas: CGSize, sourceSize: CGSize, insets: UIEdgeInsets, rightHandDrive: Bool) {
        if videoCanvas != canvas || self.sourceSize != sourceSize || videoInsets != insets {
            videoCanvas = canvas
            self.sourceSize = sourceSize
            videoInsets = insets
            setNeedsLayout()
        }
        map.rightHandDrive = rightHandDrive
    }

    func showLive(_ view: UIView?) -> Bool {
        if let current = mountedVideo, current !== view, current.superview === videoMount { current.removeFromSuperview() }
        // Do not take the surface away from a still-visible HUD/home/standalone display.
        if let view, view.superview !== videoMount, view.superview?.window == nil { videoMount.rd_fill(with: view) }
        mountedVideo = view?.superview === videoMount ? view : nil
        let live = mountedVideo != nil
        if map.isHidden != live {
            map.isHidden = live
            videoMount.isHidden = !live
            for panel in panels.values { panel.usesExample = !live }
        }
        return live
    }

    func makeScrollPanWait(_ scrollPan: UIPanGestureRecognizer) {
        for view in panels.values { scrollPan.require(toFail: view.editGesture) }
    }

    func updateReadout(_ readout: TelemetryReadout) {
        for (panel, view) in panels where layout.config(panel).visible { view.updateReadout(readout) }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 1, bounds.height > 1 else { return }
        background.frame = bounds
        let scale = videoCanvas.height > 0 ? bounds.height / videoCanvas.height : 1
        let clip = bounds.inset(by: UIEdgeInsets(top: videoInsets.top * scale, left: videoInsets.left * scale,
                                                 bottom: videoInsets.bottom * scale, right: videoInsets.right * scale))
        map.frame = DashboardMapLayout.aspectFit(sourceSize, in: clip)
        videoMount.frame = clip
        for (panel, view) in panels {
            let config = layout.config(panel)
            view.apply(config, frame: panel.rect(for: config.frame, in: bounds.size))
        }
    }

    private func select(_ panel: TelemetryPanel?) {
        guard selectedPanel != panel else { return }
        selectedPanel = panel
        for (key, view) in panels { view.isChosen = key == panel }
        for key in TelemetryPanel.renderingOrder where key != panel {
            if let view = panels[key] { bringSubviewToFront(view) }
        }
        if let panel, let view = panels[panel] { bringSubviewToFront(view) }
        onSelection?()
    }

    @objc func clearSelection() { select(nil) }
}

private final class TelemetryPanelPreviewView: UIView {
    private struct Drag {
        let rect: CGRect
        let canvas: CGSize
        let resizing: Bool
    }

    let panel: TelemetryPanel
    private var config: TelemetryPanelConfig
    private var readout: TelemetryReadout?
    private var drag: Drag?
    private let artwork = CALayer()
    private let marker = CALayer()
    private var markerPosition: CGPoint?
    private var drawingKey: String?
    private var drawingSize = CGSize.zero
    private let outline = UIView()
    private let handle = UIImageView(image: UIImage(systemName: "arrow.up.left.and.arrow.down.right"))
    var mayRasterize = false {
        didSet { if oldValue && !mayRasterize { marker.removeAllAnimations() } }
    }
    var usesExample = true {
        didSet { if oldValue != usesExample { setNeedsLayout() } }
    }
    var isLocked = false {
        didSet {
            guard oldValue != isLocked else { return }
            editGesture.isEnabled = !isLocked
            updateSelection()
        }
    }
    var isChosen = false {
        didSet { if oldValue != isChosen { updateSelection() } }
    }
    var onSelect: (() -> Void)?
    var onMoved: ((TelemetryFrame) -> Void)?
    var onEditingChanged: ((Bool) -> Void)?
    private(set) lazy var editGesture = UIPanGestureRecognizer(target: self, action: #selector(handleDrag))

    init(panel: TelemetryPanel) {
        self.panel = panel
        self.config = .standard(panel)
        super.init(frame: .zero)
        isAccessibilityElement = true
        accessibilityLabel = panel.displayName
        backgroundColor = .clear
        isOpaque = false
        artwork.contentsGravity = .resize
        layer.addSublayer(artwork)
        if panel == .gravity {
            marker.contents = TelemetryPanelRenderer.gravityMarkerImage
            marker.isHidden = true
            layer.addSublayer(marker)
        }
        outline.layer.borderColor = UIColor.systemOrange.cgColor
        outline.layer.borderWidth = 2
        outline.layer.cornerRadius = GlassDesign.badgeRadius
        outline.isUserInteractionEnabled = false
        addSubview(outline)
        handle.backgroundColor = Theme.color(GlassDesign.Focus.palette.lean)
        handle.tintColor = .black
        handle.contentMode = .center
        handle.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 11, weight: .bold)
        handle.layer.cornerRadius = GlassDesign.badgeRadius
        handle.isUserInteractionEnabled = false
        addSubview(handle)
        editGesture.maximumNumberOfTouches = 1
        addGestureRecognizer(editGesture)
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap))
        tap.require(toFail: editGesture)
        addGestureRecognizer(tap)
        updateSelection()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func apply(_ config: TelemetryPanelConfig, frame: CGRect) {
        if drag != nil { return }
        let changed = self.config != config
        self.config = config
        isHidden = !config.visible
        if self.frame != frame { self.frame = frame }
        if changed { setNeedsLayout() }
        if isHidden {
            artwork.contents = nil; drawingKey = nil
            marker.removeAllAnimations(); marker.isHidden = true; markerPosition = nil
        }
    }

    func updateReadout(_ readout: TelemetryReadout) {
        self.readout = readout
        refreshArtwork(animate: true)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard !bounds.isEmpty else { return }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        artwork.frame = bounds
        CATransaction.commit()
        outline.frame = bounds.insetBy(dx: 1, dy: 1)
        let side = min(25, max(15, min(bounds.width, bounds.height) * 0.42))
        handle.frame = CGRect(x: bounds.maxX - side, y: bounds.maxY - side, width: side, height: side)
        if drag == nil { refreshArtwork(animate: false) }
        else if panel == .gravity { placeMarker(markerPosition, animate: false) }
    }

    private func updateSelection() {
        outline.isHidden = !isChosen
        handle.isHidden = !isChosen || isLocked
        accessibilityTraits = isChosen ? [.button, .selected] : .button
    }

    private func refreshArtwork(animate: Bool) {
        guard mayRasterize, !isHidden, drag == nil, let readout, bounds.width > 6, bounds.height > 6 else { return }
        let gravity = panel == .gravity ? readout.gravityDial(config, exampleIfMissing: usesExample) : nil
        let key = readout.previewKey(for: panel, config: config, gravity: gravity)
            + "|\(config.hiddenContents.joined(separator: ","))|\(config.gravityFill)"
        if drawingKey != key || drawingSize != bounds.size {
            let format = UIGraphicsImageRendererFormat()
            format.scale = min(2, max(1, traitCollection.displayScale), sqrt(480_000 / (bounds.width * bounds.height)))
            format.opaque = false
            format.preferredRange = .standard
            artwork.contentsScale = format.scale
            artwork.contents = UIGraphicsImageRenderer(size: bounds.size, format: format).image { output in
                TelemetryPanelRenderer.draw(panel: panel, config: config, readout: readout,
                                            in: bounds, context: output.cgContext, gravity: gravity)
            }.cgImage
            drawingKey = key; drawingSize = bounds.size
        }
        if panel == .gravity { placeMarker(gravity?.position, animate: animate) }
    }

    private func placeMarker(_ point: CGPoint?, animate: Bool) {
        guard let point else { markerPosition = nil; marker.removeAllAnimations(); marker.isHidden = true; return }
        markerPosition = point
        let rect = GravityDialReading.markerRect(at: point, in: bounds)
        let target = CGPoint(x: rect.midX, y: rect.midY)
        let before = marker.presentation()?.position ?? marker.position
        let wantsMotion = animate && !marker.isHidden && !UIAccessibility.isReduceMotionEnabled
            && marker.bounds.size == rect.size && marker.position != target
        CATransaction.begin(); CATransaction.setDisableActions(true)
        marker.isHidden = false
        marker.bounds = CGRect(origin: .zero, size: rect.size)
        marker.position = target
        CATransaction.commit()
        if wantsMotion {
            let animation = CABasicAnimation(keyPath: "position")
            animation.fromValue = NSValue(cgPoint: before)
            animation.toValue = NSValue(cgPoint: target)
            animation.duration = GravityDialReading.duration
            animation.timingFunction = CAMediaTimingFunction(name: .linear)
            marker.add(animation, forKey: "g-motion")
        } else if !animate { marker.removeAnimation(forKey: "g-motion") }
    }

    @objc private func handleTap() { onSelect?() }
    override func accessibilityActivate() -> Bool { onSelect?(); return true }

    @objc private func handleDrag(_ gesture: UIPanGestureRecognizer) {
        guard let parent = superview, parent.bounds.width > 1, parent.bounds.height > 1 else { return }
        switch gesture.state {
        case .began:
            let location = gesture.location(in: self), delta = gesture.translation(in: parent)
            let start = CGPoint(x: location.x - delta.x, y: location.y - delta.y)
            let hitSize = min(46, max(22, min(bounds.width, bounds.height) * 0.55))
            let resize = isChosen && start.x >= bounds.maxX - hitSize && start.y >= bounds.maxY - hitSize
            drag = Drag(rect: frame, canvas: parent.bounds.size, resizing: resize)
            onSelect?(); onEditingChanged?(true)
        case .changed, .ended:
            guard let drag else { return }
            if drag.canvas != parent.bounds.size { cancelDrag(drag); return }
            let delta = gesture.translation(in: parent)
            if drag.resizing {
                frame = panel.resized(drag.rect, by: delta, in: drag.canvas)
            } else {
                let x = min(max(0, drag.rect.minX + delta.x), drag.canvas.width - drag.rect.width)
                let y = min(max(0, drag.rect.minY + delta.y), drag.canvas.height - drag.rect.height)
                frame.origin = CGPoint(x: x, y: y)
            }
            if gesture.state == .ended {
                let selected = panel.committedFrame(frame, in: drag.canvas, resizing: drag.resizing)
                self.drag = nil
                frame = panel.rect(for: selected, in: drag.canvas)
                if selected != config.frame { onMoved?(selected) }
                setNeedsLayout()
                onEditingChanged?(false)
            }
        case .cancelled, .failed:
            if let drag { cancelDrag(drag) }
        default: break
        }
    }

    private func cancelDrag(_ drag: Drag) {
        self.drag = nil
        let canvas = superview?.bounds.size ?? drag.canvas
        frame = panel.rect(for: config.frame, in: canvas)
        onEditingChanged?(false)
    }
}
