import UIKit
import MapKit

/// 沉浸式骑行 HUD：全屏黑底 + 地图/CarPlay 双层 + 实时悬浮数据 + 常驻控制球。
/// 由主页中央骑行键以 fullScreen present 进入；底栏自然被盖住。
final class RideHUDViewController: UIViewController, MKMapViewDelegate {

    // MARK: - 两个显示层

    private let mapLayer = UIView()
    private let mapView = MKMapView()
    private let offlineTrace = RideTraceView()
    private let mapModeButton = UIButton(type: .system)
    private let offlineHint = UIView.rd_label("离线轨迹 · 非导航", size: 12, weight: .semibold, color: .white)
    private var isOffline = false
    private var choseMapMode = false
    private var isHUDVisible = false
    private var inForeground = true
    private var mapPresentation = RideMapPresentation.hidden
    private let toastSurface = UIView.rd_card(radius: GlassDesign.controlRadius, role: .live)
    private let markerToast = UIView.rd_label("", size: 14, weight: .semibold, color: .white)
    private var markerToastWork: DispatchWorkItem?
    private let carPlayLayer = UIView()
    private let carPlayStatus = UIView.rd_label("正在连接 CarPlay…", size: 15, weight: .semibold, color: .white)
    private var isShowingCarPlay = false

    // MARK: - 顶部状态

    private let closeControl = RDSymbolControl(symbol: "chevron.backward", label: "退出骑行", role: .live,
                                               radius: GlassDesign.minimumTarget / 2,
                                               foreground: Theme.color(GlassDesign.Focus.palette.text),
                                               pointSize: GlassDesign.readout)
    private let statusDot = UIView()
    private let statusLabel = UIView.rd_label("骑行专注模式", size: 13, weight: .bold)
    private let statusStack = UIStackView()

    // MARK: - HUD 玻璃胶囊

    private let speedValueLabel = UIView.rd_label("0", size: 28, weight: .heavy)
    private let speedUnitLabel = UIView.rd_label("km/h", size: 12, weight: .semibold)
    private let leanValueLabel = UIView.rd_label("0", size: 28, weight: .heavy)
    private let leanUnitLabel = UIView.rd_label("°", size: 12, weight: .semibold)
    private let gValueLabel = UIView.rd_label("0.00", size: 28, weight: .heavy)
    private let gUnitLabel = UIView.rd_label("g", size: 12, weight: .semibold)
    private let altitudeValueLabel = UIView.rd_label("0", size: 28, weight: .heavy)
    private let altitudeUnitLabel = UIView.rd_label("m", size: 12, weight: .semibold)

    private let topPillStack = RDAdaptiveGrid()
    private let mapSwitchControl = RDSymbolControl(symbol: "airplayvideo", label: "切换地图与 CarPlay", role: .live,
                                                   radius: GlassDesign.insetRadius, foreground: .white,
                                                   pointSize: GlassDesign.readout)
    private var altitudePill = UIView()

    // MARK: - 悬浮球 + 迷你控制条

    private let dock = UIStackView()
    private let dockViewport = UIScrollView()
    private let timerLabel = UIView.rd_label("00:00", size: 15, weight: .heavy)
    private var pauseButton = UIButton(type: .custom)
    private var layerDockButton = UIButton(type: .custom)
    private var pipButton = UIButton(type: .custom)
    private var finishButton = UIButton(type: .custom)
    private let menuControl = RDSymbolControl(symbol: "slider.horizontal.3", label: "骑行控制", role: .action,
                                              radius: GlassDesign.Focus.menuSize / 2, foreground: .white,
                                              pointSize: GlassDesign.readout)
    private var isDockExpanded = false

    private var currentTrackSegment: [CLLocationCoordinate2D] = []
    private var currentTrackOverlay: MKPolyline?
    private var lastPlottedPoint: TrackPoint?
    private let trackSegmentLimit = 64
    private var placedMapCamera = false
    private var calibrationView: LeanCalibrationView?
    private var smartCalibrationID: UUID?
    private var calibrationPhoneActive = false
    private var pendingLeanReference: (reference: LeanReference, vehicleID: UUID)?
    private var calibrationCompletion: DispatchWorkItem?

    override var prefersStatusBarHidden: Bool { true }

    // MARK: - 生命周期

