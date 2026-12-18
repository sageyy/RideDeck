import UIKit

/// 主页（爱车 Tab）：顶部连接胶囊 + 车型卡片 + 实时四宫格 + 投屏卡片 + 最近骑行。
/// 页面整体使用 Auto Layout，所有配色在 applyTheme() 中从 Theme.shared 重新读取。
final class HomeViewController: UIViewController {

    // MARK: - 顶部栏

    private let headerView = UIView()
    private let headerStack = UIStackView()
    private let connectionStack = UIStackView()
    private let vehicleHeading = UIStackView()
    private let castHeading = UIStackView()
    private let recentHeading = UIStackView()
    private let titleLabel = UIView.rd_label("RideDeck", size: GlassDesign.pageTitle, weight: .semibold)

    private let blePill = UIButton(type: .custom)
    private let bleIcon = UIImageView(image: BluetoothGlyph.image)
    private let bleLabel = UIView.rd_label("未连接", size: GlassDesign.caption, weight: .semibold)

    private let wifiPill = UIButton(type: .custom)
    private let wifiIcon = UIImageView(image: UIImage(systemName: "wifi"))
    private let wifiLabel = UIView.rd_label("未连接", size: GlassDesign.caption, weight: .semibold)

    // MARK: - 滚动内容

    private let scrollView = UIScrollView()
    private let contentStack = UIStackView()

    // MARK: - 车型卡片

    private let heroCard = UIView.rd_card()
    private let heroWatermark = UIView.rd_label("", size: GlassDesign.watermark, weight: .black, scaled: false)
    private let bikeNameLabel = UIView.rd_label("", size: GlassDesign.sectionTitle, weight: .semibold, lines: 0)
    private let switchButton = UIButton(type: .custom)
    private let bikeStage = UIView()
    private var bikeStageHeight: NSLayoutConstraint!
    private let silhouette = BikeSilhouetteView()
    private let bikeImageView = UIImageView()
    private static let lineArtStageHeight: CGFloat = 150
    private static let photoStageMaxHeight: CGFloat = 240
    private static let stageHorizontalInset = 2 * (GlassDesign.inset + GlassDesign.cardInset)
    private static let photoImageHorizontalInset: CGFloat = 20

    /// 卡片内容区宽度 = 屏幕宽度 - 页面左右 16pt - 卡片左右 20pt。
    /// 图片再左右各留 20pt；小屏按可用宽度收敛，大屏保留 240pt 上限。
    private var adaptivePhotoStageHeight: CGFloat {
        let safeWidth = view.safeAreaLayoutGuide.layoutFrame.width
        let screenWidth = safeWidth > 0 ? safeWidth : view.bounds.width
        let imageWidth = screenWidth - Self.stageHorizontalInset - Self.photoImageHorizontalInset * 2
        return min(Self.photoStageMaxHeight,
                   max(Self.lineArtStageHeight, imageWidth))
    }

    private let weather = HomeWeatherService()
    private let weatherRow = UIStackView()
    private let weatherIcon = UIImageView()
    private let weatherLabel = UIView.rd_label("正在定位天气…", size: 12, weight: .medium)
    private let weatherSourceButton = UIButton(type: .system)
    private var weatherTimer: Timer?
    private var homeIsVisible = false

    private let todayGrid = RDAdaptiveGrid()
    private let recentGrid = RDAdaptiveGrid()
    private let todaySpeedLabel = UIView.rd_label("0", size: 15, weight: .heavy)
    private let todayLeanLabel = UIView.rd_label("0", size: 15, weight: .heavy)
    private let todayDistanceLabel = UIView.rd_label("0.0", size: 15, weight: .heavy)

    // MARK: - 实时四宫格

    private let quickGrid = RDAdaptiveGrid()
    private let qaSpeedLabel = UIView.rd_label("0", size: 18, weight: .heavy)
    private let qaLeanLabel = UIView.rd_label("0", size: 18, weight: .heavy)
    private let qaGLabel = UIView.rd_label("0.00", size: 18, weight: .heavy)
    private let qaAltLabel = UIView.rd_label("0", size: 18, weight: .heavy)
    private var quickValueLabels: [UILabel] = []
    private var quickIcons: [UIImageView] = []
    private var secondaryLabels: [UILabel] = []

    // MARK: - 投屏卡片

    private let castCard = UIView.rd_card()
    private let castTitleLabel = UIView.rd_label("RideDeck 投屏", size: GlassDesign.sectionTitle, weight: .semibold)
    private let castStatusLabel = UIView.rd_label("未连接", size: 13, weight: .semibold, lines: 0)
    private let castHintLabel = UIView.rd_label(size: GlassDesign.caption, color: Theme.dynamicColor(\.secondary), lines: 0)
    private let castPreview = UIView()
    private let castActiveLabel = UIView.rd_label("CARPLAY ACTIVE", size: 15, weight: .heavy)
    private let castButton = UIButton(type: .custom)
    /// 从配置页返回主页后继续“一键启动”的引导。
    /// 启动时自动执行过一键启动后不再重复。
    private var didAutoStart = false
    /// 已经提示过的失败原因，避免同一错误重复弹窗。
    private var lastFailureMessage: String?

    // MARK: - 最近骑行

    private let recentCard = UIView.rd_card()
    private let recentMoreButton = UIButton(type: .custom)
    private let recentDistanceLabel = UIView.rd_label("0", size: 20, weight: .heavy)
    private let recentDurationLabel = UIView.rd_label("0", size: 20, weight: .heavy)
    private let recentMarkersLabel = UIView.rd_label("0", size: 20, weight: .heavy)
    private let recentRoute = RideRoutePreview()
    private let recentHint = UIView.rd_label("这辆车还没有骑行记录", size: 12)
    private var latestRide: RideRecord?

    // MARK: - 生命周期

