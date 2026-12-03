import UIKit

/// 主页（爱车 Tab）：顶部连接胶囊 + 车型卡片 + 实时四宫格 + 投屏卡片 + 最近骑行。
/// 页面整体使用 Auto Layout，所有配色在 applyTheme() 中从 Theme.shared 重新读取。
final class HomeViewController: UIViewController, UIImagePickerControllerDelegate, UINavigationControllerDelegate {

    // MARK: - 顶部栏

    private let headerView = UIView()
    private let titleLabel = UIView.rd_label("RideDeck", size: 22, weight: .heavy)
    private let subtitleLabel = UIView.rd_label("摩托骑行记录", size: 12, weight: .semibold)

    private let blePill = UIButton(type: .custom)
    private let bleIcon = UIImageView(image: UIImage(systemName: "bluetooth"))
    private let bleDot = UIView()
    private let bleLabel = UIView.rd_label("蓝牙未连", size: 12, weight: .semibold)

    private let wifiPill = UIButton(type: .custom)
    private let wifiIcon = UIImageView(image: UIImage(systemName: "wifi"))
    private let wifiDot = UIView()
    private let wifiLabel = UIView.rd_label("Wi-Fi未连", size: 12, weight: .semibold)

    // MARK: - 滚动内容

    private let scrollView = UIScrollView()
    private let contentStack = UIStackView()

    // MARK: - 车型卡片

    private let heroCard = UIView.rd_card()
    private let heroWatermark = UIView.rd_label("", size: 90, weight: .black)
    private let bikeNameLabel = UIView.rd_label("", size: 17, weight: .heavy)
    private let bikeCategoryLabel = UIView.rd_label("", size: 12)
    private let switchButton = UIButton(type: .custom)
    private let bikeStage = UIView()
    private let silhouette = BikeSilhouetteView()
    private let bikeImageView = UIImageView()

    private let liveSpeedLabel = UIView.rd_label("0", size: 15, weight: .heavy)
    private let liveDistanceLabel = UIView.rd_label("0.0", size: 15, weight: .heavy)
    private let liveLeanLabel = UIView.rd_label("0", size: 15, weight: .heavy)

    // MARK: - 实时四宫格

    private let quickGrid = UIStackView()
    private let qaSpeedLabel = UIView.rd_label("0", size: 18, weight: .heavy)
    private let qaLeanLabel = UIView.rd_label("0", size: 18, weight: .heavy)
    private let qaGLabel = UIView.rd_label("0.00", size: 18, weight: .heavy)
    private let qaAltLabel = UIView.rd_label("0", size: 18, weight: .heavy)
    private var quickValueLabels: [UILabel] = []
    private var quickIcons: [UIImageView] = []
    private var secondaryLabels: [UILabel] = []

    // MARK: - 投屏卡片

    private let castCard = UIView.rd_card()
    private let castTitleLabel = UIView.rd_label("RideDeck 投屏", size: 16, weight: .bold)
    private let castStatusLabel = UIView.rd_label("未连接", size: 13, weight: .semibold)
    private let castPreview = UIView()
    private let castPlaceholder = UIStackView()
    private let castPlaceholderIcon = UIImageView(image: UIImage(systemName: "map"))
    private let castPlaceholderLabel = UIView.rd_label("点击下方按钮连接 CarPlay", size: 13)
    private let castActiveLabel = UIView.rd_label("CARPLAY ACTIVE", size: 15, weight: .heavy)
    private let castButton = UIButton(type: .custom)
    private let dashLayer = CAShapeLayer()
    /// 从配置页返回主页后继续“一键启动”的引导。
    private var resumeStartAfterSetup = false
    /// 启动时自动执行过一键启动后不再重复。
    private var didAutoStart = false
    /// 已经提示过的失败原因，避免同一错误重复弹窗。
    private var lastFailureMessage: String?

    // MARK: - 最近骑行