    init() {
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        setupMapLayer()
        setupCarPlayLayer()
        setupTopControls()
        setupDock()
        markerToast.textAlignment = .center
        markerToast.textColor = Theme.color(GlassDesign.Focus.palette.text)
        markerToast.numberOfLines = 0
        toastSurface.isHidden = true
        toastSurface.isUserInteractionEnabled = false
        toastSurface.rd_fill(with: markerToast, insets: .init(top: GlassDesign.small, left: GlassDesign.inset,
                                                                bottom: GlassDesign.small, right: GlassDesign.inset))
        view.addSubview(toastSurface)
        toastSurface.translatesAutoresizingMaskIntoConstraints = false
        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            toastSurface.centerXAnchor.constraint(equalTo: safe.centerXAnchor),
            toastSurface.centerYAnchor.constraint(equalTo: safe.centerYAnchor),
            toastSurface.widthAnchor.constraint(lessThanOrEqualTo: safe.widthAnchor, constant: -2 * GlassDesign.inset)
        ])

        // 明确 z 顺序：CarPlay 画面只盖地图，HUD/控制球永远在其之上。
        [closeControl, statusStack, topPillStack, altitudePill, dockViewport, menuControl].forEach {
            view.bringSubviewToFront($0)
        }

        registerNotifications()
        applyTheme()

        // 进入 HUD：已在记录中就续用当前会话，否则先选择手机安装方向。
        refresh(with: RideRecorder.shared.snapshot)
        refreshState()
        refreshLayerButton()
        NotificationCenter.default.addObserver(self, selector: #selector(updateStatusMotion),
                                               name: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil)

        if !RideRecorder.shared.snapshot.isRecording { showMountSelection() }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let safe = view.safeAreaLayoutGuide.layoutFrame
        let large = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        let columns = safe.width >= (large ? 660 : 370) ? 4 : 2
        topPillStack.setColumns(columns)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        isHUDVisible = true
        calibrationPhoneActive = UIApplication.shared.applicationState == .active
        calibrationView?.setStatusAnimationsEnabled(calibrationPhoneActive)
        updateStatusMotion()
        inForeground = UIApplication.shared.applicationState != .background
        if inForeground {
            refreshState()
            refreshLayerButton()
            refreshCarPlayLayer()
        }
        updateMapPresentation()
        refresh(with: RideRecorder.shared.snapshot)
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        isHUDVisible = false
        calibrationPhoneActive = false
        abandonSmartCalibration(returnToMounts: true)
        updateMapPresentation()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        calibrationCompletion?.cancel()
        if let smartCalibrationID { TelemetryService.shared.cancelLeanCalibration(id: smartCalibrationID) }
    }

    // MARK: - 起骑校准

    private func showMountSelection() {
        let overlay = LeanCalibrationView()
        view.addSubview(overlay)
        overlay.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            overlay.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            overlay.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            overlay.topAnchor.constraint(equalTo: view.topAnchor),
            overlay.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        overlay.alpha = 0
        UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.25) { overlay.alpha = 1 }
        let vehicleID = VehicleStore.shared.selectedVehicle.id
        calibrationView = overlay

        overlay.onSkip = { [weak self, weak overlay] preset, fromSmart in
            guard let self, let overlay else { return }
            self.finishCalibration(overlay, vehicleID: vehicleID, using: .preset(preset),
                                   remember: fromSmart ? nil : preset)
        }
        overlay.onUsePreset = { [weak self, weak overlay] preset in
            guard let self, let overlay else { return }
            self.finishCalibration(overlay, vehicleID: vehicleID, using: .preset(preset), remember: preset)
        }
        overlay.onSmartCalibration = { [weak self, weak overlay] in
            guard let self, let overlay, self.calibrationPresentation(for: overlay) == .phone,
                  !RideRecorder.shared.snapshot.isRecording, self.smartCalibrationID == nil else { return }
            self.startSmartCalibration(overlay, vehicleID: vehicleID)
        }
        overlay.onBackToMounts = { [weak self] in self?.abandonSmartCalibration() }
        overlay.showMounts(selected: LeanMountPreferences().mount(for: vehicleID))
    }

    private func calibrationPresentation(for overlay: LeanCalibrationView) -> LeanCalibrationPresentation {
        let open = calibrationView === overlay && isHUDVisible
        let phoneActive = calibrationPhoneActive && overlay.window != nil && UIApplication.shared.applicationState == .active
        return LeanCalibrationPresentation(isOpen: open, phoneActive: phoneActive,
                                           projectionAvailable: open && !phoneActive && CarPlayService.shared.canGuideLeanCalibration)
    }

    private func reconcileBackgroundCalibration() {
        guard !inForeground, smartCalibrationID != nil else { return }
        if CarPlayService.shared.canGuideLeanCalibration {
            startPendingCalibratedRide()
        } else {
            abandonSmartCalibration(returnToMounts: true)
        }
    }

    private func resumePhoneCalibration() {
        guard let overlay = calibrationView else { return }
        if smartCalibrationID != nil, let status = TelemetryService.shared.calibrationStatus {
            overlay.render(status)
        }
        overlay.setStatusAnimationsEnabled(true)
        startPendingCalibratedRide()
    }

    private func startSmartCalibration(_ overlay: LeanCalibrationView, vehicleID: UUID) {
        let id = UUID()
        smartCalibrationID = id
        TelemetryService.shared.beginLeanCalibration(id: id) { [weak self, weak overlay] update in
            guard let self, let overlay, self.smartCalibrationID == id,
                  self.calibrationView === overlay, self.isHUDVisible else { return }
            // The receiver listens to the same status directly; don't redraw a
            // hidden phone or drop the completed transform just because it locks.
            if self.calibrationPresentation(for: overlay) == .phone { overlay.render(update.status) }
            guard let reference = update.reference else { return }
            self.pendingLeanReference = (reference, vehicleID)
            // Leave time for the instrument's straighten-up prompt. Back, Skip,
            // dismissal or loss of the only display can still revoke auto-start.
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.smartCalibrationID == id else { return }
                self.calibrationCompletion = nil
                self.startPendingCalibratedRide()
            }
            self.calibrationCompletion = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.4, execute: work)
        }
    }

    private func startPendingCalibratedRide() {
        guard calibrationCompletion == nil, let pendingLeanReference, let overlay = calibrationView else { return }
        finishCalibration(overlay, vehicleID: pendingLeanReference.vehicleID, using: .smart(pendingLeanReference.reference))
    }

    private func abandonSmartCalibration(returnToMounts: Bool = false) {
        guard let id = smartCalibrationID else { return }
        smartCalibrationID = nil
        calibrationCompletion?.cancel()
        calibrationCompletion = nil
        pendingLeanReference = nil
        TelemetryService.shared.cancelLeanCalibration(id: id)
        if returnToMounts { calibrationView?.returnToMounts() }
    }

    private func finishCalibration(_ overlay: LeanCalibrationView, vehicleID: UUID, using choice: RideLeanChoice,
                                   remember preset: LeanMountPreset? = nil) {
        let presentation = calibrationPresentation(for: overlay)
        switch choice {
        case .preset: guard presentation == .phone else { return }
        case .smart: guard presentation != .unavailable, smartCalibrationID != nil else { return }
        }
        let vehicle = VehicleStore.shared.selectedVehicle
        let recorder = RideRecorder.shared
        guard vehicle.id == vehicleID else { abandonSmartCalibration(returnToMounts: true); return }
        abandonSmartCalibration()
        calibrationView = nil
        if !recorder.snapshot.isRecording {
            guard recorder.start(vehicle: vehicle, leanChoice: choice) else {
                calibrationView = overlay
                overlay.returnToMounts()
                return
            }
            if let preset { LeanMountPreferences().save(preset, for: vehicleID) }
        }
        guard presentation == .phone else { overlay.removeFromSuperview(); return }
        loadExistingTrack()
        refresh(with: recorder.snapshot)
        refreshState()
        overlay.isUserInteractionEnabled = false
        UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.22, animations: { overlay.alpha = 0 },
                       completion: { _ in overlay.removeFromSuperview() })
    }

    // MARK: - 显示层搭建

    private func setupMapLayer() {
        view.rd_fill(with: mapLayer)
        mapLayer.rd_fill(with: mapView)
        mapView.delegate = self
        mapView.isHidden = true
        mapView.pointOfInterestFilter = .excludingAll
        offlineTrace.backgroundColor = Theme.color(GlassDesign.Focus.palette.canvas)
        offlineTrace.followsPosition = true
        offlineTrace.drawingInsets = UIEdgeInsets(top: 116, left: 24, bottom: 116, right: 24)
        offlineTrace.isHidden = true
        mapLayer.rd_fill(with: offlineTrace)
        mapLayer.addSubview(mapModeButton)
        mapLayer.addSubview(offlineHint)
        mapModeButton.translatesAutoresizingMaskIntoConstraints = false
        offlineHint.translatesAutoresizingMaskIntoConstraints = false
        mapModeButton.setTitle("离线轨迹", for: .normal)
        mapModeButton.rd_style(.focusSecondary, size: GlassDesign.caption)
        mapModeButton.addTarget(self, action: #selector(toggleOfflineMode), for: .touchUpInside)
        offlineHint.textColor = Theme.color(GlassDesign.Focus.palette.secondary)
        offlineHint.numberOfLines = 0
        offlineHint.isHidden = true
        NSLayoutConstraint.activate([
            mapModeButton.leadingAnchor.constraint(equalTo: mapLayer.safeAreaLayoutGuide.leadingAnchor, constant: 16),
            mapModeButton.bottomAnchor.constraint(equalTo: mapLayer.safeAreaLayoutGuide.bottomAnchor, constant: -24),
            mapModeButton.widthAnchor.constraint(lessThanOrEqualTo: mapLayer.safeAreaLayoutGuide.widthAnchor, multiplier: 0.55),
            offlineHint.leadingAnchor.constraint(equalTo: mapModeButton.leadingAnchor),
            offlineHint.bottomAnchor.constraint(equalTo: mapModeButton.topAnchor, constant: -GlassDesign.small),
            offlineHint.widthAnchor.constraint(lessThanOrEqualTo: mapLayer.safeAreaLayoutGuide.widthAnchor, multiplier: 0.55)
        ])
    }

    /// CarPlay 画面层直接复用 Service 的 screenView（触控已由 H264Surface 回传）。
    private func setupCarPlayLayer() {
        view.rd_fill(with: carPlayLayer)
        carPlayLayer.backgroundColor = .black
        carPlayLayer.clipsToBounds = true
        carPlayLayer.rd_fill(with: carPlayStatus, insets: UIEdgeInsets(top: 0, left: 30, bottom: 0, right: 30))
        carPlayStatus.textAlignment = .center
        carPlayStatus.numberOfLines = 0
        carPlayStatus.isUserInteractionEnabled = false
        carPlayLayer.isHidden = true
    }

    // MARK: - 顶部控件

    private func setupTopControls() {
        let closeSize = GlassDesign.minimumTarget
        let safe = view.safeAreaLayoutGuide
        closeControl.button.addTarget(self, action: #selector(confirmExit), for: .touchUpInside)
        view.addSubview(closeControl)
        closeControl.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            closeControl.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            closeControl.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: GlassDesign.inset),
            closeControl.widthAnchor.constraint(equalToConstant: closeSize),
            closeControl.heightAnchor.constraint(equalToConstant: closeSize)
        ])

        statusDot.layer.cornerRadius = GlassDesign.tight
        statusDot.layer.shadowRadius = 6
        statusDot.layer.shadowOpacity = 0.9
        statusStack.axis = .horizontal
        statusStack.alignment = .center
        statusStack.spacing = GlassDesign.small
        statusLabel.numberOfLines = 0
        statusStack.rd_applyCardStyle(radius: GlassDesign.controlRadius, role: .live)
        statusStack.isLayoutMarginsRelativeArrangement = true
        statusStack.layoutMargins = .init(top: GlassDesign.tight, left: GlassDesign.small,
                                           bottom: GlassDesign.tight, right: GlassDesign.small)
        statusStack.addArrangedSubview(statusDot)
        statusStack.addArrangedSubview(statusLabel)
        view.addSubview(statusStack)
        statusStack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            statusStack.topAnchor.constraint(equalTo: safe.topAnchor, constant: GlassDesign.small),
            statusStack.centerXAnchor.constraint(equalTo: safe.centerXAnchor),
            statusStack.leadingAnchor.constraint(greaterThanOrEqualTo: closeControl.trailingAnchor, constant: GlassDesign.small),
            statusDot.widthAnchor.constraint(equalToConstant: 8),
            statusDot.heightAnchor.constraint(equalToConstant: 8)
        ])

        let palette = GlassDesign.Focus.palette
        let speedPill = glassPill(key: "SPEED", valueLabel: speedValueLabel,
                                  unitLabel: speedUnitLabel, valueColor: Theme.color(palette.speed))
        let leanPill = glassPill(key: "LEAN", valueLabel: leanValueLabel,
                                 unitLabel: leanUnitLabel, valueColor: Theme.color(palette.lean))
        let gPill = glassPill(key: "G-FORCE", valueLabel: gValueLabel,
                              unitLabel: gUnitLabel, valueColor: .white)

        mapSwitchControl.button.addTarget(self, action: #selector(toggleLayer), for: .touchUpInside)

        topPillStack.gridSpacing = GlassDesign.small
        topPillStack.setItems([speedPill, leanPill, gPill, mapSwitchControl], columns: 4)
        view.addSubview(topPillStack)
        topPillStack.translatesAutoresizingMaskIntoConstraints = false
        let preferredTop = topPillStack.topAnchor.constraint(equalTo: closeControl.bottomAnchor, constant: GlassDesign.small)
        preferredTop.priority = .defaultHigh
        NSLayoutConstraint.activate([
            topPillStack.topAnchor.constraint(greaterThanOrEqualTo: closeControl.bottomAnchor, constant: GlassDesign.small),
            topPillStack.topAnchor.constraint(greaterThanOrEqualTo: statusStack.bottomAnchor, constant: GlassDesign.small),
            preferredTop,
            topPillStack.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: GlassDesign.inset),
            topPillStack.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -GlassDesign.inset)
        ])

        altitudePill = glassPill(key: "ALTITUDE", valueLabel: altitudeValueLabel,
                                 unitLabel: altitudeUnitLabel, valueColor: Theme.color(palette.altitude))
        view.addSubview(altitudePill)
        altitudePill.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            altitudePill.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: GlassDesign.inset),
            altitudePill.widthAnchor.constraint(lessThanOrEqualTo: safe.widthAnchor, multiplier: 0.50),
            // 上移避开地图自带的“法律信息”归属链接，同时不遮挡它。
            altitudePill.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -72)
        ])
    }

    /// Keep the HUD controls opaque over moving map/video pixels for contrast and rendering cost.
    private func glassPill(key: String, valueLabel: UILabel, unitLabel: UILabel,
                           valueColor: UIColor) -> UIView {
        let pill = UIView.rd_card(radius: GlassDesign.insetRadius, role: .live)

        valueLabel.rd_useFont(size: GlassDesign.Focus.readout, weight: .heavy, monospaced: true,
                              maximumPointSize: GlassDesign.Focus.maximumReading)
        valueLabel.textColor = valueColor
        valueLabel.adjustsFontSizeToFitWidth = true
        valueLabel.minimumScaleFactor = 0.62
        valueLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        unitLabel.rd_useFont(size: GlassDesign.caption, weight: .semibold,
                            maximumPointSize: GlassDesign.Focus.maximumUnit)
        unitLabel.textColor = Theme.color(GlassDesign.Focus.palette.secondary)
        let valueRow = UIStackView(arrangedSubviews: [valueLabel, unitLabel])
        valueRow.axis = .horizontal
        valueRow.alignment = .firstBaseline
        valueRow.spacing = GlassDesign.tight

        let keyLabel = UIView.rd_label(key, size: GlassDesign.tabLabel, weight: .bold,
                                       color: Theme.color(GlassDesign.Focus.palette.secondary), lines: 0)
        keyLabel.rd_useFont(size: GlassDesign.tabLabel, weight: .bold, maximumPointSize: GlassDesign.Focus.maximumUnit)
        let stack = UIStackView(arrangedSubviews: [valueRow, keyLabel])
        stack.axis = .vertical
        stack.spacing = 2
        pill.rd_fill(with: stack,
                                 insets: .init(top: GlassDesign.small, left: GlassDesign.small, bottom: GlassDesign.small, right: GlassDesign.small))
        return pill
    }

    // MARK: - 悬浮球与控制条

    private func setupDock() {
        // 悬浮球先入层级，dock 以它为锚点。
        menuControl.button.addTarget(self, action: #selector(toggleDock), for: .touchUpInside)
        view.addSubview(menuControl)
        menuControl.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            menuControl.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -GlassDesign.inset),
            menuControl.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -24),
            menuControl.widthAnchor.constraint(equalToConstant: GlassDesign.Focus.menuSize),
            menuControl.heightAnchor.constraint(equalToConstant: GlassDesign.Focus.menuSize)
        ])

        let timerBox = UIView.rd_card(radius: GlassDesign.controlRadius, role: .live)
        let recCaption = UIView.rd_label("REC 计时", size: GlassDesign.caption, weight: .bold,
                                       color: Theme.color(GlassDesign.Focus.palette.secondary), lines: 0)
        timerLabel.rd_useFont(size: GlassDesign.body, weight: .heavy, monospaced: true)
        timerLabel.textColor = Theme.color(GlassDesign.Focus.palette.text)
        let timerInner = UIStackView(arrangedSubviews: [recCaption, timerLabel])
        timerInner.axis = .vertical
        timerInner.alignment = .leading
        timerInner.spacing = 2
        timerBox.rd_fill(with: timerInner,
                                     insets: UIEdgeInsets(top: 8, left: 14, bottom: 8, right: 14))

        pauseButton = dockButton(title: "暂停记录", icon: "pause.fill", color: .white)
        pauseButton.rd_style(.primary)
        pauseButton.addTarget(self, action: #selector(togglePause), for: .touchUpInside)

        layerDockButton = dockButton(title: "切到 CarPlay", icon: "airplayvideo", color: .white)
        layerDockButton.addTarget(self, action: #selector(toggleLayer), for: .touchUpInside)

        pipButton = dockButton(title: "画中画", icon: "pip.enter", color: .white)
        pipButton.addTarget(self, action: #selector(togglePictureInPicture), for: .touchUpInside)
        refreshPictureInPictureButton()

        finishButton = dockButton(title: "结束并保存", icon: "xmark.circle",
                                  color: Theme.shared.destructive)
        finishButton.addTarget(self, action: #selector(confirmFinish), for: .touchUpInside)

        let markerButton = dockButton(title: "标记地点", icon: "mappin.circle", color: .white)
        markerButton.addTarget(self, action: #selector(markLocation), for: .touchUpInside)
        dock.axis = .vertical
        dock.spacing = GlassDesign.small
        [timerBox, pauseButton, markerButton, layerDockButton, pipButton, finishButton].forEach { dock.addArrangedSubview($0) }
        let safe = view.safeAreaLayoutGuide
        view.addSubview(dockViewport)
        dockViewport.addSubview(dock)
        dockViewport.contentInsetAdjustmentBehavior = .never
        dockViewport.translatesAutoresizingMaskIntoConstraints = false
        dock.translatesAutoresizingMaskIntoConstraints = false
        let content = dockViewport.contentLayoutGuide
        let frame = dockViewport.frameLayoutGuide
        let width = dockViewport.widthAnchor.constraint(equalToConstant: 244)
        width.priority = .defaultHigh
        let preferredHeight = dockViewport.heightAnchor.constraint(equalTo: dock.heightAnchor)
        preferredHeight.priority = .defaultHigh
        let leaveReadouts = dockViewport.topAnchor.constraint(greaterThanOrEqualTo: topPillStack.bottomAnchor, constant: GlassDesign.small)
        leaveReadouts.priority = UILayoutPriority(751)
        NSLayoutConstraint.activate([
            dockViewport.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -GlassDesign.inset),
            dockViewport.leadingAnchor.constraint(greaterThanOrEqualTo: safe.leadingAnchor, constant: GlassDesign.inset),
            dockViewport.topAnchor.constraint(greaterThanOrEqualTo: safe.topAnchor, constant: GlassDesign.small),
            dockViewport.bottomAnchor.constraint(equalTo: menuControl.topAnchor, constant: -GlassDesign.gap),
            dockViewport.heightAnchor.constraint(greaterThanOrEqualToConstant: GlassDesign.minimumTarget),
            width, preferredHeight, leaveReadouts,
            dock.topAnchor.constraint(equalTo: content.topAnchor),
            dock.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            dock.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            dock.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            dock.widthAnchor.constraint(equalTo: frame.widthAnchor)
        ])
        dockViewport.isHidden = true
        dockViewport.alpha = 0
        dockViewport.isUserInteractionEnabled = false
    }

    private func dockButton(title: String, icon: String, color: UIColor) -> UIButton {
        let button = UIButton(type: .custom)
        button.setTitle(title, for: .normal)
        button.setImage(UIImage(systemName: icon)?.withRenderingMode(.alwaysTemplate), for: .normal)
        button.rd_style(.focusSecondary)
        button.setTitleColor(color, for: .normal)
        button.tintColor = color
        button.contentHorizontalAlignment = .left
        button.imageEdgeInsets = .init(top: 0, left: -GlassDesign.tight, bottom: 0, right: GlassDesign.small)
        return button
    }

    // MARK: - 通知与刷新

    private func registerNotifications() {
        [Notification.Name.rideSnapshotDidUpdate,
         .rideStateChanged,
         .rideTrackPointAdded,
         .rideLocationChanged,
         .rideMarkerAdded,
         .carPlayStatusChanged,
         .leanCalibrationDisplayChanged,
         .rideDeckSettingsChanged,
         .rideDeckThemeChanged,
         UIApplication.willResignActiveNotification,
         UIApplication.didEnterBackgroundNotification,
         UIApplication.didBecomeActiveNotification].forEach {
            NotificationCenter.default.addObserver(self, selector: #selector(handle(_:)),
                                                   name: $0, object: nil)
        }
    }

    @objc private func handle(_ notification: Notification) {
        switch notification.name {
        case .rideSnapshotDidUpdate:
            guard isHUDVisible, inForeground else { return }
            refresh(with: (notification.object as? RideSnapshot) ?? RideRecorder.shared.snapshot)
        case .rideStateChanged:
            if isHUDVisible, calibrationPhoneActive { refreshState() }
        case .rideTrackPointAdded:
            if let point = notification.object as? TrackPoint { append(trackPoint: point) }
        case .rideLocationChanged:
            if mapPresentation == .offline { refreshOfflinePosition() }
        case .rideMarkerAdded:
            showMarkerFeedback(success: notification.object as? Bool == true)
        case .carPlayStatusChanged:
            reconcileBackgroundCalibration()
            if isHUDVisible, inForeground {
                refreshLayerButton()
                refreshCarPlayLayer()
            }
        case .leanCalibrationDisplayChanged:
            reconcileBackgroundCalibration()
        case .rideDeckSettingsChanged:
            switch notification.object as? String {
            case SettingsStore.liveTrackKey: loadExistingTrack()
            case SettingsStore.pictureInPictureKey: refreshPictureInPictureButton()
            default: break
            }
        case .rideDeckThemeChanged:
            applyTheme()
        case UIApplication.willResignActiveNotification:
            calibrationPhoneActive = false
            calibrationView?.setStatusAnimationsEnabled(false)
            if smartCalibrationID != nil, !CarPlayService.shared.canGuideLeanCalibration {
                abandonSmartCalibration(returnToMounts: true)
            }
        case UIApplication.didEnterBackgroundNotification:
            inForeground = false
            reconcileBackgroundCalibration()
            updateMapPresentation()
        case UIApplication.didBecomeActiveNotification:
            inForeground = true
            calibrationPhoneActive = true
            if isHUDVisible {
                resumePhoneCalibration()
                refreshLayerButton()
                refreshCarPlayLayer()
                refreshState()
                refresh(with: RideRecorder.shared.snapshot)
            }
            updateMapPresentation()
        default:
            break
        }
    }

    /// HUD 数值与 REC 计时。
    private func refresh(with snapshot: RideSnapshot) {
        let units = SettingsStore.shared.unitSystem
        speedUnitLabel.text = units.speedUnit
        speedValueLabel.text = units.formattedSpeed(max(0, snapshot.speed), digits: 0)
        leanValueLabel.text = TelemetryService.shared.hasLeanReading ? "\(Int(snapshot.lean.rounded()))" : "—"
        leanValueLabel.accessibilityLabel = TelemetryService.shared.hasSignedLean ? "实时倾角" : "参考倾角"
        gValueLabel.text = String(format: "%.2f", max(0, snapshot.gForce))
        altitudeValueLabel.text = "\(Int(snapshot.altitude.rounded()))"

        let seconds = Int(max(0, snapshot.elapsed))
        timerLabel.text = String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }

    /// 暂停态同时反映到悬浮球与主按钮。
    private func refreshState() {
        let paused = RideRecorder.shared.snapshot.isPaused
        pauseButton.setTitle(paused ? "继续记录" : "暂停记录", for: .normal)
        pauseButton.setImage(UIImage(systemName: paused ? "play.fill" : "pause.fill"),
                             for: .normal)
        menuControl.rd_applyCardStyle(radius: GlassDesign.Focus.menuSize / 2, role: paused ? .focusInset : .action)
    }

    /// 文案随当前显示层变化；连接状态变化时也刷新（图标染色）。
    private func refreshLayerButton() {
        let title = isShowingCarPlay ? "切回地图" : "切到 CarPlay"
        let icon = isShowingCarPlay ? "map" : "airplayvideo"
        layerDockButton.setTitle(title, for: .normal)
        layerDockButton.setImage(UIImage(systemName: icon)?.withRenderingMode(.alwaysTemplate),
                                 for: .normal)
        let foreground = CarPlayService.shared.isConnected ? Theme.color(GlassDesign.Focus.palette.speed) : .white
        mapSwitchControl.setSymbol(icon, foreground: foreground)
        mapSwitchControl.button.accessibilityLabel = title
    }

    // MARK: - 实时轨迹

    private func loadExistingTrack() {
        let overlays = mapView.overlays.filter { $0 is MKPolyline }
        if !overlays.isEmpty { mapView.removeOverlays(overlays) }
        currentTrackSegment.removeAll()
        currentTrackOverlay = nil
        lastPlottedPoint = nil
        if mapPresentation != .offline {
            if !offlineTrace.segments.isEmpty { offlineTrace.segments = [] }
            if offlineTrace.position != nil { offlineTrace.position = nil }
        }
        guard mapPresentation != .hidden else { return }
        let segments = SettingsStore.shared.liveTrackEnabled ? RideRoute.segments(RideRecorder.shared.currentTrack) : []
        if mapPresentation == .offline {
            offlineTrace.segments = segments
            lastPlottedPoint = segments.last?.last
            refreshOfflinePosition()
            return
        }
        for (index, segment) in segments.enumerated() {
            let coordinates = segment.map { point -> CLLocationCoordinate2D in
                let display = RideRoute.gcj02(latitude: point.latitude, longitude: point.longitude)
                return CLLocationCoordinate2D(latitude: display.latitude, longitude: display.longitude)
            }
            var offset = 0
            while coordinates.count - offset > trackSegmentLimit {
                addTrackOverlay(Array(coordinates[offset..<offset + trackSegmentLimit]))
                offset += trackSegmentLimit - 1
            }
            let tail = Array(coordinates.dropFirst(offset))
            let overlay = addTrackOverlay(tail)
            if index == segments.count - 1 {
                currentTrackSegment = tail
                currentTrackOverlay = overlay
                lastPlottedPoint = segment.last
            }
        }
    }

    @discardableResult
    private func addTrackOverlay(_ coordinates: [CLLocationCoordinate2D]) -> MKPolyline? {
        guard coordinates.count >= 2 else { return nil }
        let overlay = MKPolyline(coordinates: coordinates, count: coordinates.count)
        mapView.addOverlay(overlay, level: .aboveRoads)
        return overlay
    }

    private func append(trackPoint: TrackPoint) {
        guard mapPresentation != .hidden, SettingsStore.shared.liveTrackEnabled else { return }
        let startsSegment = lastPlottedPoint.map { RideRoute.breaks(after: $0, before: trackPoint) } ?? true
        if mapPresentation == .offline {
            if startsSegment || offlineTrace.segments.isEmpty { offlineTrace.segments.append([trackPoint]) }
            else { offlineTrace.segments[offlineTrace.segments.count - 1].append(trackPoint) }
            lastPlottedPoint = trackPoint
            return
        }
        let display = RideRoute.gcj02(latitude: trackPoint.latitude, longitude: trackPoint.longitude)
        let coordinate = CLLocationCoordinate2D(latitude: display.latitude, longitude: display.longitude)
        if startsSegment {
            currentTrackSegment.removeAll()
            currentTrackOverlay = nil
        } else if currentTrackSegment.count == trackSegmentLimit, let last = currentTrackSegment.last {
            currentTrackSegment = [last] // leave the completed overlay on the map
        } else if let currentTrackOverlay {
            mapView.removeOverlay(currentTrackOverlay)
        }
        currentTrackSegment.append(coordinate)
        lastPlottedPoint = trackPoint
        currentTrackOverlay = addTrackOverlay(currentTrackSegment)
    }

    @objc private func toggleOfflineMode() {
        choseMapMode = true
        setOffline(!isOffline)
    }

    func mapViewDidFailLoadingMap(_ mapView: MKMapView, withError error: any Error) {
        if mapPresentation == .roads, !choseMapMode { setOffline(true) }
    }

    private func setOffline(_ offline: Bool) {
        isOffline = offline
        mapModeButton.setTitle(offline ? "切回地图" : "离线轨迹", for: .normal)
        updateMapPresentation()
    }

    /// 只改变地图消费者，不启停定位、存档或 CarPlay。每次恢复都从记录器补齐遗漏的绘制点。
    private func updateMapPresentation() {
        let next = RideMapPresentation(hudVisible: isHUDVisible, inForeground: inForeground,
                                       showingCarPlay: isShowingCarPlay, offline: isOffline)
        guard next != mapPresentation else { return }
        mapPresentation = next
        mapView.isHidden = next != .roads
        offlineTrace.isHidden = next != .offline
        offlineHint.isHidden = next != .offline
        if next == .roads {
            mapView.showsUserLocation = true
            if let coordinate = LocationService.shared.lastLocation?.coordinate { placeMapCamera(near: coordinate) }
            mapView.setUserTrackingMode(.follow, animated: false)
        } else if mapView.showsUserLocation {
            mapView.setUserTrackingMode(.none, animated: false)
            mapView.showsUserLocation = false
        }
        loadExistingTrack()
    }

    private func refreshOfflinePosition() {
        guard let fix = LocationService.shared.lastLocation,
              (-1...12).contains(-fix.timestamp.timeIntervalSinceNow),
              (0...65).contains(fix.horizontalAccuracy), CLLocationCoordinate2DIsValid(fix.coordinate) else {
            offlineTrace.position = nil
            offlineHint.text = "离线轨迹 · 等待定位"
            return
        }
        offlineHint.text = "离线轨迹 · 非导航"
        offlineTrace.position = TrackPoint(latitude: fix.coordinate.latitude, longitude: fix.coordinate.longitude,
                                           altitude: 0, speed: 0, timestamp: fix.timestamp)
    }

    @objc private func markLocation() { _ = RideRecorder.shared.markLocation() }

    private func showMarkerFeedback(success: Bool) {
        showFeedback(success ? "已标记当前位置" : "定位信号弱，未标记")
    }

    private func showFeedback(_ message: String, duration: TimeInterval = 2) {
        markerToastWork?.cancel()
        markerToast.text = message
        view.bringSubviewToFront(toastSurface)
        toastSurface.isHidden = false
        let work = DispatchWorkItem { [weak self] in self?.toastSurface.isHidden = true }
        markerToastWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }

    func mapView(_ mapView: MKMapView, didUpdate userLocation: MKUserLocation) {
        if mapPresentation == .roads, let coordinate = userLocation.location?.coordinate {
            placeMapCamera(near: coordinate)
        }
    }

    private func placeMapCamera(near coordinate: CLLocationCoordinate2D) {
        guard !placedMapCamera, CLLocationCoordinate2DIsValid(coordinate) else { return }
        placedMapCamera = true
        let display = RideRoute.gcj02(latitude: coordinate.latitude, longitude: coordinate.longitude)
        let center = CLLocationCoordinate2D(latitude: display.latitude, longitude: display.longitude)
        mapView.setRegion(MKCoordinateRegion(center: center, latitudinalMeters: 700, longitudinalMeters: 700), animated: false)
        mapView.setUserTrackingMode(.follow, animated: false)
    }

    func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
        if let polyline = overlay as? MKPolyline {
            let renderer = MKPolylineRenderer(polyline: polyline)
            renderer.strokeColor = Theme.shared.orange
            renderer.lineWidth = 4
            renderer.lineCap = .round
            renderer.lineJoin = .round
            return renderer
        }
        return MKOverlayRenderer(overlay: overlay)
    }

    // MARK: - 交互

    @objc private func toggleDock() {
        isDockExpanded.toggle()
        dockViewport.isHidden = false
        dockViewport.isUserInteractionEnabled = isDockExpanded
        UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.2, animations: {
            self.dockViewport.alpha = self.isDockExpanded ? 1 : 0
            self.dockViewport.transform = self.isDockExpanded
                ? .identity
                : CGAffineTransform(translationX: 0, y: 12).scaledBy(x: 0.95, y: 0.95)
        }, completion: { [weak self] _ in
            guard let self else { return }
            self.dockViewport.isHidden = !self.isDockExpanded
        })
    }

    @objc private func togglePause() {
        if RideRecorder.shared.snapshot.isPaused {
            RideRecorder.shared.resume()
        } else {
            RideRecorder.shared.pause()
        }
        refreshState()
    }

    @objc private func toggleLayer() {
        if isShowingCarPlay { switchToMap() } else { switchToCarPlay() }
    }

    private func refreshPictureInPictureButton() {
        pipButton.isHidden = !SettingsStore.shared.pictureInPictureEnabled
    }

    /// PiP takes its source from the inline CarPlay renderer, not from the map layer.
    @objc private func togglePictureInPicture() {
        guard SettingsStore.shared.pictureInPictureEnabled else { return }
        let service = CarPlayService.shared
        if service.isPictureInPictureActive {
            service.stopPictureInPicture()
            return
        }
        if service.isConnected {
            if isShowingCarPlay { refreshCarPlayLayer() } else { switchToCarPlay() }
            view.layoutIfNeeded()
        }
        service.startPictureInPicture { [weak self] message in
            guard let self, self.isHUDVisible, UIApplication.shared.applicationState == .active else { return }
            self.showFeedback(message, duration: 4)
            UIAccessibility.post(notification: .announcement, argument: message)
        }
    }

    /// The renderer is shared, so mount it only while this layer owns the display.
    private func refreshCarPlayLayer() {
        guard isShowingCarPlay else { return }
        let service = CarPlayService.shared
        let screen = service.screenView
        if service.isConnected {
            if screen.superview !== carPlayLayer { carPlayLayer.rd_fill(with: screen) }
            carPlayStatus.isHidden = true
        } else {
            if screen.superview === carPlayLayer { screen.removeFromSuperview() }
            carPlayStatus.isHidden = false
            carPlayStatus.text = service.statusMessage
        }
    }

    private func switchToCarPlay() {
        isShowingCarPlay = true
        carPlayLayer.isHidden = false
        mapLayer.isHidden = true
        updateMapPresentation()
        if !CarPlayService.shared.isRunning { CarPlayService.shared.connect() }
        refreshCarPlayLayer()
        refreshLayerButton()
    }

    /// Hide only the display. The CarPlay session, GPS and route recording keep running.
    private func switchToMap() {
        isShowingCarPlay = false
        mapLayer.isHidden = false
        carPlayLayer.isHidden = true
        let screen = CarPlayService.shared.screenView
        if screen.superview === carPlayLayer { screen.removeFromSuperview() }
        updateMapPresentation()
        refreshLayerButton()
    }

    /// 左上返回：二次确认后丢弃本次记录并回到主页（不切记录 Tab）。
    @objc private func confirmExit() {
        let alert = UIAlertController(title: "退出骑行？",
                                      message: "当前骑行尚未保存，退出后将丢弃本次记录。",
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "退出", style: .destructive, handler: { [weak self] _ in
            guard RideRecorder.shared.discard() else { self?.showSaveError(); return }
            self?.leave(selectRecordsTab: false)
        }))
        present(alert, animated: true)
    }

    /// 保存记录后 dismiss 并切到记录 Tab。
    @objc private func confirmFinish() {
        guard RideRecorder.shared.hasMeaningfulActivity else {
            let alert = UIAlertController(title: "没有检测到有效骑行数据",
                                          message: "没有速度或里程，是否仍要保存这条记录？",
                                          preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "不保存", style: .destructive) { [weak self] _ in
                guard RideRecorder.shared.discard() else { self?.showSaveError(); return }
                self?.leave(selectRecordsTab: false)
            })
            alert.addAction(UIAlertAction(title: "仍然保存", style: .default) { [weak self] _ in
                guard RideRecorder.shared.finish() != nil else { self?.showSaveError(); return }
                self?.leave(selectRecordsTab: true)
            })
            present(alert, animated: true)
            return
        }
        guard RideRecorder.shared.finish() != nil else { showSaveError(); return }
        leave(selectRecordsTab: true)
    }

    private func showSaveError() {
        showFeedback("未能写入，请检查存储后重试")
    }

    private func leave(selectRecordsTab: Bool) {
        let tab = resolvedTabBarController()
        let completion: () -> Void = { if selectRecordsTab { tab?.selectedIndex = 1 } }
        if let navigationController, navigationController.viewControllers.count > 1 {
            navigationController.popViewController(animated: true)
            completion()
        } else if presentingViewController != nil {
            dismiss(animated: true, completion: completion)
        } else {
            completion()
        }
    }

    private func resolvedTabBarController() -> UITabBarController? {
        if let tabBarController { return tabBarController }
        if let tab = presentingViewController?.tabBarController { return tab }
        if let tab = navigationController?.tabBarController { return tab }
        return presentingViewController as? UITabBarController
    }

    // MARK: - 主题与动效

    @objc private func applyTheme() {
        let theme = Theme.shared
        // Preserve the chosen map appearance; HUD overlays have their own dark palette.
        view.overrideUserInterfaceStyle = theme.isDark ? .dark : .light
        view.backgroundColor = .black
        statusDot.backgroundColor = theme.orange
        statusDot.layer.shadowColor = theme.orange.cgColor
        statusLabel.textColor = Theme.color(GlassDesign.Focus.palette.lean)
        let live = GlassDesign.Focus.palette
        leanValueLabel.textColor = Theme.color(live.lean)
        altitudeValueLabel.textColor = Theme.color(live.altitude)
        mapView.tintColor = theme.orange
        mapView.overlays.compactMap { mapView.renderer(for: $0) as? MKPolylineRenderer }
            .forEach { $0.strokeColor = theme.orange }
        let danger = Theme.color(live.destructive)
        finishButton.tintColor = danger
        finishButton.setTitleColor(danger, for: .normal)
        refreshState()
        refreshLayerButton()
    }

    /// 顶部橙色呼吸点。
    @objc private func updateStatusMotion() {
        statusDot.layer.removeAllAnimations()
        statusDot.transform = .identity
        statusDot.alpha = 1
        guard isHUDVisible, !UIAccessibility.isReduceMotionEnabled else { return }
        UIView.animate(withDuration: 0.9, delay: 0,
                       options: [.repeat, .autoreverse, .allowUserInteraction],
                       animations: { [weak self] in
            guard let self else { return }
            self.statusDot.transform = CGAffineTransform(scaleX: 1.7, y: 1.7)
            self.statusDot.alpha = 0.45
        })
    }
}