    override func viewDidLoad() {
        super.viewDidLoad()
        setupHeader()
        setupScroll()
        buildHeroCard()
        buildQuickGrid()
        buildCastCard()
        buildRecentCard()

        [heroCard, quickGrid, castCard, recentCard].forEach { contentStack.addArrangedSubview($0) }
        setupInteractions()
        registerNotifications()

        applyTheme()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: false)
        refreshVehicle()
        InstrumentBluetoothService.shared.refresh()
        refreshConnections()
        refreshCarPlay()
        refreshRecent()
        refreshLive(with: RideRecorder.shared.snapshot)
        homeIsVisible = true
        recentRoute.setActive(true)
        syncWeatherVisibility()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        homeIsVisible = false
        recentRoute.setActive(false)
        weatherTimer?.invalidate()
        weatherTimer = nil
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        refreshCarPlay()
        guard SettingsStore.shared.autoStartOnLaunch, !didAutoStart else { return }
        didAutoStart = true
        DiagnosticLogStore.shared.append("[启动] 已开启“打开 App 自动启动”，0.8 秒后尝试连接")
        // 等 Tab 转场结束再启动，避免和首帧渲染抢资源。
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            self?.startOneTapFlow(automatic: true)
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        scrollView.rd_reserveDock(in: self)
        let width = view.safeAreaLayoutGuide.layoutFrame.width
        let largeType = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        let narrow = width < 350 || largeType
        let axis: NSLayoutConstraint.Axis = narrow ? .vertical : .horizontal
        if headerStack.axis != axis {
            headerStack.axis = axis
            headerStack.alignment = narrow ? .leading : .center
            headerStack.distribution = narrow ? .fill : .equalSpacing
        }
        let connectionAxis: NSLayoutConstraint.Axis = largeType && width < 420 ? .vertical : .horizontal
        if connectionStack.axis != connectionAxis {
            connectionStack.axis = connectionAxis
            connectionStack.alignment = connectionAxis == .vertical ? .leading : .center
        }
        for heading in [vehicleHeading, castHeading, recentHeading] {
            if heading.axis != axis {
                heading.axis = axis
                heading.alignment = narrow ? .leading : .center
            }
        }
        quickGrid.setColumns(GlassDesign.columns(width: max(0, width - 2 * GlassDesign.inset), preferred: 4, largeType: largeType))
        for grid in [todayGrid, recentGrid] {
            grid.setColumns(GlassDesign.columns(width: max(0, width - Self.stageHorizontalInset), preferred: 3, largeType: largeType))
        }
        if !bikeImageView.isHidden {
            let height = adaptivePhotoStageHeight
            if bikeStageHeight.constant != height { bikeStageHeight.constant = height }
        }
    }

    deinit {
        weatherTimer?.invalidate()
        NotificationCenter.default.removeObserver(self)
    }

    // MARK: - 页面搭建

    private func setupHeader() {
        view.addSubview(headerView)
        headerView.translatesAutoresizingMaskIntoConstraints = false
        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            headerView.topAnchor.constraint(equalTo: safe.topAnchor),
            headerView.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
            headerView.trailingAnchor.constraint(equalTo: safe.trailingAnchor)
        ])
        headerView.rd_applyCardStyle(radius: 0, role: .backdrop)

        let rightStack = connectionStack
        [blePill, wifiPill].forEach { rightStack.addArrangedSubview($0) }
        rightStack.axis = .horizontal
        rightStack.alignment = .center
        rightStack.spacing = GlassDesign.small
        headerStack.axis = .horizontal
        headerStack.alignment = .center
        headerStack.distribution = .equalSpacing
        headerStack.spacing = GlassDesign.small
        headerStack.addArrangedSubview(titleLabel)
        headerStack.addArrangedSubview(rightStack)
        headerView.rd_fill(with: headerStack, insets: UIEdgeInsets(top: GlassDesign.small, left: GlassDesign.inset,
                                                                  bottom: GlassDesign.small, right: GlassDesign.inset))
        NSLayoutConstraint.activate([
            blePill.heightAnchor.constraint(greaterThanOrEqualToConstant: GlassDesign.minimumTarget),
            wifiPill.heightAnchor.constraint(greaterThanOrEqualToConstant: GlassDesign.minimumTarget)
        ])

        configurePill(blePill, icon: bleIcon, label: bleLabel,
                      accessibilityName: "蓝牙", action: #selector(toggleBluetooth))
        configurePill(wifiPill, icon: wifiIcon, label: wifiLabel,
                      accessibilityName: "Wi-Fi", action: #selector(toggleWiFi))
    }

    /// 只显示图标和简短状态，连接类型由 VoiceOver 读出。
    private func configurePill(_ button: UIButton, icon: UIImageView, label: UILabel,
                               accessibilityName: String, action: Selector) {
        icon.contentMode = .scaleAspectFit
        let inner = UIStackView(arrangedSubviews: [icon, label])
        inner.axis = .horizontal
        inner.alignment = .center
        inner.spacing = 5
        inner.isUserInteractionEnabled = false
        button.addSubview(inner)
        inner.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            inner.leadingAnchor.constraint(equalTo: button.leadingAnchor, constant: 10),
            inner.trailingAnchor.constraint(equalTo: button.trailingAnchor, constant: -10),
            inner.topAnchor.constraint(equalTo: button.topAnchor, constant: 6),
            inner.bottomAnchor.constraint(equalTo: button.bottomAnchor, constant: -6),
            icon.widthAnchor.constraint(equalToConstant: 16),
            icon.heightAnchor.constraint(equalToConstant: 16)
        ])
        button.accessibilityLabel = accessibilityName
        button.addTarget(self, action: action, for: .touchUpInside)
    }

    private func setupScroll() {
        scrollView.contentInsetAdjustmentBehavior = .always
        view.addSubview(scrollView)
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: headerView.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        contentStack.axis = .vertical
        contentStack.spacing = GlassDesign.inset
        scrollView.addSubview(contentStack)
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            contentStack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: 4),
            contentStack.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor, constant: GlassDesign.inset),
            contentStack.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor, constant: -GlassDesign.inset),
            contentStack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -GlassDesign.inset),
            contentStack.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor, constant: -2 * GlassDesign.inset)
        ])
    }

    /// 车型卡片：车型名、当前位置天气、车型图和当前车辆的今日骑行汇总。
    private func buildHeroCard() {
        heroWatermark.alpha = 0.04
        heroCard.addSubview(heroWatermark)
        heroWatermark.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            heroWatermark.topAnchor.constraint(equalTo: heroCard.topAnchor, constant: 8),
            heroWatermark.leadingAnchor.constraint(equalTo: heroCard.leadingAnchor, constant: 20)
        ])

        let picker = vehicleHeading
        picker.axis = .horizontal
        picker.alignment = .center
        picker.spacing = 8
        bikeNameLabel.lineBreakMode = .byWordWrapping
        picker.addArrangedSubview(bikeNameLabel)

        switchButton.setTitle("切换车辆  ›", for: .normal)
        switchButton.rd_style(.secondary, size: GlassDesign.caption)
        switchButton.setContentHuggingPriority(.required, for: .horizontal)
        switchButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        picker.addArrangedSubview(switchButton)

        silhouette.translatesAutoresizingMaskIntoConstraints = false
        bikeImageView.translatesAutoresizingMaskIntoConstraints = false
        bikeImageView.contentMode = .scaleAspectFit
        bikeImageView.clipsToBounds = true
        bikeImageView.layer.cornerRadius = Theme.smallRadius
        bikeStage.addSubview(silhouette)
        bikeStage.addSubview(bikeImageView)
        bikeStageHeight = bikeStage.heightAnchor.constraint(equalToConstant: Self.lineArtStageHeight)
        NSLayoutConstraint.activate([
            bikeStageHeight,
            silhouette.leadingAnchor.constraint(equalTo: bikeStage.leadingAnchor),
            silhouette.trailingAnchor.constraint(equalTo: bikeStage.trailingAnchor),
            silhouette.topAnchor.constraint(equalTo: bikeStage.topAnchor),
            silhouette.bottomAnchor.constraint(equalTo: bikeStage.bottomAnchor),
            bikeImageView.leadingAnchor.constraint(equalTo: bikeStage.leadingAnchor,
                                                   constant: Self.photoImageHorizontalInset),
            bikeImageView.trailingAnchor.constraint(equalTo: bikeStage.trailingAnchor,
                                                    constant: -Self.photoImageHorizontalInset),
            bikeImageView.topAnchor.constraint(equalTo: bikeStage.topAnchor),
            bikeImageView.bottomAnchor.constraint(equalTo: bikeStage.bottomAnchor)
        ])

        buildWeatherRow()
        let today = buildTodaySummary()

        let stack = UIStackView(arrangedSubviews: [picker, weatherRow, bikeStage, today])
        stack.axis = .vertical
        stack.spacing = 14
        stack.setCustomSpacing(6, after: picker)
        stack.setCustomSpacing(6, after: weatherRow)
        heroCard.rd_fill(with: stack, insets: UIEdgeInsets(top: GlassDesign.cardInset, left: GlassDesign.cardInset, bottom: GlassDesign.cardInset, right: GlassDesign.cardInset))
        heroWatermark.accessibilityElementsHidden = true
    }

    private func buildWeatherRow() {
        weatherIcon.contentMode = .scaleAspectFit
        let iconHeight = weatherIcon.heightAnchor.constraint(equalToConstant: 15)
        let sourceHeight = weatherSourceButton.heightAnchor.constraint(equalToConstant: GlassDesign.minimumTarget)
        let sourceWidth = weatherSourceButton.widthAnchor.constraint(equalToConstant: GlassDesign.minimumTarget)
        // 允许 UIStackView 折叠天气行以及尚未显示的来源按钮。
        [iconHeight, sourceHeight, sourceWidth].forEach { $0.priority = UILayoutPriority(999) }
        NSLayoutConstraint.activate([weatherIcon.widthAnchor.constraint(equalToConstant: 15), iconHeight, sourceHeight, sourceWidth])

        weatherSourceButton.setImage(UIImage(systemName: "info.circle"), for: .normal)
        weatherSourceButton.rd_style(.quiet, size: GlassDesign.caption)
        weatherLabel.numberOfLines = 0
        weatherSourceButton.accessibilityLabel = "天气数据来源"
        weatherSourceButton.addTarget(self, action: #selector(openWeatherSource), for: .touchUpInside)
        [weatherIcon, weatherLabel, UIView(), weatherSourceButton].forEach { weatherRow.addArrangedSubview($0) }
        weatherRow.axis = .horizontal
        weatherRow.alignment = .center
        weatherRow.spacing = 5
        weatherRow.isHidden = !SettingsStore.shared.homeWeatherEnabled
        weather.onChange = { [weak self] state in self?.applyWeather(state) }
        applyWeather(weather.state)
    }

    private func buildTodaySummary() -> UIStackView {
        let heading = UIView.rd_label("今日骑行", size: 13, weight: .semibold)
        heading.accessibilityTraits.insert(.header)
        secondaryLabels.append(heading)
        let columns = todayGrid
        columns.gridSpacing = GlassDesign.small
        columns.setItems([
            todayTile(title: "最高时速", value: todaySpeedLabel, unit: "km/h"),
            todayTile(title: "最大倾角", value: todayLeanLabel, unit: "°"),
            todayTile(title: "总里程", value: todayDistanceLabel, unit: "km")
        ], columns: 3)
        let summary = UIStackView(arrangedSubviews: [heading, columns])
        summary.axis = .vertical
        summary.spacing = 8
        return summary
    }

    private func todayTile(title: String, value: UILabel, unit: String) -> UIView {
        let caption = UIView.rd_label(title, size: 12, weight: .medium)
        caption.textAlignment = .center
        caption.numberOfLines = 0
        secondaryLabels.append(caption)

        value.rd_useFont(size: GlassDesign.sectionTitle, weight: .bold, monospaced: true)
        value.adjustsFontSizeToFitWidth = true
        value.minimumScaleFactor = 0.6
        value.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let reading = valueStack(value, unit: unit, unitSize: 10)
        reading.arrangedSubviews.last?.setContentCompressionResistancePriority(.required, for: .horizontal)

        let tile = UIStackView(arrangedSubviews: [caption, reading])
        tile.axis = .vertical
        tile.alignment = .center
        tile.spacing = 4
        tile.isLayoutMarginsRelativeArrangement = true
        tile.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 8, leading: 4, bottom: 8, trailing: 4)
        tile.rd_applyCardStyle(radius: GlassDesign.controlRadius, role: .inset)
        NSLayoutConstraint.activate([
            caption.widthAnchor.constraint(equalTo: tile.layoutMarginsGuide.widthAnchor),
            reading.widthAnchor.constraint(lessThanOrEqualTo: tile.layoutMarginsGuide.widthAnchor)
        ])
        return tile
    }

    /// 数字 + 小号单位（baseline 对齐）。
    private func valueStack(_ value: UILabel, unit: String, unitSize: CGFloat = 12) -> UIStackView {
        let unitLabel = UIView.rd_label(unit, size: unitSize, weight: .medium,
                                        color: Theme.shared.secondaryText)
        secondaryLabels.append(unitLabel)
        let stack = UIStackView(arrangedSubviews: [value, unitLabel])
        stack.axis = .horizontal
        stack.alignment = .firstBaseline
        stack.spacing = 2
        return stack
    }

    /// 四宫格：速度绿 / 倾角橙 / G 值 / 海拔蓝。
    private func buildQuickGrid() {
        let cells = [
            quickCell(iconName: "bolt.fill", value: qaSpeedLabel, unit: "km/h", caption: "速度"),
            quickCell(iconName: "gyroscope", value: qaLeanLabel, unit: "°", caption: "倾角"),
            quickCell(iconName: "waveform.path.ecg", value: qaGLabel, unit: "g", caption: "G 值"),
            quickCell(iconName: "mountain.2.fill", value: qaAltLabel, unit: "m", caption: "海拔")
        ]
        quickGrid.setItems(cells, columns: 4)
    }

    private func quickCell(iconName: String, value: UILabel, unit: String, caption: String) -> UIView {
        let card = UIView.rd_card(radius: GlassDesign.insetRadius)
        let icon = UIImageView(image: UIImage(systemName: iconName))
        icon.contentMode = .scaleAspectFit
        quickIcons.append(icon)
        quickValueLabels.append(value)

        let captionLabel = UIView.rd_label(caption, size: 11, weight: .medium,
                                           color: Theme.shared.secondaryText)
        secondaryLabels.append(captionLabel)

        value.rd_useFont(size: GlassDesign.sectionTitle, weight: .semibold, monospaced: true)
        value.adjustsFontSizeToFitWidth = true
        value.minimumScaleFactor = 0.65
        value.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let reading = valueStack(value, unit: unit, unitSize: 11)
        reading.arrangedSubviews.last?.setContentCompressionResistancePriority(.required, for: .horizontal)
        let stack = UIStackView(arrangedSubviews: [icon, reading, captionLabel])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 8
        card.rd_fill(with: stack, insets: UIEdgeInsets(top: 16, left: 4, bottom: 16, right: 4))
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: 24),
            icon.heightAnchor.constraint(equalToConstant: 24),
            reading.widthAnchor.constraint(lessThanOrEqualTo: stack.widthAnchor)
        ])
        return card
    }

    /// 高频操作紧跟标题；只有连上后才占用画面预览的空间。
    private func buildCastCard() {
        let titleStack = UIStackView()
        titleStack.axis = .horizontal
        titleStack.alignment = .center
        titleStack.spacing = 8
        let titleIcon = UIImageView(image: UIImage(systemName: "airplayvideo"))
        titleIcon.contentMode = .scaleAspectFit
        titleIcon.tintColor = Theme.shared.orange
        titleStack.addArrangedSubview(titleIcon)
        titleStack.addArrangedSubview(castTitleLabel)
        NSLayoutConstraint.activate([
            titleIcon.widthAnchor.constraint(equalToConstant: 20),
            titleIcon.heightAnchor.constraint(equalToConstant: 20)
        ])

        let header = castHeading
        [titleStack, castStatusLabel].forEach { header.addArrangedSubview($0) }
        castTitleLabel.numberOfLines = 0
        header.axis = .horizontal
        header.alignment = .center
        header.distribution = .equalSpacing

        castPreview.rd_applyCardStyle(radius: GlassDesign.insetRadius, role: .media)
        castPreview.layer.cornerCurve = .continuous
        castPreview.layer.cornerRadius = GlassDesign.insetRadius
        castPreview.clipsToBounds = true
        castPreview.isHidden = true
        castHintLabel.isHidden = true

        // 字距 3pt，贴近原型 letter-spacing: 3px。
        let activeText = NSAttributedString(string: "CARPLAY ACTIVE",
                                            attributes: [.kern: 3,
                                                         .foregroundColor: UIColor.white])
        castActiveLabel.attributedText = activeText
        castActiveLabel.textAlignment = .center
        castActiveLabel.numberOfLines = 0
        castPreview.addSubview(castActiveLabel)
        castActiveLabel.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            castActiveLabel.centerXAnchor.constraint(equalTo: castPreview.centerXAnchor),
            castActiveLabel.centerYAnchor.constraint(equalTo: castPreview.centerYAnchor),
            castActiveLabel.widthAnchor.constraint(lessThanOrEqualTo: castPreview.widthAnchor, constant: -2 * GlassDesign.small)
        ])

        castButton.setTitle("一键启动", for: .normal)
        castButton.rd_style(.primary)
        castButton.setImage(UIImage(systemName: "bolt.fill"), for: .normal)
        castButton.imageEdgeInsets = UIEdgeInsets(top: 0, left: -6, bottom: 0, right: 6)
        castButton.addTarget(self, action: #selector(startOneTap), for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [header, castButton, castHintLabel, castPreview])
        stack.axis = .vertical
        stack.spacing = GlassDesign.gap
        let inset = GlassDesign.inset
        castCard.rd_fill(with: stack, insets: UIEdgeInsets(top: inset, left: inset, bottom: inset, right: inset))
        // 保留连线后的预览高度；隐藏时允许 UIStackView 将预览区折叠为 0。
        let previewHeight = castPreview.heightAnchor.constraint(equalToConstant: 150)
        previewHeight.priority = UILayoutPriority(999)
        NSLayoutConstraint.activate([
            previewHeight,
            castButton.heightAnchor.constraint(greaterThanOrEqualToConstant: GlassDesign.Focus.controlSize)
        ])
    }

    /// 最近骑行卡片：点击卡片查看该车最近一趟，「全部记录」跳到记录 Tab。
    private func buildRecentCard() {
        let header = recentHeading
        header.axis = .horizontal
        header.alignment = .center
        header.spacing = GlassDesign.small
        header.distribution = .equalSpacing
        header.addArrangedSubview(UIView.rd_label("最近骑行", size: GlassDesign.sectionTitle, weight: .semibold, lines: 0))
        header.addArrangedSubview(recentMoreButton)
        recentMoreButton.setTitle("全部记录  ›", for: .normal)
        recentMoreButton.rd_style(.quiet, size: GlassDesign.caption)
        recentMoreButton.addTarget(self, action: #selector(showRecords), for: .touchUpInside)

        let stats = recentGrid
        stats.setItems([
            statCell(value: recentDistanceLabel, unit: "km", caption: "里程"),
            statCell(value: recentDurationLabel, unit: "min", caption: "时长"),
            statCell(value: recentMarkersLabel, unit: "个", caption: "地点标记")
        ], columns: 3)

        recentHint.numberOfLines = 0
        secondaryLabels.append(recentHint)
        let thumbnailHeight = recentRoute.heightAnchor.constraint(equalToConstant: 124)
        thumbnailHeight.priority = UILayoutPriority(999)
        thumbnailHeight.isActive = true
        let stack = UIStackView(arrangedSubviews: [header, recentRoute, recentHint, stats])
        stack.axis = .vertical
        stack.spacing = 16
        recentCard.rd_fill(with: stack, insets: UIEdgeInsets(top: GlassDesign.cardInset, left: GlassDesign.cardInset, bottom: GlassDesign.cardInset, right: GlassDesign.cardInset))
    }

    private func statCell(value: UILabel, unit: String, caption: String) -> UIView {
        let captionLabel = UIView.rd_label(caption, size: 12, color: Theme.shared.secondaryText)
        secondaryLabels.append(captionLabel)
        let cell = UIStackView(arrangedSubviews: [valueStack(value, unit: unit, unitSize: 12), captionLabel])
        cell.axis = .vertical
        cell.alignment = .center
        cell.spacing = 4
        return cell
    }

    // MARK: - 交互与通知

    private func setupInteractions() {
        switchButton.addTarget(self, action: #selector(switchVehicle), for: .touchUpInside)
        recentCard.isUserInteractionEnabled = true
        recentCard.addGestureRecognizer(UITapGestureRecognizer(target: self,
                                                               action: #selector(showRecentRide)))
    }

    private func registerNotifications() {
        [Notification.Name.rideDeckThemeChanged,
         .rideDeckSettingsChanged,
         .rideSnapshotDidUpdate,
         .carPlayStatusChanged,
         .carPlayDidFail,
         .instrumentStatusChanged,
         .rideRecordsChanged,
         .rideLocationChanged,
         UIApplication.didBecomeActiveNotification,
         UIApplication.significantTimeChangeNotification].forEach {
            NotificationCenter.default.addObserver(self, selector: #selector(handle(_:)), name: $0, object: nil)
        }
    }

    @objc private func handle(_ notification: Notification) {
        switch notification.name {
        case .rideDeckThemeChanged:
            applyTheme()
        case .rideDeckSettingsChanged:
            if (notification.object as? String) == SettingsStore.homeWeatherKey { syncWeatherVisibility() }
        case .rideSnapshotDidUpdate:
            guard homeIsVisible, UIApplication.shared.applicationState == .active else { return }
            refreshLive(with: (notification.object as? RideSnapshot) ?? RideRecorder.shared.snapshot)
        case .carPlayStatusChanged:
            refreshCarPlay()
        case .carPlayDidFail:
            refreshCarPlay()
            if let message = notification.object as? String { presentFailureLater(message) }
        case .instrumentStatusChanged:
            refreshConnections()
            refreshCarPlay()
        case .rideRecordsChanged:
            guard homeIsVisible else { return }
            refreshRecent()
            refreshToday()
        case .rideLocationChanged:
            refreshWeather()
        case UIApplication.didBecomeActiveNotification, UIApplication.significantTimeChangeNotification:
            guard homeIsVisible else { return }
            InstrumentBluetoothService.shared.refresh()
            if notification.name == UIApplication.didBecomeActiveNotification {
                recentRoute.retryMap()
                refreshLive(with: RideRecorder.shared.snapshot)
            }
            refreshToday()
            refreshWeather()
        default:
            break
        }
    }

    /// 会话在几十秒后才失败（例如等不到 iPhone 回连）时也要给出提示，而不是只改状态文字。
    private func presentFailureLater(_ message: String) {
        guard !message.isEmpty, message != lastFailureMessage else { return }
        lastFailureMessage = message
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self, self.view.window != nil, self.presentedViewController == nil else { return }
            self.presentStartFailure(message)
        }
    }

    @objc private func openWeatherSource() {
        let alert = UIAlertController(title: "天气数据来源",
                                      message: "天气数据由 Open-Meteo 提供，采用 CC BY 4.0 许可。RideDeck 将天气描述译为中文，温度按整数显示。",
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "访问 Open-Meteo", style: .default) { _ in
            UIApplication.shared.open(HomeWeatherService.attributionURL)
        })
        alert.addAction(UIAlertAction(title: "查看 CC BY 4.0 许可", style: .default) { _ in
            UIApplication.shared.open(HomeWeatherService.licenseURL)
        })
        alert.addAction(UIAlertAction(title: "关闭", style: .cancel))
        present(alert, animated: true)
    }

    @objc private func toggleBluetooth() { InstrumentBluetoothService.shared.toggle() }

    @objc private func toggleWiFi() { InstrumentWiFiService.shared.toggle() }

    /// 一键启动：先检查车辆与连接配置，缺什么就引导去补；都就绪后再拉起链路与 CarPlay。
    @objc private func startOneTap() { startOneTapFlow(automatic: false) }

    private func startOneTapFlow(automatic: Bool) {
        let carPlay = CarPlayService.shared
        if carPlay.isRunning {
            if !automatic { carPlay.disconnect() }
            return
        }
        // VehicleStore 会提供一个仅用于展示的占位车辆；一键启动必须以真实档案为准。
        // 自动启动不打断用户，手动点击时给出完整的添加车辆流程。
        guard !VehicleStore.shared.vehicles.isEmpty else {
            DiagnosticLogStore.shared.append("[启动] 没有已添加的车辆")
            if !automatic { presentVehicleSetupGuide() }
            return
        }
        lastFailureMessage = nil
        let vehicle = VehicleStore.shared.selectedVehicle
        DiagnosticLogStore.shared.append("[启动] \(automatic ? "自动" : "手动")，车辆 \(vehicle.name)")
        VehicleStore.shared.applyBindingForSelectedVehicle()
        carPlay.connect(joinWiFi: !automatic)
    }

    private func presentVehicleSetupGuide() {
        guard presentedViewController == nil else { return }
        let guide = VehicleSetupGuideViewController()
        guide.onAddVehicle = { [weak self] in
            self?.navigationController?.pushViewController(VehicleEditViewController(vehicle: nil), animated: true)
        }
        guide.modalPresentationStyle = .overFullScreen
        guide.modalTransitionStyle = .crossDissolve
        present(guide, animated: true)
    }

    private func presentStartFailure(_ message: String) {
        let hint = message.contains("身份") ? "\n\n可在“设置 → 关于与诊断 → 导入 MFi 身份”中导入证书后重试。" : ""
        let alert = UIAlertController(title: "无法启动 CarPlay",
                                      message: message + hint,
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "好", style: .default))
        alert.addAction(UIAlertAction(title: "查看日志", style: .default) { [weak self] _ in
            let log = GlassNavigationController(rootViewController: LogViewController())
            self?.present(log, animated: true)
        })
        present(alert, animated: true)
    }

    /// 切换车辆：弹出选择框，勾选当前车辆；不再循环切换。
    @objc private func switchVehicle() {
        let vehicles = VehicleStore.shared.vehicles
        guard !vehicles.isEmpty else { return }
        let currentID = VehicleStore.shared.selectedVehicle.id
        let sheet = UIAlertController(title: "选择车辆", message: nil, preferredStyle: .actionSheet)
        for vehicle in vehicles {
            let prefix = vehicle.id == currentID ? "✓ " : ""
            sheet.addAction(UIAlertAction(title: prefix + vehicle.name, style: .default) { [weak self] _ in
                VehicleStore.shared.select(vehicle)
                self?.refreshVehicle()
                self?.refreshRecent()
                self?.refreshConnections()
            })
        }
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        if let popover = sheet.popoverPresentationController {
            popover.sourceView = switchButton
            popover.sourceRect = switchButton.bounds
        }
        present(sheet, animated: true)
    }

    @objc private func showRecords() {
        if let tabBarController = tabBarController {
            tabBarController.selectedIndex = 1
        }
    }

    // MARK: - 数据刷新

    /// 车型图：优先本地相册图片，否则按类别显示贝塞尔线稿。
    private func refreshVehicle() {
        let vehicle = VehicleStore.shared.selectedVehicle
        heroWatermark.text = vehicle.name
        bikeNameLabel.text = vehicle.name
        refreshToday(vehicleID: vehicle.id)

        if let image = RideStore.shared.vehicleThumbnail(for: vehicle.imageFileName, maxPixelSize: 1200) {
            // 自定义图片多为方图，150pt 舞台会把它压得太小；按屏幕可用宽度适度放大。
            bikeStageHeight.constant = adaptivePhotoStageHeight
            bikeImageView.image = image
            bikeImageView.isHidden = false
            silhouette.isHidden = true
        } else {
            bikeStageHeight.constant = Self.lineArtStageHeight
            bikeImageView.image = nil
            bikeImageView.isHidden = true
            silhouette.isHidden = false
            silhouette.category = vehicle.category
        }
    }

    private func refreshToday(vehicleID: UUID? = nil) {
        let records = Calendar.autoupdatingCurrent.dateInterval(of: .day, for: Date()).map { day in
            RideStore.shared.records(vehicleID: vehicleID ?? VehicleStore.shared.selectedVehicle.id, during: day)
        } ?? []
        todaySpeedLabel.text = String(format: "%.1f", records.map(\.maxSpeed).max() ?? 0)
        todayLeanLabel.text = String(format: "%.0f", records.map(\.maxLean).max() ?? 0)
        todayDistanceLabel.text = String(format: "%.1f", records.reduce(0) { $0 + $1.distance })
    }

    private func syncWeatherVisibility() {
        let enabled = SettingsStore.shared.homeWeatherEnabled
        weatherRow.isHidden = !enabled
        guard enabled, homeIsVisible else {
            weatherTimer?.invalidate()
            weatherTimer = nil
            if !enabled { weather.suspend() }
            return
        }
        refreshWeather()
        if weatherTimer == nil {
            weatherTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
                self?.refreshWeather()
            }
        }
    }

    private func refreshWeather() {
        guard homeIsVisible, SettingsStore.shared.homeWeatherEnabled,
              UIApplication.shared.applicationState == .active else { return }
        let location = LocationService.shared
        weather.update(location: location.weatherLocation, denied: location.isDenied)
    }

    private func applyWeather(_ state: HomeWeatherService.State) {
        let text: String
        let symbol: String
        weatherSourceButton.isHidden = true
        switch state {
        case .locating: (text, symbol) = ("正在定位天气…", "location")
        case .denied: (text, symbol) = ("开启定位后显示天气", "location.slash")
        case .loading: (text, symbol) = ("正在获取天气…", "cloud")
        case .unavailable: (text, symbol) = ("天气暂不可用", "cloud")
        case .current(let weather, let cached):
            let condition = weather.presentation
            text = "\(condition.text)  \(String(format: "%.0f", weather.temperature))°C" + (cached ? " · 缓存" : "")
            symbol = condition.symbol
            weatherSourceButton.isHidden = false
        }
        weatherIcon.image = UIImage(systemName: symbol)
        weatherLabel.text = text
        weatherLabel.accessibilityLabel = "当前位置天气：\(text)"
    }

    private func refreshLive(with snapshot: RideSnapshot) {
        let telemetry = TelemetryService.shared
        qaSpeedLabel.text = "\(Int(max(0, snapshot.speed).rounded()))"
        qaLeanLabel.text = telemetry.hasLeanReading ? "\(Int(snapshot.lean.rounded()))" : "—"
        qaGLabel.text = String(format: "%.2f", max(0, snapshot.gForce))
        qaAltLabel.text = "\(Int(snapshot.altitude.rounded()))"
    }

    private func refreshConnections() {
        let bluetooth = InstrumentBluetoothService.shared
        let wifi = InstrumentWiFiService.shared
        applyPill(blePill, icon: bleIcon, label: bleLabel, on: bluetooth.isConnected, status: bluetooth.statusText)
        applyPill(wifiPill, icon: wifiIcon, label: wifiLabel, on: wifi.isConnected, status: wifi.statusText)
    }

    private func applyPill(_ button: UIButton, icon: UIImageView, label: UILabel, on: Bool, status: String) {
        let text: String
        if on {
            text = "已连接"
        } else {
            switch status {
            case "蓝牙搜索中", "蓝牙连接中", "Wi-Fi 加入中": text = "连接中"
            case "Wi-Fi 已连 · 待确认": text = "待确认"
            default: text = "未连接"
            }
        }
        label.text = text
        button.accessibilityValue = text
        let color = on ? Theme.shared.green : (text == "待确认" ? Theme.shared.lean : Theme.shared.secondaryText)
        label.textColor = color
        icon.tintColor = color
        button.rd_applyCardStyle(radius: GlassDesign.minimumTarget / 2,
                                role: on ? .positive : (text == "待确认" ? .selection : .inset))
    }

    private func refreshCarPlay() {
        let service = CarPlayService.shared
        let connected = service.isConnected
        let running = service.isRunning
        let status = service.statusMessage
        castStatusLabel.text = connected ? "已连接" : running ? "等待连接" : "未连接"
        castStatusLabel.textColor = connected ? Theme.shared.green
            : (status == "未连接" ? Theme.shared.secondaryText : Theme.shared.lean)
        let buttonTitle = connected ? "断开 CarPlay" : running ? "停止投屏" : "一键启动"
        let buttonSymbol = connected ? "xmark.circle.fill" : running ? "stop.circle.fill" : "bolt.fill"
        castButton.setTitle(buttonTitle, for: .normal)
        castButton.setImage(UIImage(systemName: buttonSymbol), for: .normal)
        castButton.accessibilityLabel = buttonTitle

        if connected {
            castHintLabel.text = nil
        } else if status != "未连接" {
            castHintLabel.text = status
        } else {
            castHintLabel.text = InstrumentWiFiService.shared.address == nil ? nil : "仪表 Wi-Fi 已就绪"
        }
        castHintLabel.isHidden = castHintLabel.text == nil
        castPreview.isHidden = !connected
        if view.window != nil, presentedViewController == nil,
           tabBarController?.presentedViewController == nil {
            attachCarPlayPreview(connected: connected)
        }
    }

    /// 主页投屏卡片直接嵌入 CarPlay 画面（与 CarWithin 的接收页一致）；
    /// HUD 打开时会把它取走，回到主页时这里重新挂上。
    private func attachCarPlayPreview(connected: Bool) {
        let screen = CarPlayService.shared.screenView
        if connected, screen.superview !== castPreview {
            castPreview.rd_fill(with: screen)
        } else if !connected, screen.superview === castPreview {
            screen.removeFromSuperview()
        }
    }

    private func refreshRecent() {
        latestRide = RideStore.shared.records(vehicleID: VehicleStore.shared.selectedVehicle.id, limit: 1).first
        recentRoute.setRide(latestRide)
        recentHint.text = latestRide.map { $0.formattedDate + (recentRoute.hasRoute ? " · 点击查看详情" : " · 暂无连续轨迹") }
            ?? "这辆车还没有骑行记录"
        recentDistanceLabel.text = String(format: "%.1f", latestRide?.distance ?? 0)
        recentDurationLabel.text = "\(latestRide?.durationMinutes ?? 0)"
        recentMarkersLabel.text = "\(latestRide?.markers?.count ?? 0)"
    }

    @objc private func showRecentRide(_ gesture: UITapGestureRecognizer) {
        guard !recentMoreButton.frame.isEmpty,
              !recentMoreButton.bounds.contains(gesture.location(in: recentMoreButton)) else { return }
        guard let latestRide else { showRecords(); return }
        navigationController?.pushViewController(RideDetailViewController(record: latestRide), animated: true)
    }

    // MARK: - 主题

    private func applyTheme() {
        let theme = Theme.shared
        view.backgroundColor = theme.background
        headerView.rd_applyCardStyle(radius: 0, role: .backdrop)
        titleLabel.textColor = theme.text

        heroCard.rd_applyCardStyle()
        castCard.rd_applyCardStyle()
        recentCard.rd_applyCardStyle()

        heroWatermark.textColor = theme.text
        bikeNameLabel.textColor = theme.text

        weatherIcon.tintColor = theme.blue
        weatherLabel.textColor = theme.secondaryText
        weatherSourceButton.tintColor = theme.secondaryText
        todaySpeedLabel.textColor = theme.green
        todayLeanLabel.textColor = theme.lean
        todayDistanceLabel.textColor = theme.text
        secondaryLabels.forEach { $0.textColor = theme.secondaryText }

        let colors = [theme.green, theme.lean, theme.text, theme.blue]
        zip(quickValueLabels, colors).forEach { $0.0.textColor = $0.1 }
        zip(quickIcons, colors).forEach { $0.0.tintColor = $0.1 }

        castTitleLabel.textColor = theme.text

        recentDistanceLabel.textColor = theme.text
        recentDurationLabel.textColor = theme.text
        recentMarkersLabel.textColor = theme.lean
        recentRoute.applyTheme()

        refreshConnections()
        refreshCarPlay()
        silhouette.setNeedsDisplay()
    }
}

