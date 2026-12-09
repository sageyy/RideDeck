import UIKit
import MapKit

/// 骑行详情页：Apple MapKit 轨迹回放 + 数据明细 + 速度/海拔曲线 + 分享。
/// 既可由记录列表 UINavigationController push，也可被任意页面 present（全屏）。
final class RideDetailViewController: UIViewController, MKMapViewDelegate, UIGestureRecognizerDelegate {

    private var record: RideRecord
    private let replayPoints: [TrackPoint]
    private let replayPin = MKPointAnnotation()
    private let replaySlider = UISlider()
    private let replayLabel = UIView.rd_label("", size: GlassDesign.caption, weight: .medium)
    private let routeButtons = UIStackView()
    private let recordActions = UIStackView()
    private let distanceRow = UIStackView()
    private let timelineButton = UIButton(type: .system)
    private let navigateButton = UIButton(type: .system)
    private var routeControlsCard: UIView?

    // MARK: - 顶部栏（系统导航条由调用方隐藏，这里自定义返回/标题/分享）

    private let headerView = UIView()
    private let backButton = UIButton(type: .system)
    private let titleLabel = UIView.rd_label("骑行详情", size: GlassDesign.sectionTitle, weight: .semibold, lines: 0)
    private let shareButton = UIButton(type: .system)
    private lazy var backSwipe: UIScreenEdgePanGestureRecognizer = {
        let pan = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(handleBackSwipe(_:)))
        pan.edges = .left
        pan.delegate = self
        return pan
    }()

    // MARK: - 滚动内容

    private let scrollView = UIScrollView()
    private let contentStack = UIStackView()

    private let dateMainLabel = UIView.rd_label("", size: 18, weight: .bold)
    private let dateSubLabel = UIView.rd_label("", size: 13)

    private let mapCard = UIView.rd_card(radius: Theme.mediumRadius)
    private let mapView = MKMapView()
    private let mapPanel = UIView()
    private let mapButtons = UIStackView()
    private let mapButtonsDivider = UIView()
    private let leanButton = UIButton(type: .system)
    private let expandMapButton = UIButton(type: .system)
    private let leanSummary = UIView()
    private let leanSummaryLabel = UIView.rd_label("", size: 13, weight: .semibold)
    private var showsLean = false
    private weak var expandedMap: RideExpandedMapHost?
    private var leanAnnotations: [Int: RideLeanMapAnnotation] = [:]
    private var leanRefresh: DispatchWorkItem?
    private var pendingRouteFit: MKMapRect?
    private let hasTrackLean: Bool
    private let mapHintLabel = UIView.rd_label("本次骑行暂无轨迹数据", size: 14,
                                               weight: .medium, color: Theme.shared.secondaryText)

    private let vehicleNameLabel = UIView.rd_label("", size: 18, weight: .heavy)

    private let heroCard = UIView.rd_card()
    private let distanceValueLabel = UIView.rd_label("", size: GlassDesign.heroReadout, weight: .black,
                                                     color: Theme.shared.orange)
    private let distanceUnitLabel = UIView.rd_label("km", size: 18, weight: .semibold)
    private let distanceCaptionLabel = UIView.rd_label("骑行里程", size: 13)

    private let dataCard = UIView.rd_card()
    private var dataValueLabels: [UILabel] = []
    private let averageSpeedUnitLabel = UIView.rd_label("km/h", size: 13, weight: .semibold)
    private let maxSpeedUnitLabel = UIView.rd_label("km/h", size: 13, weight: .semibold)
    private let speedChartUnitLabel = UIView.rd_label("km/h", size: 14, weight: .semibold)
    private var dataIconViews: [UIImageView] = []
    private var secondaryLabels: [UILabel] = []
    private var separatorViews: [UIView] = []
    private var leanColumns: [UIView] = []
    private var chartTitleLabels: [UILabel] = []
    private let maxLeanLabel = UIView.rd_label("", size: 20, weight: .bold)
    private let leftLeanLabel = UIView.rd_label("", size: 20, weight: .heavy)
    private let rightLeanLabel = UIView.rd_label("", size: 20, weight: .heavy)

    private let speedCard = UIView.rd_card()
    private let altitudeCard = UIView.rd_card()
    private let speedChart = ChartView()
    private let altitudeChart = ChartView()

    private let backToListButton = UIButton(type: .custom)
    private let shareDataButton = UIButton(type: .custom)
    private let deleteRecordButton = UIButton(type: .custom)

    private static let subDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy 年 MM 月 dd 日 HH:mm:ss"
        return formatter
    }()

    // MARK: - 生命周期

    init(record: RideRecord) {
        self.record = record
        let points = record.track.filter(RideRoute.isValid)
        self.replayPoints = points
        self.hasTrackLean = points.contains { $0.lean != nil }
        super.init(nibName: nil, bundle: nil)
        // present 时铺满屏幕；push 时该值不影响导航栈。
        modalPresentationStyle = .fullScreen
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        setupHeader()
        setupScroll()
        buildContent()
        setupInteractions()
        view.addGestureRecognizer(backSwipe)
        configureRecord()
        applyTheme()

        NotificationCenter.default.addObserver(self,
                                               selector: #selector(themeChanged),
                                               name: .rideDeckThemeChanged,
                                               object: nil)
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(settingsChanged),
                                               name: .rideDeckSettingsChanged,
                                               object: nil)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: false)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        scheduleLeanRefresh()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        scrollView.rd_reserveDock(in: self)
        let largeType = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        let narrow = view.safeAreaLayoutGuide.layoutFrame.width < 350
        let axis: NSLayoutConstraint.Axis = largeType || narrow ? .vertical : .horizontal
        for actions in [routeButtons, recordActions] where actions.axis != axis { actions.axis = axis }
        let distanceAxis: NSLayoutConstraint.Axis = largeType ? .vertical : .horizontal
        if distanceRow.axis != distanceAxis {
            distanceRow.axis = distanceAxis
            distanceRow.alignment = largeType ? .center : .firstBaseline
        }
        fitRouteIfReady()
    }

    deinit {
        leanRefresh?.cancel()
        NotificationCenter.default.removeObserver(self)
    }

    // MARK: - 页面搭建

    private func setupHeader() {
        view.addSubview(headerView)
        headerView.translatesAutoresizingMaskIntoConstraints = false
        let preferredHeight = headerView.heightAnchor.constraint(equalToConstant: GlassDesign.minimumTarget + GlassDesign.gap)
        preferredHeight.priority = .defaultLow
        NSLayoutConstraint.activate([preferredHeight,
            headerView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            headerView.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            headerView.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            headerView.heightAnchor.constraint(greaterThanOrEqualToConstant: GlassDesign.minimumTarget + 2 * GlassDesign.tight)
        ])

        let backControl = headerControl(backButton, symbol: "chevron.left", label: "返回")
        let shareControl = headerControl(shareButton, symbol: "square.and.arrow.up", label: "分享骑行")
        [backControl, shareControl].forEach {
            headerView.addSubview($0)
            $0.translatesAutoresizingMaskIntoConstraints = false
        }
        headerView.addSubview(titleLabel)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.textAlignment = .center

        NSLayoutConstraint.activate([
            backControl.leadingAnchor.constraint(equalTo: headerView.leadingAnchor, constant: GlassDesign.gap),
            backControl.centerYAnchor.constraint(equalTo: headerView.centerYAnchor),
            backControl.widthAnchor.constraint(equalToConstant: GlassDesign.minimumTarget),
            backControl.heightAnchor.constraint(equalToConstant: GlassDesign.minimumTarget),

            shareControl.trailingAnchor.constraint(equalTo: headerView.trailingAnchor, constant: -GlassDesign.gap),
            shareControl.centerYAnchor.constraint(equalTo: headerView.centerYAnchor),
            shareControl.widthAnchor.constraint(equalToConstant: GlassDesign.minimumTarget),
            shareControl.heightAnchor.constraint(equalToConstant: GlassDesign.minimumTarget),

            titleLabel.centerXAnchor.constraint(equalTo: headerView.centerXAnchor),
            titleLabel.centerYAnchor.constraint(equalTo: headerView.centerYAnchor),
            titleLabel.topAnchor.constraint(greaterThanOrEqualTo: headerView.topAnchor, constant: GlassDesign.tight),
            titleLabel.bottomAnchor.constraint(lessThanOrEqualTo: headerView.bottomAnchor, constant: -GlassDesign.tight),
            titleLabel.leadingAnchor.constraint(greaterThanOrEqualTo: backControl.trailingAnchor, constant: 8),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: shareControl.leadingAnchor, constant: -8)
        ])
    }

    private func headerControl(_ button: UIButton, symbol: String, label: String) -> UIView {
        // Keep glass behind, not inside, UIKit's control-managed image hierarchy.
        let backing = UIView.rd_card(radius: GlassDesign.minimumTarget / 2, role: .chrome)
        var config = UIButton.Configuration.plain()
        config.image = UIImage(systemName: symbol)?.withRenderingMode(.alwaysTemplate)
        config.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(
            pointSize: GlassDesign.sectionTitle, weight: .semibold)
        config.baseForegroundColor = Theme.dynamicColor(\.text)
        config.contentInsets = .zero
        config.cornerStyle = .capsule
        button.configuration = config
        button.accessibilityLabel = label
        backing.rd_fill(with: button)
        return backing
    }

    private func setupScroll() {
        view.addSubview(scrollView)
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: headerView.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor)
        ])

        contentStack.axis = .vertical
        contentStack.spacing = GlassDesign.inset
        scrollView.addSubview(contentStack)
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            contentStack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: 4),
            contentStack.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor, constant: 16),
            contentStack.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor, constant: -16),
            contentStack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -24),
            contentStack.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor, constant: -32)
        ])
    }

    /// 按原型顺序组装：日期 → 地图 → 车辆名 → 里程 → 数据列表 → 两图 → 底部按钮。
    private func buildContent() {
        // 日期标题
        let dateStack = UIStackView(arrangedSubviews: [dateMainLabel, dateSubLabel])
        dateStack.axis = .vertical
        dateStack.alignment = .center
        dateStack.spacing = 4
        dateMainLabel.textAlignment = .center
        dateSubLabel.textAlignment = .center
        dateMainLabel.numberOfLines = 0
        dateSubLabel.numberOfLines = 0
        secondaryLabels.append(dateSubLabel)

        setupMapPanel()

        // 里程大数字
        vehicleNameLabel.textAlignment = .center
        vehicleNameLabel.numberOfLines = 0
        distanceValueLabel.rd_useFont(size: GlassDesign.heroReadout, weight: .black, monospaced: true)
        distanceValueLabel.adjustsFontSizeToFitWidth = true
        distanceValueLabel.minimumScaleFactor = 0.65
        distanceValueLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        [distanceValueLabel, distanceUnitLabel].forEach { distanceRow.addArrangedSubview($0) }
        distanceRow.axis = .horizontal
        distanceRow.alignment = .firstBaseline
        distanceRow.spacing = 6
        let heroStack = UIStackView(arrangedSubviews: [distanceRow, distanceCaptionLabel])
        heroStack.axis = .vertical
        heroStack.alignment = .center
        heroStack.spacing = 8
        secondaryLabels.append(distanceUnitLabel)
        secondaryLabels.append(distanceCaptionLabel)
        heroCard.rd_fill(with: heroStack,
                         insets: UIEdgeInsets(top: 30, left: 20, bottom: 30, right: 20))

        // 数据列表
        dataValueLabels = []
        let durationLabel = makeDataValueLabel()
        let averageLabel = makeDataValueLabel()
        let maxSpeedLabel = makeDataValueLabel()
        let maxGLabel = makeDataValueLabel()
        let maxAltitudeLabel = makeDataValueLabel()
        let gainLabel = makeDataValueLabel()
        let lossLabel = makeDataValueLabel()

        let rows: [UIView] = [
            dataRow(icon: "clock", title: "累计行驶时间", value: durationLabel, unit: "min"),
            dataRow(icon: "speedometer", title: "平均车速", value: averageLabel, unit: "km/h",
                    overrideUnitLabel: averageSpeedUnitLabel),
            dataRow(icon: "bolt.fill", title: "最高车速", value: maxSpeedLabel, unit: "km/h",
                    overrideUnitLabel: maxSpeedUnitLabel),
            leanRow(),
            dataRow(icon: "waveform.path.ecg", title: "最大 G 值", value: maxGLabel, unit: "g"),
            dataRow(icon: "mountain.2.fill", title: "最高海拔", value: maxAltitudeLabel, unit: "m"),
            dataRow(icon: "mountain.2", title: "累计爬升", value: gainLabel, unit: "m"),
            dataRow(icon: "arrow.down.right", title: "累计下降", value: lossLabel, unit: "m")
        ]
        let dataStack = UIStackView()
        dataStack.axis = .vertical
        for (index, row) in rows.enumerated() {
            dataStack.addArrangedSubview(row)
            if index < rows.count - 1 { dataStack.addArrangedSubview(makeSeparator()) }
        }
        dataCard.rd_fill(with: dataStack,
                         insets: UIEdgeInsets(top: 4, left: 20, bottom: 16, right: 20))

        // 曲线
        speedCard.rd_fill(with: chartCardContent(title: "速度曲线", unit: "km/h", fractionDigits: 1,
                                                 chart: speedChart, overrideUnitLabel: speedChartUnitLabel),
                          insets: UIEdgeInsets(top: 20, left: 20, bottom: 20, right: 20))
        altitudeCard.rd_fill(with: chartCardContent(title: "海拔曲线", unit: "m", fractionDigits: 0, chart: altitudeChart),
                             insets: UIEdgeInsets(top: 20, left: 20, bottom: 20, right: 20))

        // 底部按钮
        backToListButton.setTitle("返回列表", for: .normal)
        shareDataButton.setTitle("分享线路", for: .normal)
        deleteRecordButton.setTitle("删除", for: .normal)
        let actions = recordActions
        [backToListButton, shareDataButton, deleteRecordButton].forEach { actions.addArrangedSubview($0) }
        actions.axis = .horizontal
        actions.distribution = .fillEqually
        actions.spacing = GlassDesign.gap
        backToListButton.rd_style(.secondary)
        shareDataButton.rd_style(.primary)
        deleteRecordButton.rd_style(.danger)

        [dateStack, mapCard, makeRouteControls(), vehicleNameLabel, heroCard, dataCard,
         speedCard, altitudeCard, actions].forEach { contentStack.addArrangedSubview($0) }
    }

    private func setupMapPanel() {
        mapCard.clipsToBounds = true
        mapCard.heightAnchor.constraint(equalToConstant: 314).isActive = true
        mapView.layer.cornerRadius = Theme.mediumRadius
        mapView.clipsToBounds = true
        mapView.delegate = self
        mapView.pointOfInterestFilter = .excludingAll
        mapView.isZoomEnabled = true

        mapPanel.layer.cornerRadius = Theme.mediumRadius
        mapPanel.clipsToBounds = true
        mapPanel.rd_fill(with: mapView)
        mapHintLabel.textAlignment = .center
        mapHintLabel.numberOfLines = 0
        mapPanel.addSubview(mapHintLabel)
        mapHintLabel.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            mapHintLabel.centerXAnchor.constraint(equalTo: mapPanel.centerXAnchor),
            mapHintLabel.centerYAnchor.constraint(equalTo: mapPanel.centerYAnchor),
            mapHintLabel.widthAnchor.constraint(lessThanOrEqualTo: mapPanel.widthAnchor, constant: -2 * GlassDesign.inset)
        ])

        leanButton.addTarget(self, action: #selector(leanDisplayChanged), for: .touchUpInside)
        expandMapButton.addTarget(self, action: #selector(toggleExpandedMap), for: .touchUpInside)
        [leanButton, mapButtonsDivider, expandMapButton].forEach { mapButtons.addArrangedSubview($0) }
        mapButtons.axis = .vertical
        mapButtons.rd_applyCardStyle(radius: GlassDesign.insetRadius, role: .inset)
        mapButtons.layer.cornerRadius = GlassDesign.insetRadius
        mapButtons.layer.cornerCurve = .continuous
        mapButtons.clipsToBounds = true
        mapButtonsDivider.isAccessibilityElement = false
        mapPanel.addSubview(mapButtons)
        mapButtons.translatesAutoresizingMaskIntoConstraints = false

        leanSummary.rd_applyCardStyle(radius: GlassDesign.controlRadius, role: .inset)
        leanSummary.isUserInteractionEnabled = false
        leanSummary.isHidden = true
        leanSummaryLabel.numberOfLines = 0
        leanSummary.rd_fill(with: leanSummaryLabel, insets: UIEdgeInsets(top: 8, left: 10, bottom: 8, right: 10))
        mapPanel.addSubview(leanSummary)
        leanSummary.translatesAutoresizingMaskIntoConstraints = false

        NSLayoutConstraint.activate([
            mapButtons.trailingAnchor.constraint(equalTo: mapPanel.trailingAnchor, constant: -10),
            mapButtons.bottomAnchor.constraint(equalTo: mapPanel.bottomAnchor, constant: -28),
            mapButtons.widthAnchor.constraint(equalToConstant: 46),
            leanButton.heightAnchor.constraint(equalToConstant: 44),
            expandMapButton.heightAnchor.constraint(equalToConstant: 44),
            mapButtonsDivider.heightAnchor.constraint(equalToConstant: 1 / UIScreen.main.scale),
            leanSummary.bottomAnchor.constraint(equalTo: mapButtons.topAnchor, constant: -8),
            leanSummary.trailingAnchor.constraint(equalTo: mapButtons.trailingAnchor),
            leanSummary.leadingAnchor.constraint(greaterThanOrEqualTo: mapPanel.leadingAnchor, constant: 10),
            leanSummary.widthAnchor.constraint(lessThanOrEqualToConstant: 275)
        ])
        mountCompactMap()
    }

    private func mountCompactMap() {
        mapPanel.removeFromSuperview()
        mapCard.rd_fill(with: mapPanel, insets: UIEdgeInsets(top: 12, left: 12, bottom: 12, right: 12))
    }

    private func updateMapButtons() {
        let theme = Theme.shared
        let expanded = expandedMap != nil
        mapButtonsDivider.backgroundColor = theme.border
        let mapControlSymbol = UIImage.SymbolConfiguration(pointSize: 16, weight: .regular)

        var zoom = UIButton.Configuration.plain()
        zoom.image = UIImage(systemName: expanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
        zoom.preferredSymbolConfigurationForImage = mapControlSymbol
        zoom.contentInsets = .zero
        zoom.baseForegroundColor = theme.text
        expandMapButton.configuration = zoom
        expandMapButton.accessibilityLabel = expanded ? "收起全屏地图" : "全屏放大地图"

        var lean = UIButton.Configuration.plain()
        lean.image = UIImage(systemName: "gyroscope")
        lean.preferredSymbolConfigurationForImage = mapControlSymbol
        lean.contentInsets = .zero
        lean.baseForegroundColor = showsLean ? .white : theme.text
        leanButton.configuration = lean
        leanButton.backgroundColor = showsLean ? theme.orange : .clear
        leanButton.accessibilityLabel = "轨迹倾角"
        leanButton.accessibilityValue = showsLean ? "开启" : "关闭"
        leanButton.accessibilityHint = hasTrackLean ? "显示或隐藏轨迹上的倾角读数" : "查看整趟骑行的倾角汇总"
        if showsLean { leanButton.accessibilityTraits.insert(.selected) }
        else { leanButton.accessibilityTraits.remove(.selected) }
    }

    private func updateLeanSummary() {
        leanSummary.isHidden = !showsLean || hasTrackLean || mapView.isHidden
        guard !leanSummary.isHidden else { return }
        let peak = String(format: "%.0f°", record.maxLean)
        let left = String(format: "%.0f°", record.maxLeftLean)
        let right = String(format: "%.0f°", record.maxRightLean)
        let sides = record.maxLeftLean > 0 || record.maxRightLean > 0 ? " · 左 \(left) / 右 \(right)" : ""
        leanSummaryLabel.text = "本次最大 \(peak)\(sides)\n此记录没有逐点倾角，只显示全程汇总。"
    }

    @objc private func toggleExpandedMap() {
        if let expandedMap {
            expandedMap.dismiss(animated: true) { [weak self] in
                guard let self, self.mapPanel.superview !== self.mapCard else { return }
                self.restoreCompactMap()
            }
            return
        }
        guard !mapView.isHidden, presentedViewController == nil, view.window != nil else { return }
        let camera = mapView.camera
        let host = RideExpandedMapHost()
        host.modalPresentationStyle = .fullScreen
        host.view.backgroundColor = Theme.shared.background
        host.onDismiss = { [weak self] in self?.restoreCompactMap() }
        expandedMap = host
        mapPanel.removeFromSuperview()
        host.view.addSubview(mapPanel)
        mapPanel.translatesAutoresizingMaskIntoConstraints = false
        let safe = host.view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            mapPanel.topAnchor.constraint(equalTo: safe.topAnchor),
            mapPanel.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 12),
            mapPanel.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -12),
            mapPanel.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -8)
        ])
        updateMapButtons()
        present(host, animated: true) { [weak self] in
            self?.mapView.setCamera(camera, animated: false)
            self?.scheduleLeanRefresh()
        }
    }

    private func restoreCompactMap() {
        let camera = mapView.camera
        expandedMap = nil
        mountCompactMap()
        updateMapButtons()
        view.layoutIfNeeded()
        mapView.setCamera(camera, animated: false)
        scheduleLeanRefresh()
    }

    private func makeRouteControls() -> UIView {
        timelineButton.setTitle("骑行时间线", for: .normal)
        timelineButton.setImage(UIImage(systemName: "clock.arrow.circlepath"), for: .normal)
        timelineButton.addTarget(self, action: #selector(openTimeline), for: .touchUpInside)
        navigateButton.setTitle("去这里", for: .normal)
        navigateButton.setImage(UIImage(systemName: "location"), for: .normal)
        navigateButton.addTarget(self, action: #selector(pickDestination), for: .touchUpInside)
        timelineButton.rd_style(.secondary)
        navigateButton.rd_style(.primary)
        let buttons = routeButtons
        [timelineButton, navigateButton].forEach { buttons.addArrangedSubview($0) }
        buttons.distribution = .fillEqually
        buttons.spacing = GlassDesign.small
        let sliderHeight = replaySlider.heightAnchor.constraint(greaterThanOrEqualToConstant: GlassDesign.minimumTarget)
        sliderHeight.priority = .defaultHigh
        sliderHeight.isActive = true
        replaySlider.minimumValue = 0
        replaySlider.maximumValue = Float(max(1, replayPoints.count - 1))
        replaySlider.accessibilityLabel = "沿轨迹回放"
        replaySlider.addTarget(self, action: #selector(showReplayPoint), for: .valueChanged)
        replaySlider.isHidden = replayPoints.count < 2
        replayLabel.isHidden = replayPoints.count < 2
        replayLabel.text = hasTrackLean ? "拖动进度条，查看该处速度、海拔和倾角" : "拖动进度条，查看该处速度与海拔"
        replayLabel.numberOfLines = 0
        replayLabel.textAlignment = .center
        secondaryLabels.append(replayLabel)
        let stack = UIStackView(arrangedSubviews: [replayLabel, replaySlider, buttons])
        stack.axis = .vertical
        stack.spacing = 4
        let card = UIView.rd_card(radius: Theme.mediumRadius)
        card.rd_fill(with: stack, insets: UIEdgeInsets(top: 8, left: 14, bottom: 8, right: 14))
        routeControlsCard = card
        return card
    }

    private func makeDataValueLabel() -> UILabel {
        let label = UIView.rd_label("", size: 20, weight: .bold)
        dataValueLabels.append(label)
        return label
    }

    private func makeSeparator() -> UIView {
        let line = UIView()
        line.backgroundColor = Theme.shared.border
        line.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            line.heightAnchor.constraint(equalToConstant: 1.0 / UIScreen.main.scale)
        ])
        separatorViews.append(line)
        return line
    }

    private func dataRow(icon: String, title: String, value: UILabel, unit: String,
                         overrideUnitLabel: UILabel? = nil) -> UIView {
        let iconView = UIImageView(image: UIImage(systemName: icon))
        iconView.contentMode = .scaleAspectFit
        dataIconViews.append(iconView)

        let nameLabel = UIView.rd_label(title, size: 15, weight: .semibold)
        secondaryLabels.append(nameLabel)
        let left = UIStackView(arrangedSubviews: [iconView, nameLabel])
        left.axis = .horizontal
        left.alignment = .center
        left.spacing = 10

        let unitLabel = overrideUnitLabel ?? UIView.rd_label(unit, size: 13, weight: .semibold,
                                                             color: Theme.shared.secondaryText)
        if !secondaryLabels.contains(where: { $0 === unitLabel }) { secondaryLabels.append(unitLabel) }
        let right = UIStackView(arrangedSubviews: [value, unitLabel])
        right.axis = .horizontal
        right.alignment = .firstBaseline
        right.spacing = 2

        let row = UIStackView(arrangedSubviews: [left, right])
        row.axis = .horizontal
        row.alignment = .center
        row.distribution = .equalSpacing
        row.isLayoutMarginsRelativeArrangement = true
        row.layoutMargins = UIEdgeInsets(top: 14, left: 0, bottom: 14, right: 0)
        NSLayoutConstraint.activate([
            iconView.widthAnchor.constraint(equalToConstant: 20),
            iconView.heightAnchor.constraint(equalToConstant: 20)
        ])
        return row
    }

    /// 最大倾斜角行：主数值 + 左倾/右倾分列卡片。
    private func leanRow() -> UIView {
        let top = dataRow(icon: "gyroscope", title: "最大倾斜角", value: maxLeanLabel, unit: "°")
        let details = UIStackView(arrangedSubviews: [
            leanColumn(title: "左倾", value: leftLeanLabel),
            leanColumn(title: "右倾", value: rightLeanLabel)
        ])
        details.axis = .horizontal
        details.distribution = .fillEqually
        details.spacing = 12

        let stack = UIStackView(arrangedSubviews: [top, details])
        stack.axis = .vertical
        stack.spacing = 8
        return stack
    }

    private func leanColumn(title: String, value: UILabel) -> UIView {
        let caption = UIView.rd_label(title, size: 12, color: Theme.shared.secondaryText)
        secondaryLabels.append(caption)
        let column = UIStackView(arrangedSubviews: [caption, value])
        column.axis = .vertical
        column.alignment = .center
        column.spacing = 4
        column.rd_applyCardStyle(radius: GlassDesign.controlRadius, role: .inset)
        column.isLayoutMarginsRelativeArrangement = true
        column.layoutMargins = UIEdgeInsets(top: 12, left: 8, bottom: 12, right: 8)
        return column
    }

    private func chartCardContent(title: String, unit: String, fractionDigits: Int, chart: ChartView,
                                  overrideUnitLabel: UILabel? = nil) -> UIView {
        let titleLabel = UIView.rd_label(title, size: 15, weight: .bold)
        chartTitleLabels.append(titleLabel)
        let unitLabel = overrideUnitLabel ?? UIView.rd_label(unit, size: 14, weight: .semibold)
        if !chartTitleLabels.contains(where: { $0 === unitLabel }) { chartTitleLabels.append(unitLabel) }
        unitLabel.rd_useFont(size: GlassDesign.body, weight: .semibold, monospaced: true)
        unitLabel.textAlignment = .right
        unitLabel.isAccessibilityElement = false
        chart.unit = unit
        chart.fractionDigits = fractionDigits
        chart.accessibilityLabel = title
        chart.onReadingChanged = { [weak chart, weak unitLabel] reading in
            unitLabel?.text = reading ?? chart?.unit ?? unit
        }
        // 先判断手势方向：横滑读数，竖滑失败后由 ScrollView 接管。
        scrollView.panGestureRecognizer.require(toFail: chart.scrubGesture)
        let header = UIStackView(arrangedSubviews: [titleLabel, unitLabel])
        header.axis = .horizontal
        header.alignment = .center
        header.distribution = .equalSpacing

        let stack = UIStackView(arrangedSubviews: [header, chart])
        stack.axis = .vertical
        stack.spacing = 12
        NSLayoutConstraint.activate([
            chart.heightAnchor.constraint(equalToConstant: 120)
        ])
        return stack
    }

    private func setupInteractions() {
        backButton.addTarget(self, action: #selector(closeDetail), for: .touchUpInside)
        shareButton.addTarget(self, action: #selector(shareData(_:)), for: .touchUpInside)
        backToListButton.addTarget(self, action: #selector(closeDetail), for: .touchUpInside)
        shareDataButton.addTarget(self, action: #selector(shareData(_:)), for: .touchUpInside)
        deleteRecordButton.addTarget(self, action: #selector(deleteRecord), for: .touchUpInside)
    }

    // MARK: - 数据填充与轨迹回放

    private func configureRecord() {
        let units = SettingsStore.shared.unitSystem
        dateMainLabel.text = "\(record.formattedDate) 骑行"
        dateSubLabel.text = Self.subDateFormatter.string(from: record.date)
        vehicleNameLabel.text = record.vehicleName
        distanceValueLabel.text = units.formattedDistance(record.distance)
        distanceUnitLabel.text = units.distanceUnit
        averageSpeedUnitLabel.text = units.speedUnit
        maxSpeedUnitLabel.text = units.speedUnit
        speedChartUnitLabel.text = units.speedUnit

        let values = [
            "\(record.durationMinutes)",
            units.formattedSpeed(record.averageSpeed),
            units.formattedSpeed(record.maxSpeed),
            String(format: "%.2f", record.maxG),
            "\(Int(record.maxAltitude.rounded()))",
            "+\(Int(record.elevationGain.rounded()))",
            descentText
        ]
        zip(dataValueLabels, values).forEach { $0.0.text = $0.1 }

        maxLeanLabel.text = "\(Int(record.maxLean.rounded()))"
        leftLeanLabel.text = "\(Int(record.maxLeftLean.rounded()))°"
        rightLeanLabel.text = "\(Int(record.maxRightLean.rounded()))°"

        speedChart.unit = units.speedUnit
        speedChart.values = record.speeds.map(units.speed)
        altitudeChart.values = record.altitudes
        renderRoute()
    }

    private func renderRoute() {
        let segments = RideRoute.segments(record.track)
        let places = destinations()
        let coordinates = replayPoints.map(coordinate) + places.map { coordinate($0.1) }
        mapView.removeOverlays(mapView.overlays)
        mapView.removeAnnotations(mapView.annotations)
        leanAnnotations.removeAll()
        pendingRouteFit = nil
        mapButtons.isHidden = coordinates.isEmpty
        mapView.isHidden = coordinates.isEmpty
        updateLeanSummary()
        mapHintLabel.isHidden = !coordinates.isEmpty
        navigateButton.isEnabled = !places.isEmpty
        for segment in segments where segment.count >= 2 {
            let coords = segment.map(coordinate)
            mapView.addOverlay(MKPolyline(coordinates: coords, count: coords.count))
        }
        for (title, point) in places {
            let pin = MKPointAnnotation()
            pin.title = title
            pin.coordinate = coordinate(point)
            mapView.addAnnotation(pin)
        }
        let mapPoints = coordinates.map { MKMapPoint($0) }
        guard let first = mapPoints.first else { return }
        let bounds = mapPoints.dropFirst().reduce(MKMapRect(x: first.x, y: first.y, width: 1, height: 1)) { rect, point in
            rect.union(MKMapRect(x: point.x, y: point.y, width: 1, height: 1))
        }
        let minSpan = 200 * MKMapPointsPerMeterAtLatitude(coordinates[0].latitude)
        let fitted = bounds.insetBy(dx: -max(0, minSpan - bounds.width) / 2, dy: -max(0, minSpan - bounds.height) / 2)
        pendingRouteFit = fitted
        fitRouteIfReady()
        scheduleLeanRefresh()
    }

    private func fitRouteIfReady() {
        guard let rect = pendingRouteFit, mapView.bounds.width > 94, mapView.bounds.height > 58 else { return }
        pendingRouteFit = nil
        mapView.setVisibleMapRect(rect, edgePadding: UIEdgeInsets(top: 32, left: 30, bottom: 26, right: 64), animated: false)
    }

    @objc private func leanDisplayChanged() {
        showsLean.toggle()
        updateMapButtons()
        updateLeanSummary()
        if showsLean { updateLeanAnnotations() }
        else {
            leanRefresh?.cancel()
            mapView.removeAnnotations(Array(leanAnnotations.values))
            leanAnnotations.removeAll()
        }
    }

    private func scheduleLeanRefresh() {
        guard showsLean, hasTrackLean else { return }
        leanRefresh?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.updateLeanAnnotations() }
        leanRefresh = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
    }

    private func updateLeanAnnotations() {
        guard showsLean, hasTrackLean, !mapView.isHidden, mapView.window != nil else { return }
        let rect = mapView.visibleMapRect
        guard rect.size.width > 0, rect.size.height > 0 else { return }
        var grid = RideLeanMapGrid(width: Double(mapView.bounds.width), height: Double(mapView.bounds.height))
        for (index, point) in replayPoints.enumerated() {
            guard let lean = point.lean else { continue }
            let position = MKMapPoint(coordinate(point))
            let x = (position.x - rect.origin.x) / rect.size.width
            let y = (position.y - rect.origin.y) / rect.size.height
            grid.add(index: index, lean: lean, x: x, y: y)
        }
        let visible = Set(grid.indices)
        for index in Array(leanAnnotations.keys) where !visible.contains(index) {
            if let annotation = leanAnnotations.removeValue(forKey: index) { mapView.removeAnnotation(annotation) }
        }
        for index in visible where leanAnnotations[index] == nil {
            let point = replayPoints[index]
            guard let lean = point.lean else { continue }
            let annotation = RideLeanMapAnnotation(coordinate: coordinate(point), label: lean.mapLabel)
            leanAnnotations[index] = annotation
            mapView.addAnnotation(annotation)
        }
    }

    private func coordinate(_ point: TrackPoint) -> CLLocationCoordinate2D {
        let display = RideRoute.gcj02(latitude: point.latitude, longitude: point.longitude)
        return CLLocationCoordinate2D(latitude: display.latitude, longitude: display.longitude)
    }

    private func destinations() -> [(String, TrackPoint)] {
        var points: [(String, TrackPoint)] = []
        if let first = replayPoints.first { points.append(("起点", first)) }
        if let last = replayPoints.last, last != replayPoints.first { points.append(("终点", last)) }
        points += (record.markers ?? []).filter { RideRoute.isValid($0.point) }.map { ($0.title, $0.point) }
        return points
    }

    @objc private func showReplayPoint() {
        let index = Int(replaySlider.value.rounded())
        guard replayPoints.indices.contains(index) else { return }
        show(point: replayPoints[index], recenter: false)
    }

    private func show(point: TrackPoint, recenter: Bool) {
        let location = coordinate(point)
        replayPin.coordinate = location
        replayPin.title = "回放位置"
        if !mapView.annotations.contains(where: { $0 === replayPin }) { mapView.addAnnotation(replayPin) }
        let time = point.timestamp.formatted(date: .omitted, time: .standard)
        let units = SettingsStore.shared.unitSystem
        replayLabel.text = "\(time) · \(units.formattedSpeed(point.speed, digits: 0)) \(units.speedUnit) · \(String(format: "%.0f", point.altitude)) m"
        if let lean = point.lean { replayLabel.text = (replayLabel.text ?? "") + " · " + lean.mapLabel }
        replayLabel.isHidden = false
        let mapPoint = MKMapPoint(location)
        if recenter {
            mapView.setRegion(MKCoordinateRegion(center: location, latitudinalMeters: 600, longitudinalMeters: 600), animated: true)
            let y = mapCard.convert(mapCard.bounds, to: contentStack).minY
            scrollView.setContentOffset(CGPoint(x: 0, y: max(0, y)), animated: true)
        } else if !mapView.visibleMapRect.contains(mapPoint) {
            mapView.setCenter(location, animated: false)
        }
    }

    @objc private func openTimeline() {
        let page = RideTimelineViewController(record: record)
        page.onPick = { [weak self] point in self?.show(point: point, recenter: true) }
        page.onChange = { [weak self] updated in
            self?.record = updated
            self?.renderRoute()
        }
        let nav = GlassNavigationController(rootViewController: page)
        present(nav, animated: true)
    }

    @objc private func pickDestination() {
        let alert = UIAlertController(title: "导航到哪个位置？", message: "完整线路请选择分享 GPX。更多地点可从骑行时间线打开。", preferredStyle: .actionSheet)
        for (name, point) in destinations().prefix(10) {
            alert.addAction(UIAlertAction(title: name, style: .default) { [weak self] _ in
                guard let self else { return }
                RideSharing.navigate(to: point, name: name, from: self, anchor: self.navigateButton)
            })
        }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        RideSharing.present(alert, from: self, anchor: navigateButton)
    }

    // MARK: - MKMapViewDelegate

    func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
        if let polyline = overlay as? MKPolyline {
            let renderer = MKPolylineRenderer(polyline: polyline)
            renderer.strokeColor = Theme.shared.orange
            renderer.lineWidth = 5
            renderer.lineCap = .round
            renderer.lineJoin = .round
            return renderer
        }
        return MKOverlayRenderer(overlay: overlay)
    }

    func mapView(_ mapView: MKMapView, regionDidChangeAnimated animated: Bool) {
        scheduleLeanRefresh()
    }

    func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
        if let lean = annotation as? RideLeanMapAnnotation {
            let identifier = "RideLeanMapAnnotation"
            let view = mapView.dequeueReusableAnnotationView(withIdentifier: identifier) as? RideLeanMapBadge
                ?? RideLeanMapBadge(annotation: lean, reuseIdentifier: identifier)
            view.annotation = lean
            view.setLabel(lean.label)
            return view
        }
        guard let point = annotation as? MKPointAnnotation else { return nil }
        let identifier = "RideEndpointAnnotation"
        let marker = mapView.dequeueReusableAnnotationView(withIdentifier: identifier) as? MKMarkerAnnotationView
            ?? MKMarkerAnnotationView(annotation: point, reuseIdentifier: identifier)
        marker.annotation = point
        marker.glyphText = point.title
        marker.markerTintColor = point.title == "起" ? Theme.shared.orange : .systemRed
        marker.canShowCallout = true
        return marker
    }

    // MARK: - 交互

    private var canSwipeBack: Bool {
        guard view.window != nil, presentedViewController == nil, transitionCoordinator == nil,
              !isBeingDismissed, !isMovingFromParent else { return false }
        if let navigationController {
            return navigationController.topViewController === self &&
                (navigationController.viewControllers.count > 1 || navigationController.presentingViewController != nil)
        }
        return presentingViewController != nil
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === backSwipe else { return true }
        let velocity = backSwipe.velocity(in: view)
        return canSwipeBack && velocity.x > abs(velocity.y)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard gestureRecognizer === backSwipe else { return true }
        // Leave map swipes and slider drags alone, even when they start near the edge.
        var hitView = touch.view
        while let target = hitView, target !== view {
            if target === mapView || target is UIControl { return false }
            hitView = target.superview
        }
        return true
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === backSwipe else { return false }
        if other === scrollView.panGestureRecognizer || other === navigationController?.interactivePopGestureRecognizer {
            return true
        }
        // Prefer the detail's close route at the edge without changing any nav recognizer's delegate.
        if #available(iOS 26.0, *), other === navigationController?.interactiveContentPopGestureRecognizer {
            return true
        }
        return false
    }

    @objc private func handleBackSwipe(_ gesture: UIScreenEdgePanGestureRecognizer) {
        guard gesture.state == .ended, canSwipeBack,
              gesture.translation(in: view).x >= GlassDesign.minimumTarget else { return }
        closeDetail()
    }

    @objc private func closeDetail() {
        let tab = resolvedTabBarController()
        if let navigationController, navigationController.viewControllers.count > 1 {
            navigationController.popViewController(animated: true)
        } else {
            dismiss(animated: true)
        }
        // 无论 push 还是 present，返回后都切到记录 Tab。
        tab?.selectedIndex = 1
    }

    @objc private func deleteRecord() {
        if RideRecorder.shared.currentRideID == record.id {
            let alert = UIAlertController(title: "不能删除当前骑行",
                                          message: "正在记录或等待恢复的骑行不能删除。",
                                          preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "知道了", style: .default))
            present(alert, animated: true)
            return
        }
        let alert = UIAlertController(title: "删除这条骑行记录？",
                                      message: "删除后无法恢复，完整轨迹和统计数据都会被移除。",
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "删除", style: .destructive) { [weak self] _ in
            guard let self else { return }
            guard RideStore.shared.delete(recordID: self.record.id) > 0 else {
                let failure = UIAlertController(title: "删除失败", message: "请稍后重试。", preferredStyle: .alert)
                failure.addAction(UIAlertAction(title: "知道了", style: .default))
                self.present(failure, animated: true)
                return
            }
            self.closeDetail()
        })
        present(alert, animated: true)
    }

    @objc private func shareData(_ sender: UIButton) {
        let alert = UIAlertController(title: "分享骑行",
                                      message: "可导出 GPX、分享图片，或在高德里用采样途经点查看近似线路。",
                                      preferredStyle: .actionSheet)
        for (title, format) in [("导出 GPX 线路", RideSharing.Format.gpx), ("分享线路图片", .picture)] {
            let action = UIAlertAction(title: title, style: .default) { [weak self, weak sender] _ in
                guard let self, let sender else { return }
                RideSharing.choosePrivacy(for: format, record: self.record, from: self, anchor: sender)
            }
            action.isEnabled = RideRoute.segments(record.track).contains { $0.count >= 2 }
            alert.addAction(action)
        }
        let amapAction = UIAlertAction(title: "在高德地图显示线路", style: .default) { [weak self] _ in
            guard let self else { return }
            RideSharing.openInAmap(record: self.record, from: self)
        }
        amapAction.isEnabled = RideRoute.segments(record.track).contains { $0.count >= 2 }
        alert.addAction(amapAction)
        alert.addAction(UIAlertAction(title: "分享数据摘要", style: .default) { [weak self, weak sender] _ in
            guard let self, let sender else { return }
            self.shareText(from: sender)
        })
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        RideSharing.present(alert, from: self, anchor: sender)
    }

    private var descentText: String {
        record.descent.map { "\($0.estimated ? "≈" : "")\(String(format: "%.0f", $0.meters))" } ?? "—"
    }

    private func shareText(from anchor: UIView) {
        let units = SettingsStore.shared.unitSystem
        let summary = """
        RideDeck 骑行数据
        日期：\(record.formattedDate)
        车辆：\(record.vehicleName)
        里程：\(units.formattedDistance(record.distance, digits: 2)) \(units.distanceUnit)
        累计行驶时间：\(record.durationMinutes) min
        平均车速：\(units.formattedSpeed(record.averageSpeed)) \(units.speedUnit)
        最大倾斜角：\(Int(record.maxLean.rounded()))°（左 \(Int(record.maxLeftLean.rounded()))° / 右 \(Int(record.maxRightLean.rounded()))°）
        最大 G 值：\(String(format: "%.2f", record.maxG)) g
        最高海拔：\(Int(record.maxAltitude.rounded())) m
        累计爬升：\(Int(record.elevationGain.rounded())) m
        累计下降：\(descentText) m
        """
        RideSharing.share([summary], from: self, anchor: anchor)
    }

    /// 兼容 push / present / 嵌在 Nav 中的 present，找到承载的 TabBar。
    private func resolvedTabBarController() -> UITabBarController? {
        if let tabBarController { return tabBarController }
        if let tab = navigationController?.tabBarController { return tab }
        if let tab = presentingViewController?.tabBarController { return tab }
        return presentingViewController as? UITabBarController
    }

    // MARK: - 主题

    @objc private func themeChanged() { applyTheme() }
    @objc private func settingsChanged() { configureRecord() }

    private func applyTheme() {
        let theme = Theme.shared
        view.backgroundColor = theme.background
        headerView.rd_applyCardStyle(radius: 0, role: .backdrop)
        titleLabel.textColor = theme.text

        mapCard.rd_applyCardStyle(radius: GlassDesign.insetRadius)
        [heroCard, dataCard, speedCard, altitudeCard].forEach { $0.rd_applyCardStyle() }

        dateMainLabel.textColor = theme.text
        dateSubLabel.textColor = theme.lightText
        vehicleNameLabel.textColor = theme.text
        distanceValueLabel.textColor = theme.orange
        secondaryLabels.forEach { $0.textColor = theme.secondaryText }
        dataIconViews.forEach { $0.tintColor = theme.secondaryText }
        separatorViews.forEach { $0.backgroundColor = theme.border }
        chartTitleLabels.forEach { $0.textColor = theme.text }

        // 与原型一致：时间/速度绿，倾角/G 橙，海拔/爬升蓝。
        let dataColors: [UIColor] = [theme.green, theme.green, theme.green,
                                     theme.lean, theme.blue, theme.blue, theme.blue]
        zip(dataValueLabels, dataColors).forEach { $0.0.textColor = $0.1 }
        maxLeanLabel.textColor = theme.lean
        leftLeanLabel.textColor = theme.lean
        rightLeanLabel.textColor = theme.lean

        speedChart.lineColor = theme.green
        altitudeChart.lineColor = theme.chartBlue

        routeControlsCard?.rd_applyCardStyle(radius: GlassDesign.insetRadius)
        replaySlider.minimumTrackTintColor = theme.lean
        replaySlider.maximumTrackTintColor = theme.border
        mapView.tintColor = theme.orange
        leanSummaryLabel.textColor = theme.text
        mapHintLabel.textColor = theme.secondaryText
        expandedMap?.view.backgroundColor = theme.background
        updateMapButtons()
        mapView.overlays.compactMap { mapView.renderer(for: $0) as? MKPolylineRenderer }
            .forEach { $0.strokeColor = theme.orange }
    }
}