    private let recentCard = UIView.rd_card()
    private let recentMoreButton = UIButton(type: .custom)
    private let recentDistanceLabel = UIView.rd_label("0", size: 20, weight: .heavy)
    private let recentDurationLabel = UIView.rd_label("0", size: 20, weight: .heavy)
    private let recentLeanLabel = UIView.rd_label("0", size: 20, weight: .heavy)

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
        refreshVehicle()
        refreshConnections()
        refreshCarPlay()
        refreshRecent()
        refreshLive(with: RideRecorder.shared.snapshot)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: false)
        refreshVehicle()
        refreshConnections()
        refreshCarPlay()
        refreshRecent()
        refreshLive(with: RideRecorder.shared.snapshot)
        if resumeStartAfterSetup {
            resumeStartAfterSetup = false
            // 等导航转场结束再弹下一步引导。
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                self?.startOneTap()
            }
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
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
        // 虚线边框跟随预览区实际尺寸（Auto Layout 完成后才有正确 bounds）。
        dashLayer.frame = castPreview.bounds
        dashLayer.path = UIBezierPath(roundedRect: castPreview.bounds,
                                      cornerRadius: Theme.mediumRadius).cgPath
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    // MARK: - 页面搭建

    private func setupHeader() {
        view.addSubview(headerView)
        headerView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            headerView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            headerView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            headerView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            headerView.heightAnchor.constraint(equalToConstant: 68)
        ])

        let titleStack = UIStackView(arrangedSubviews: [titleLabel, subtitleLabel])
        titleStack.axis = .horizontal
        titleStack.alignment = .firstBaseline
        titleStack.spacing = 6
        subtitleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let rightStack = UIStackView(arrangedSubviews: [blePill, wifiPill])
        rightStack.axis = .horizontal
        rightStack.alignment = .center
        rightStack.spacing = 8

        headerView.addSubview(titleStack)
        headerView.addSubview(rightStack)
        titleStack.translatesAutoresizingMaskIntoConstraints = false
        rightStack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            titleStack.leadingAnchor.constraint(equalTo: headerView.leadingAnchor, constant: 16),
            titleStack.centerYAnchor.constraint(equalTo: headerView.centerYAnchor),
            titleStack.trailingAnchor.constraint(lessThanOrEqualTo: rightStack.leadingAnchor, constant: -8),
            rightStack.trailingAnchor.constraint(equalTo: headerView.trailingAnchor, constant: -16),
            rightStack.centerYAnchor.constraint(equalTo: headerView.centerYAnchor),
            blePill.heightAnchor.constraint(equalToConstant: 34),
            wifiPill.heightAnchor.constraint(equalToConstant: 34)
        ])

        configurePill(blePill, icon: bleIcon, dot: bleDot, label: bleLabel, action: #selector(toggleBluetooth))
        configurePill(wifiPill, icon: wifiIcon, dot: wifiDot, label: wifiLabel, action: #selector(toggleWiFi))
    }

    /// 连接状态胶囊：图标 + 状态点 + 文案，点击由外部 service 处理。
    private func configurePill(_ button: UIButton, icon: UIImageView, dot: UIView,
                               label: UILabel, action: Selector) {
        let inner = UIStackView(arrangedSubviews: [icon, dot, label])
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
            icon.heightAnchor.constraint(equalToConstant: 16),
            dot.widthAnchor.constraint(equalToConstant: 7),
            dot.heightAnchor.constraint(equalToConstant: 7)
        ])
        button.addTarget(self, action: action, for: .touchUpInside)
    }

    private func setupScroll() {
        view.addSubview(scrollView)
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: headerView.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        contentStack.axis = .vertical
        contentStack.spacing = 16
        scrollView.addSubview(contentStack)
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            contentStack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: 4),
            contentStack.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor, constant: 16),
            // 底部预留 100pt，避免内容被底部 tabBar 遮挡。
            contentStack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -100),
            contentStack.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor, constant: -32)
        ])
    }

    /// 车型卡片：半透明车型水印 + 车型名/类别 + 切换车辆 + 摩托舞台 + 三行实时概览。
    private func buildHeroCard() {
        heroWatermark.alpha = 0.04
        heroCard.addSubview(heroWatermark)
        heroWatermark.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            heroWatermark.topAnchor.constraint(equalTo: heroCard.topAnchor, constant: 8),
            heroWatermark.leadingAnchor.constraint(equalTo: heroCard.leadingAnchor, constant: 20)
        ])

        let picker = UIStackView()
        picker.axis = .horizontal
        picker.alignment = .center
        let nameStack = UIStackView(arrangedSubviews: [bikeNameLabel, bikeCategoryLabel])
        nameStack.axis = .horizontal
        nameStack.alignment = .firstBaseline
        nameStack.spacing = 6
        picker.addArrangedSubview(nameStack)

        switchButton.setTitle("切换车辆  ›", for: .normal)
        switchButton.titleLabel?.font = .systemFont(ofSize: 12, weight: .semibold)
        switchButton.contentEdgeInsets = UIEdgeInsets(top: 6, left: 10, bottom: 6, right: 10)
        switchButton.layer.cornerRadius = 14
        picker.addArrangedSubview(switchButton)

        silhouette.translatesAutoresizingMaskIntoConstraints = false
        bikeImageView.translatesAutoresizingMaskIntoConstraints = false
        bikeImageView.contentMode = .scaleAspectFit
        bikeImageView.clipsToBounds = true
        bikeImageView.layer.cornerRadius = Theme.smallRadius
        bikeStage.addSubview(silhouette)
        bikeStage.addSubview(bikeImageView)
        NSLayoutConstraint.activate([
            bikeStage.heightAnchor.constraint(equalToConstant: 150),
            silhouette.leadingAnchor.constraint(equalTo: bikeStage.leadingAnchor),
            silhouette.trailingAnchor.constraint(equalTo: bikeStage.trailingAnchor),
            silhouette.topAnchor.constraint(equalTo: bikeStage.topAnchor),
            silhouette.bottomAnchor.constraint(equalTo: bikeStage.bottomAnchor),
            bikeImageView.leadingAnchor.constraint(equalTo: bikeStage.leadingAnchor),
            bikeImageView.trailingAnchor.constraint(equalTo: bikeStage.trailingAnchor),
            bikeImageView.topAnchor.constraint(equalTo: bikeStage.topAnchor),
            bikeImageView.bottomAnchor.constraint(equalTo: bikeStage.bottomAnchor)
        ])

        let live = UIStackView()
        live.axis = .vertical
        live.spacing = 10
        live.addArrangedSubview(liveRow(title: "当前速度", value: liveSpeedLabel, unit: "km/h"))
        live.addArrangedSubview(liveRow(title: "本次里程", value: liveDistanceLabel, unit: "km"))
        live.addArrangedSubview(liveRow(title: "实时倾角", value: liveLeanLabel, unit: "°"))

        let stack = UIStackView(arrangedSubviews: [picker, bikeStage, live])
        stack.axis = .vertical
        stack.spacing = 14
        heroCard.rd_fill(with: stack, insets: UIEdgeInsets(top: 20, left: 20, bottom: 20, right: 20))
        heroCard.sendSubviewToBack(heroWatermark)
    }

    private func liveRow(title: String, value: UILabel, unit: String) -> UIStackView {
        let left = UIView.rd_label(title, size: 13, weight: .semibold,
                                   color: Theme.shared.secondaryText)
        secondaryLabels.append(left)
        let row = UIStackView(arrangedSubviews: [left, valueStack(value, unit: unit, unitSize: 12)])
        row.axis = .horizontal
        row.alignment = .center
        row.distribution = .equalSpacing
        return row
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
        quickGrid.axis = .horizontal
        quickGrid.distribution = .fillEqually
        quickGrid.spacing = 12
        let cells = [
            quickCell(iconName: "bolt.fill", value: qaSpeedLabel, unit: "km/h", caption: "速度"),
            quickCell(iconName: "gyroscope", value: qaLeanLabel, unit: "°", caption: "倾角"),
            quickCell(iconName: "waveform.path.ecg", value: qaGLabel, unit: "g", caption: "G 值"),
            quickCell(iconName: "mountain.2.fill", value: qaAltLabel, unit: "m", caption: "海拔")
        ]
        cells.forEach { quickGrid.addArrangedSubview($0) }
    }

    private func quickCell(iconName: String, value: UILabel, unit: String, caption: String) -> UIView {
        let card = UIView.rd_card(radius: Theme.mediumRadius)
        let icon = UIImageView(image: UIImage(systemName: iconName))
        icon.contentMode = .scaleAspectFit
        quickIcons.append(icon)
        quickValueLabels.append(value)

        let captionLabel = UIView.rd_label(caption, size: 11, weight: .medium,
                                           color: Theme.shared.secondaryText)
        secondaryLabels.append(captionLabel)

        let stack = UIStackView(arrangedSubviews: [icon, valueStack(value, unit: unit, unitSize: 11), captionLabel])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 8
        card.rd_fill(with: stack, insets: UIEdgeInsets(top: 16, left: 4, bottom: 16, right: 4))
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: 24),
            icon.heightAnchor.constraint(equalToConstant: 24)
        ])
        return card
    }

    /// RideDeck 投屏卡片：未连接虚线占位 / 已连接黑底 CARPLAY ACTIVE。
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

        let header = UIStackView(arrangedSubviews: [titleStack, castStatusLabel])
        header.axis = .horizontal
        header.alignment = .center
        header.distribution = .equalSpacing

        castPreview.layer.cornerRadius = Theme.mediumRadius
        castPreview.clipsToBounds = true
        dashLayer.lineWidth = 1
        dashLayer.lineDashPattern = [6, 4]
        dashLayer.fillColor = UIColor.clear.cgColor
        castPreview.layer.addSublayer(dashLayer)

        castPlaceholderIcon.contentMode = .scaleAspectFit
        castPlaceholderIcon.alpha = 0.5
        castPlaceholder.axis = .vertical
        castPlaceholder.alignment = .center
        castPlaceholder.spacing = 8
        castPlaceholder.addArrangedSubview(castPlaceholderIcon)
        castPlaceholder.addArrangedSubview(castPlaceholderLabel)
        castPreview.rd_fill(with: castPlaceholder)
        NSLayoutConstraint.activate([
            castPlaceholderIcon.widthAnchor.constraint(equalToConstant: 32),
            castPlaceholderIcon.heightAnchor.constraint(equalToConstant: 32)
        ])

        // 字距 3pt，贴近原型 letter-spacing: 3px。
        let activeText = NSAttributedString(string: "CARPLAY ACTIVE",
                                            attributes: [.kern: 3,
                                                         .foregroundColor: UIColor.white])
        castActiveLabel.attributedText = activeText
        castActiveLabel.textAlignment = .center
        castPreview.addSubview(castActiveLabel)
        castActiveLabel.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            castActiveLabel.centerXAnchor.constraint(equalTo: castPreview.centerXAnchor),
            castActiveLabel.centerYAnchor.constraint(equalTo: castPreview.centerYAnchor)
        ])

        castButton.setTitle("一键启动", for: .normal)
        castButton.titleLabel?.font = .systemFont(ofSize: 15, weight: .bold)
        castButton.addTarget(self, action: #selector(startOneTap), for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [header, castPreview, castButton])
        stack.axis = .vertical
        stack.spacing = 12
        castCard.rd_fill(with: stack, insets: UIEdgeInsets(top: 16, left: 16, bottom: 16, right: 16))
        NSLayoutConstraint.activate([
            castPreview.heightAnchor.constraint(equalToConstant: 150),
            castButton.heightAnchor.constraint(equalToConstant: 48)
        ])
    }

    /// 最近骑行卡片：点击整卡或「全部记录」都跳到记录 Tab。
    private func buildRecentCard() {
        let header = UIStackView()
        header.axis = .horizontal
        header.alignment = .center
        header.distribution = .equalSpacing
        header.addArrangedSubview(UIView.rd_label("最近骑行", size: 14, weight: .bold))
        header.addArrangedSubview(recentMoreButton)
        recentMoreButton.setTitle("全部记录  ›", for: .normal)
        recentMoreButton.titleLabel?.font = .systemFont(ofSize: 13, weight: .medium)
        recentMoreButton.addTarget(self, action: #selector(showRecords), for: .touchUpInside)

        let stats = UIStackView()
        stats.axis = .horizontal
        stats.distribution = .fillEqually
        stats.addArrangedSubview(statCell(value: recentDistanceLabel, unit: "km", caption: "里程"))
        stats.addArrangedSubview(statCell(value: recentDurationLabel, unit: "min", caption: "时长"))
        stats.addArrangedSubview(statCell(value: recentLeanLabel, unit: "°", caption: "最大倾角"))

        let stack = UIStackView(arrangedSubviews: [header, stats])
        stack.axis = .vertical
        stack.spacing = 16
        recentCard.rd_fill(with: stack, insets: UIEdgeInsets(top: 20, left: 20, bottom: 20, right: 20))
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
        bikeStage.isUserInteractionEnabled = true
        bikeStage.addGestureRecognizer(UITapGestureRecognizer(target: self,
                                                              action: #selector(changeVehiclePhoto)))
        recentCard.isUserInteractionEnabled = true
        recentCard.addGestureRecognizer(UITapGestureRecognizer(target: self,
                                                               action: #selector(showRecords)))
    }

    private func registerNotifications() {
        [Notification.Name.rideDeckThemeChanged,
         .rideSnapshotDidUpdate,
         .carPlayStatusChanged,
         .carPlayDidFail,
         .instrumentStatusChanged,
         .rideStateChanged].forEach {
            NotificationCenter.default.addObserver(self, selector: #selector(handle(_:)), name: $0, object: nil)
        }
    }

    @objc private func handle(_ notification: Notification) {
        switch notification.name {
        case .rideDeckThemeChanged:
            applyTheme()
        case .rideSnapshotDidUpdate:
            refreshLive(with: (notification.object as? RideSnapshot) ?? RideRecorder.shared.snapshot)
        case .carPlayStatusChanged:
            refreshCarPlay()
        case .carPlayDidFail:
            refreshCarPlay()
            if let message = notification.object as? String { presentFailureLater(message) }
        case .instrumentStatusChanged:
            refreshConnections()
        case .rideStateChanged:
            refreshRecent()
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

    @objc private func toggleBluetooth() { InstrumentBluetoothService.shared.toggle() }

    @objc private func toggleWiFi() { InstrumentWiFiService.shared.toggle() }

    /// 一键启动：先检查车辆与连接配置，缺什么就引导去补；都就绪后再拉起链路与 CarPlay。
    @objc private func startOneTap() { startOneTapFlow(automatic: false) }

    /// 一键启动：先补齐车辆/连接/手把配置，再真正连接。
    /// `automatic` 为真时（设置里开启启动自动连接）只记录缺失项，不弹引导打断用户。
    private func startOneTapFlow(automatic: Bool) {
        guard !CarPlayService.shared.isConnected else {
            DiagnosticLogStore.shared.append("[启动] 已连接，本次点击视为断开")
            CarPlayService.shared.disconnect()
            return
        }
        let vehicle = VehicleStore.shared.selectedVehicle
        DiagnosticLogStore.shared.append("[启动] 开始（\(automatic ? "自动" : "手动")）：车辆 \(vehicle.name)，品牌 \(vehicle.brand?.displayName ?? "未选")，Wi-Fi \(vehicle.wifiSSID ?? "无")，蓝牙 \(vehicle.bluetoothName ?? "无")")
        if !isVehicleConfigured(vehicle) {
            DiagnosticLogStore.shared.append("[启动] 车辆尚未配置，停在车辆引导")
            guard !automatic else { return }
            presentSetupGuide(title: "先添加并配置车辆",
                              message: "当前还是预置车型“\(vehicle.name)”，还没有绑定任何仪表。先添加你的车辆，选好品牌并绑定仪表 Wi-Fi / 蓝牙。",
                              actionTitle: "去配置车辆",
                              make: { VehicleManagementViewController() },
                              fallback: { [weak self] in self?.performStart(vehicle) })
            return
        }
        if !hasConnectionBinding(vehicle) {
            DiagnosticLogStore.shared.append("[启动] 没有 Wi-Fi/蓝牙绑定，停在绑定引导")
            guard !automatic else { return }
            presentSetupGuide(title: "先绑定仪表连接",
                              message: "“\(vehicle.name)”还没有绑定 Wi-Fi 或蓝牙。点“去绑定连接”，在车辆页用系统设置连接仪表网络。",
                              actionTitle: "去绑定连接",
                              make: { VehicleEditViewController(vehicle: vehicle) },
                              fallback: { [weak self] in self?.performStart(vehicle) })
            return
        }
        if vehicle.isCfmoto && !vehicle.hasLearnedHandlebarKey {
            DiagnosticLogStore.shared.append("[启动] 春风车型未学习手把按键，停在手把引导")
            guard !automatic else { return }
            presentSetupGuide(title: "学习手把按键",
                              message: "“\(vehicle.name)”是春风车型，还没有学习手把按键。去车辆页逐个点“学习”并按下手把按键，学会后手把就能控制投屏。",
                              actionTitle: "去学习手把按键",
                              make: { VehicleEditViewController(vehicle: vehicle) },
                              fallback: { [weak self] in self?.performStart(vehicle) })
            return
        }
        performStart(vehicle)
    }

    /// 预置车型（没品牌、没绑定）视为尚未配置。
    private func isVehicleConfigured(_ vehicle: Vehicle) -> Bool {
        vehicle.brand != nil
            || !(vehicle.wifiSSID?.isEmpty ?? true)
            || !(vehicle.bluetoothName?.isEmpty ?? true)
    }

    private func hasConnectionBinding(_ vehicle: Vehicle) -> Bool {
        !(vehicle.wifiSSID?.isEmpty ?? true) || !(vehicle.bluetoothName?.isEmpty ?? true)
    }

    private func presentSetupGuide(title: String, message: String, actionTitle: String,
                                   make: @escaping () -> UIViewController,
                                   fallback: @escaping () -> Void) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: actionTitle, style: .default) { [weak self] _ in
            guard let self else { return }
            self.resumeStartAfterSetup = true
            self.navigationController?.setNavigationBarHidden(false, animated: true)
            self.navigationController?.pushViewController(make(), animated: true)
        })
        alert.addAction(UIAlertAction(title: "直接启动", style: .default) { _ in fallback() })
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        present(alert, animated: true)
    }

    /// 配置就绪后的实际启动：套用绑定并启动 CarPlay。
    private func performStart(_ vehicle: Vehicle) {
        // iOS 的 0x4301 必须带 Wi-Fi 名称，否则不会回连播放端；读不到名称时让用户直接填一次。
        guard !InstrumentWiFiService.shared.ssid.isEmpty else {
            DiagnosticLogStore.shared.append("[启动] 缺少 Wi-Fi 名称，弹出填写框")
            presentWiFiPrompt(for: vehicle)
            return
        }
        if let ssid = vehicle.wifiSSID, !ssid.isEmpty, !InstrumentWiFiService.shared.isConnected {
            DiagnosticLogStore.shared.append("[启动] 请求加入仪表 Wi-Fi \(ssid)")
            InstrumentWiFiService.shared.configure(ssid: ssid, password: vehicle.wifiPassword ?? "")
            InstrumentWiFiService.shared.toggle()
        } else if let ssid = vehicle.wifiSSID, !ssid.isEmpty {
            DiagnosticLogStore.shared.append("[启动] 仪表 Wi-Fi 已连接：\(ssid)")
        }
        if let name = vehicle.bluetoothName, !name.isEmpty, !InstrumentBluetoothService.shared.isConnected {
            DiagnosticLogStore.shared.append("[启动] 请求连接仪表蓝牙 \(name)")
            InstrumentBluetoothService.shared.configure(name: name, identifier: vehicle.bluetoothIdentifier)
            InstrumentBluetoothService.shared.toggle()
        } else if let name = vehicle.bluetoothName, !name.isEmpty {
            DiagnosticLogStore.shared.append("[启动] 仪表蓝牙已连接：\(name)")
        }
        DiagnosticLogStore.shared.append("[启动] 调用 CarPlay 连接")
        CarPlayService.shared.connect()
        refreshCarPlay()
    }

    /// iOS 建立无线 CarPlay 时必须拿到 Wi-Fi 名称；当前签名读不到时，让用户直接填一次并记住。
    private func presentWiFiPrompt(for vehicle: Vehicle) {
        let alert = UIAlertController(
            title: "填写当前 Wi-Fi 名称",
            message: "iOS 依赖 Wi-Fi 名称选择无线 CarPlay 传输。填手机此刻连接的网络即可，只需填一次。",
            preferredStyle: .alert)
        alert.addTextField { field in
            field.placeholder = "Wi-Fi 名称"
            field.text = vehicle.wifiSSID ?? ""
            field.autocapitalizationType = .none
            field.autocorrectionType = .no
        }
        alert.addTextField { field in
            field.placeholder = "密码（开放网络可留空）"
            field.text = vehicle.wifiPassword ?? ""
            field.isSecureTextEntry = true
        }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "连接", style: .default) { [weak self] _ in
            guard let self else { return }
            let ssid = alert.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let password = alert.textFields?.last?.text ?? ""
            guard !ssid.isEmpty else {
                DiagnosticLogStore.shared.append("[启动] 未填写 Wi-Fi 名称，已取消")
                return
            }
            InstrumentWiFiService.shared.configure(ssid: ssid, password: password)
            var updated = vehicle
            updated.wifiSSID = ssid
            updated.wifiPassword = password
            if VehicleStore.shared.vehicles.contains(where: { $0.id == vehicle.id }) {
                VehicleStore.shared.update(updated)
            }
            DiagnosticLogStore.shared.append("[启动] 已保存 Wi-Fi 名称 \(ssid)（密码 \(password.isEmpty ? "空" : "已填写")）")
            self.performStart(updated)
        })
        present(alert, animated: true)
    }

    private func presentStartFailure(_ message: String) {
        let hint = message.contains("身份") ? "\n\n可在“设置 → 关于与诊断 → 导入 MFi 身份”中导入证书后重试。" : ""
        let alert = UIAlertController(title: "无法启动 CarPlay",
                                      message: message + hint,
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "好", style: .default))
        alert.addAction(UIAlertAction(title: "查看日志", style: .default) { [weak self] _ in
            let log = UINavigationController(rootViewController: LogViewController())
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
        bikeCategoryLabel.text = vehicle.category.displayName

        if let fileName = vehicle.imageFileName,
           let url = RideStore.shared.imageURL(for: fileName),
           let data = try? Data(contentsOf: url),
           let image = UIImage(data: data) {
            bikeImageView.image = image
            bikeImageView.isHidden = false
            silhouette.isHidden = true
        } else {
            bikeImageView.image = nil
            bikeImageView.isHidden = true
            silhouette.isHidden = false
            silhouette.category = vehicle.category
        }
    }

    private func refreshLive(with snapshot: RideSnapshot) {
        let speed = max(0, snapshot.speed).rounded()
        liveSpeedLabel.text = "\(Int(speed))"
        liveDistanceLabel.text = String(format: "%.1f", max(0, snapshot.distance))
        liveLeanLabel.text = "\(Int(max(0, snapshot.lean).rounded()))"

        qaSpeedLabel.text = "\(Int(speed))"
        qaLeanLabel.text = "\(Int(max(0, snapshot.lean).rounded()))"
        qaGLabel.text = String(format: "%.2f", max(0, snapshot.gForce))
        qaAltLabel.text = "\(Int(snapshot.altitude.rounded()))"
    }

    private func refreshConnections() {
        applyPill(blePill, icon: bleIcon, dot: bleDot, label: bleLabel,
                  text: InstrumentBluetoothService.shared.statusText,
                  on: InstrumentBluetoothService.shared.isConnected)
        applyPill(wifiPill, icon: wifiIcon, dot: wifiDot, label: wifiLabel,
                  text: InstrumentWiFiService.shared.statusText,
                  on: InstrumentWiFiService.shared.isConnected)
    }

    private func applyPill(_ button: UIButton, icon: UIImageView, dot: UIView,
                           label: UILabel, text: String, on: Bool) {
        label.text = text
        let color = on ? Theme.shared.green : Theme.shared.secondaryText
        label.textColor = color
        icon.tintColor = color
        dot.backgroundColor = on ? Theme.shared.green : Theme.shared.offStatus
        dot.layer.cornerRadius = 3.5
        button.layer.borderColor = on
            ? Theme.shared.green.withAlphaComponent(0.35).cgColor
            : Theme.shared.border.cgColor
    }

    private func refreshCarPlay() {
        let connected = CarPlayService.shared.isConnected
        let status = CarPlayService.shared.statusMessage
        castStatusLabel.text = connected ? "已连接" : status
        castStatusLabel.textColor = connected ? Theme.shared.green
            : (status == "未连接" ? Theme.shared.secondaryText : Theme.shared.orange)
        castButton.setTitle(connected ? "断开连接" : "一键启动", for: .normal)
        castButton.backgroundColor = connected ? Theme.shared.card : Theme.shared.text
        castButton.setTitleColor(connected ? Theme.shared.text : Theme.shared.background, for: .normal)
        castButton.layer.borderWidth = connected ? 1.0 / UIScreen.main.scale : 0
        castButton.layer.borderColor = Theme.shared.border.cgColor

        castPlaceholderLabel.text = status == "未连接" ? "点击下方按钮启动 CarPlay" : status
        castPreview.backgroundColor = connected ? .black : Theme.shared.background
        castPlaceholder.isHidden = connected
        castActiveLabel.isHidden = !connected
        dashLayer.isHidden = connected
        attachCarPlayPreview(connected: connected)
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
        guard let record = RideStore.shared.records().first else {
            recentDistanceLabel.text = "0"
            recentDurationLabel.text = "0"
            recentLeanLabel.text = "0"
            return
        }
        recentDistanceLabel.text = String(format: "%.1f", record.distance)
        recentDurationLabel.text = "\(record.durationMinutes)"
        recentLeanLabel.text = "\(Int(record.maxLean.rounded()))"
    }

    // MARK: - 相册换图

    @objc private func changeVehiclePhoto() {
        guard UIImagePickerController.isSourceTypeAvailable(.photoLibrary) else { return }
        let picker = UIImagePickerController()
        picker.sourceType = .photoLibrary
        picker.delegate = self
        picker.allowsEditing = false
        present(picker, animated: true)
    }

    func imagePickerController(_ picker: UIImagePickerController,
                               didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
        defer { picker.dismiss(animated: true) }
        guard let image = info[.originalImage] as? UIImage else { return }
        var vehicle = VehicleStore.shared.selectedVehicle
        guard let fileName = RideStore.shared.storeImage(image, for: vehicle.id) else { return }
        vehicle.imageFileName = fileName
        VehicleStore.shared.update(vehicle)
        refreshVehicle()
    }

    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
        picker.dismiss(animated: true)
    }

    // MARK: - 主题

    private func applyTheme() {
        let theme = Theme.shared
        view.backgroundColor = theme.background
        headerView.backgroundColor = theme.background
        titleLabel.textColor = theme.text
        subtitleLabel.textColor = theme.secondaryText

        [blePill, wifiPill].forEach { $0.rd_applyCardStyle(radius: 17) }

        heroCard.rd_applyCardStyle()
        quickGrid.arrangedSubviews.forEach { $0.rd_applyCardStyle(radius: Theme.mediumRadius) }
        castCard.rd_applyCardStyle()
        recentCard.rd_applyCardStyle()

        heroWatermark.textColor = theme.text
        bikeNameLabel.textColor = theme.text
        bikeCategoryLabel.textColor = theme.secondaryText
        switchButton.backgroundColor = theme.background
        switchButton.layer.borderWidth = 1.0 / UIScreen.main.scale
        switchButton.layer.borderColor = theme.border.cgColor
        switchButton.setTitleColor(theme.secondaryText, for: .normal)

        liveSpeedLabel.textColor = theme.text
        liveDistanceLabel.textColor = theme.text
        liveLeanLabel.textColor = theme.orange
        secondaryLabels.forEach { $0.textColor = theme.secondaryText }

        let colors = [theme.green, theme.orange, theme.text, theme.blue]
        zip(quickValueLabels, colors).forEach { $0.0.textColor = $0.1 }
        zip(quickIcons, colors).forEach { $0.0.tintColor = $0.1 }

        castTitleLabel.textColor = theme.text
        castPlaceholderLabel.textColor = theme.secondaryText
        castPlaceholderIcon.tintColor = theme.secondaryText
        dashLayer.strokeColor = theme.border.cgColor

        recentDistanceLabel.textColor = theme.text
        recentDurationLabel.textColor = theme.text
        recentLeanLabel.textColor = theme.orange
        recentMoreButton.setTitleColor(theme.secondaryText, for: .normal)

        refreshConnections()
        refreshCarPlay()
        silhouette.setNeedsDisplay()
    }
}