/// 无车辆时的一键启动引导：用短动画说明完整流程，并允许用户随时跳过。
final class VehicleSetupGuideViewController: UIViewController {

    private struct Step {
        let symbol: String
        let title: String
        let detail: String
    }

    private let steps = [
        Step(symbol: "plus.circle.fill", title: "添加你的车辆",
             detail: "先保存车辆名称和车型，RideDeck 才能为它保存独立的连接和投屏设置。"),
        Step(symbol: "wifi", title: "连接车辆仪表 Wi‑Fi",
             detail: "在车辆页绑定车辆仪表的 Wi‑Fi 名称和密码，RideDeck 会按这辆车保存连接设置。"),
        Step(symbol: "bluetooth", title: "连接车辆蓝牙",
             detail: "在车辆页绑定车辆仪表的蓝牙设备，便于连接仪表和使用车辆按键。"),
        Step(symbol: "bolt.circle.fill", title: "一键启动",
             detail: "准备完成后，点主页的“一键启动”即可开始投屏和骑行记录。")
    ]

    var onAddVehicle: (() -> Void)?

    private let scrim = UIView()
    private let card = UIView.rd_card(radius: GlassDesign.cardRadius)
    private let closeButton = UIButton(type: .system)
    private let iconStage = UIView()
    private let iconView = UIImageView()
    private let stepLabel = UIView.rd_label(size: GlassDesign.caption, weight: .semibold)
    private let titleLabel = UIView.rd_label(size: 24, weight: .bold, lines: 0)
    private let detailLabel = UIView.rd_label(size: GlassDesign.body, color: Theme.dynamicColor(\.secondary), lines: 0)
    private let progressStack = UIStackView()
    private let primaryButton = UIButton(type: .custom)