private final class RideExpandedMapHost: UIViewController {
    var onDismiss: (() -> Void)?

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        guard isBeingDismissed || presentingViewController == nil else { return }
        let handler = onDismiss
        onDismiss = nil
        handler?()
    }
}

private final class RideLeanMapAnnotation: NSObject, MKAnnotation {
    let coordinate: CLLocationCoordinate2D
    let label: String

    init(coordinate: CLLocationCoordinate2D, label: String) {
        self.coordinate = coordinate
        self.label = label
    }
}

private final class RideLeanMapBadge: MKAnnotationView {
    private let label = UILabel()

    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        isUserInteractionEnabled = false
        isAccessibilityElement = true
        displayPriority = .defaultLow
        collisionMode = .rectangle
        centerOffset = CGPoint(x: 0, y: -17)
        backgroundColor = .systemBackground
        layer.cornerRadius = GlassDesign.badgeRadius
        label.rd_useFont(size: GlassDesign.caption, weight: .semibold, monospaced: true, scaled: false)
        label.textAlignment = .center
        label.textColor = .label
        addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func setLabel(_ text: String) {
        label.text = text
        accessibilityLabel = "轨迹倾角：\(text)"
        let width = ceil(label.intrinsicContentSize.width) + 12
        bounds = CGRect(x: 0, y: 0, width: width, height: 22)
        label.frame = bounds
        layer.borderWidth = 1
        layer.borderColor = UIColor.separator.resolvedColor(with: traitCollection).cgColor
    }
}