    private var stepIndex = 0
    private var timer: Timer?

    override func viewDidLoad() {
        super.viewDidLoad()
        modalPresentationStyle = .overFullScreen
        view.backgroundColor = .clear
        buildView()
        updateStep(animated: false)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in
            self?.advanceAutomatically()
        }
        startIconAnimation()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        timer?.invalidate()
        timer = nil
        iconView.layer.removeAllAnimations()
    }

    deinit {
        timer?.invalidate()
    }

    private func buildView() {
        scrim.backgroundColor = UIColor.black.withAlphaComponent(0.46)
        view.addSubview(scrim)
        view.addSubview(card)
        scrim.translatesAutoresizingMaskIntoConstraints = false
        card.translatesAutoresizingMaskIntoConstraints = false

        NSLayoutConstraint.activate([
            scrim.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrim.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrim.topAnchor.constraint(equalTo: view.topAnchor),
            scrim.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            card.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: GlassDesign.inset),
            card.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -GlassDesign.inset),
            card.topAnchor.constraint(greaterThanOrEqualTo: view.safeAreaLayoutGuide.topAnchor, constant: GlassDesign.inset),
            card.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -GlassDesign.inset)
        ])

        closeButton.setTitle("跳过", for: .normal)
        closeButton.rd_style(.quiet)
        closeButton.accessibilityHint = "关闭添加车辆引导"
        closeButton.addTarget(self, action: #selector(skip), for: .touchUpInside)

        let header = UIStackView(arrangedSubviews: [stepLabel, closeButton])
        header.axis = .horizontal
        header.alignment = .center
        header.distribution = .equalSpacing

        iconStage.translatesAutoresizingMaskIntoConstraints = false
        iconStage.rd_applyCardStyle(radius: 56, role: .inset)
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.contentMode = .scaleAspectFit
        iconView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 54, weight: .semibold)
        iconStage.addSubview(iconView)
        NSLayoutConstraint.activate([
            iconStage.heightAnchor.constraint(equalToConstant: 128),
            iconView.centerXAnchor.constraint(equalTo: iconStage.centerXAnchor),
            iconView.centerYAnchor.constraint(equalTo: iconStage.centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 72),
            iconView.heightAnchor.constraint(equalTo: iconView.widthAnchor)
        ])

        titleLabel.textAlignment = .center
        detailLabel.textAlignment = .center

        progressStack.axis = .horizontal
        progressStack.alignment = .center
        progressStack.distribution = .fillEqually
        progressStack.spacing = GlassDesign.tight
        progressStack.heightAnchor.constraint(equalToConstant: 6).isActive = true
        for _ in steps {
            let dot = UIView()
            dot.layer.cornerRadius = 3
            progressStack.addArrangedSubview(dot)
        }

        primaryButton.rd_style(.primary)
        primaryButton.addTarget(self, action: #selector(advance), for: .touchUpInside)

        let content = UIStackView(arrangedSubviews: [header, iconStage, titleLabel, detailLabel,
                                                       progressStack, primaryButton])
        content.axis = .vertical
        content.alignment = .fill
        content.spacing = GlassDesign.gap
        content.setCustomSpacing(GlassDesign.cardInset, after: header)
        content.setCustomSpacing(GlassDesign.small, after: iconStage)
        content.setCustomSpacing(GlassDesign.small, after: titleLabel)
        card.rd_fill(with: content, insets: UIEdgeInsets(top: GlassDesign.cardInset,
                                                         left: GlassDesign.cardInset,
                                                         bottom: GlassDesign.cardInset,
                                                         right: GlassDesign.cardInset))
    }

    private func updateStep(animated: Bool) {
        let step = steps[stepIndex]
        let change = { [weak self] in
            guard let self else { return }
            self.iconView.image = UIImage(systemName: step.symbol)
            self.stepLabel.text = "步骤 \(self.stepIndex + 1) / \(self.steps.count)"
            self.titleLabel.text = step.title
            self.detailLabel.text = step.detail
            self.primaryButton.setTitle(self.stepIndex == self.steps.count - 1 ? "去添加车辆" : "下一步", for: .normal)
            for (index, view) in self.progressStack.arrangedSubviews.enumerated() {
                view.backgroundColor = index <= self.stepIndex ? Theme.shared.lean : Theme.shared.border
            }
            self.applyTheme()
        }
        let duration = UIAccessibility.isReduceMotionEnabled ? 0 : 0.28
        if animated && duration > 0 {
            UIView.transition(with: iconView, duration: duration, options: .transitionCrossDissolve, animations: change)
        } else {
            change()
        }
    }

    private func startIconAnimation() {
        iconView.layer.removeAllAnimations()
        let pulse = CABasicAnimation(keyPath: "transform.scale")
        pulse.fromValue = 0.94
        pulse.toValue = 1.06
        pulse.duration = 1.25
        pulse.autoreverses = true
        pulse.repeatCount = .infinity
        iconView.layer.add(pulse, forKey: "rideDeck.setupGuide.pulse")
    }

    private func advanceAutomatically() {
        guard stepIndex < steps.count - 1 else {
            timer?.invalidate()
            timer = nil
            return
        }
        stepIndex += 1
        updateStep(animated: true)
    }

    @objc private func advance() {
        guard stepIndex == steps.count - 1 else {
            stepIndex += 1
            updateStep(animated: true)
            return
        }
        let action = onAddVehicle
        dismiss(animated: true) {
            action?()
        }
    }

    @objc private func skip() {
        dismiss(animated: true)
    }

    private func applyTheme() {
        let theme = Theme.shared
        card.rd_applyCardStyle(radius: GlassDesign.cardRadius, role: .card)
        iconStage.rd_applyCardStyle(radius: 56, role: .inset)
        iconView.tintColor = theme.lean
        stepLabel.textColor = theme.secondaryText
        titleLabel.textColor = theme.text
        detailLabel.textColor = theme.secondaryText
        closeButton.setTitleColor(theme.lean, for: .normal)
        primaryButton.rd_style(.primary)
    }
}
