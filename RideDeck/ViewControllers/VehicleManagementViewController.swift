import UIKit
import CoreLocation
import NetworkExtension

/// 车辆列表行：缩略图 + 名称/类别/备注 + 当前选中勾选，全部 Auto Layout。
private final class VehicleRowView: UIView {

    var onTap: (() -> Void)?

    private let thumbnail = UIImageView()
    private let nameLabel = UILabel()
    private let metaLabel = UILabel()
    private let noteLabel = UILabel()
    private let checkView = UIImageView(image: UIImage(systemName: "checkmark.circle.fill"))

    init(vehicle: Vehicle, isSelected: Bool) {
        super.init(frame: .zero)
        isUserInteractionEnabled = true
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(handleTap)))
        heightAnchor.constraint(greaterThanOrEqualToConstant: 64).isActive = true

        // 本地相册图片优先；没有图片时显示 SF Symbol 占位。
        if let image = RideStore.shared.vehicleThumbnail(for: vehicle.imageFileName, maxPixelSize: 192) {
            thumbnail.image = image
            thumbnail.contentMode = .scaleAspectFill
        } else {
            thumbnail.image = UIImage(systemName: "car.fill")
            thumbnail.tintColor = Theme.shared.secondaryText
            thumbnail.contentMode = .scaleAspectFit
        }
        thumbnail.backgroundColor = Theme.shared.border
        thumbnail.clipsToBounds = true
        thumbnail.layer.cornerRadius = Theme.smallRadius

        nameLabel.text = vehicle.name
        nameLabel.rd_useFont(size: GlassDesign.body, weight: .semibold)
        nameLabel.numberOfLines = 0
        nameLabel.textColor = Theme.shared.text

        metaLabel.text = {
            var parts: [String] = []
            if vehicle.resolvedBrand != .other { parts.append(vehicle.resolvedBrand.displayName) }
            parts.append(vehicle.projectionModel?.title ?? vehicle.category.displayName)
            if isSelected { parts.append("当前用车") }
            return parts.joined(separator: " · ")
        }()
        metaLabel.font = .preferredFont(forTextStyle: .footnote)
        metaLabel.textColor = isSelected ? Theme.shared.green : Theme.shared.secondaryText

        noteLabel.text = vehicle.note.isEmpty ? nil : vehicle.note
        noteLabel.font = .preferredFont(forTextStyle: .footnote)
        noteLabel.textColor = Theme.shared.secondaryText
        noteLabel.numberOfLines = 1

        checkView.tintColor = Theme.shared.green
        checkView.contentMode = .scaleAspectFit
        checkView.isHidden = !isSelected

        let labels = UIStackView(arrangedSubviews: [nameLabel, metaLabel, noteLabel])
        labels.axis = .vertical
        labels.spacing = 2

        [thumbnail, labels, checkView].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            addSubview($0)
        }
        NSLayoutConstraint.activate([
            thumbnail.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            thumbnail.centerYAnchor.constraint(equalTo: centerYAnchor),
            thumbnail.widthAnchor.constraint(equalToConstant: 48),
            thumbnail.heightAnchor.constraint(equalTo: thumbnail.widthAnchor),

            labels.leadingAnchor.constraint(equalTo: thumbnail.trailingAnchor, constant: 12),
            labels.trailingAnchor.constraint(equalTo: checkView.leadingAnchor, constant: -8),
            labels.centerYAnchor.constraint(equalTo: centerYAnchor),
            labels.topAnchor.constraint(greaterThanOrEqualTo: topAnchor, constant: 2),
            labels.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -2),

            checkView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            checkView.centerYAnchor.constraint(equalTo: centerYAnchor),
            checkView.widthAnchor.constraint(equalToConstant: 22),
            checkView.heightAnchor.constraint(equalToConstant: 22)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    @objc private func handleTap() { onTap?() }
}

/// 多车辆管理：列表展示/编辑/删除/切换，数据统一走 VehicleStore，主页会在回到前台时同步。
final class VehicleManagementViewController: RDSettingsPageHost {

    init() { super.init(title: "车辆管理") }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .add,
                                                            target: self,
                                                            action: #selector(addVehicle))
        settingsPage.tableView.rowHeight = UITableView.automaticDimension
        settingsPage.tableView.estimatedRowHeight = 76
    }

    override func buildSections() -> [SettingsSection] {
        let vehicles = VehicleStore.shared.vehicles
        let selectedID = VehicleStore.shared.selectedVehicle.id
        var rows: [SettingsRow] = vehicles.map { vehicle in
            let rowView = VehicleRowView(vehicle: vehicle, isSelected: vehicle.id == selectedID)
            rowView.onTap = { [weak self] in self?.edit(vehicle) }
            var row = SettingsRow.view(rowView)
            row.title = vehicle.name // 左滑删除确认框使用
            row.onDelete = { [weak self] in self?.delete(vehicle) }
            return row
        }
        if rows.isEmpty {
            rows = [.info("暂无车辆", "点击右上角 + 新增")]
        }
        return [
            SettingsSection("我的车辆（\(vehicles.count)）",
                            footer: "点击车辆编辑；勾选的车辆是主页车型卡片和新骑行记录使用的当前用车。切换车辆请在主页车型卡片上选择。",
                            rows)
        ]
    }

    @objc private func addVehicle() {
        navigationController?.pushViewController(VehicleEditViewController(vehicle: nil), animated: true)
    }

    private func edit(_ vehicle: Vehicle) {
        navigationController?.pushViewController(VehicleEditViewController(vehicle: vehicle), animated: true)
    }

    /// 左滑删除的二次确认由 SettingsPageController 提供，这里只负责落库并刷新。
    private func delete(_ vehicle: Vehicle) {
        VehicleStore.shared.delete(vehicle)
        reloadPage()
    }
}

/// 新增/编辑车辆页：字段、类别选择、相册图片与删除确认。
final class VehicleEditViewController: RDSettingsPageHost,
                                       UIImagePickerControllerDelegate,
                                       UINavigationControllerDelegate,
                                       CLLocationManagerDelegate {

    private let isNew: Bool
    private let showConnection: Bool
    private var draft: Vehicle
    private let nameField = UITextField()
    private let noteField = UITextField()
    private let wifiSSIDField = UITextField()
    private let wifiPasswordField = UITextField()
    private let wifiOpenSwitch = UISwitch()
    private let wifiChannelField = UITextField()
    private let bluetoothNameField = UITextField()
    private let bluetoothIdentifierField = UITextField()
    private let modelMenu = ChoiceMenu(items: ["未指定型号"])
    private var modelChoices: [VehicleModelPreset] = []
    private let brandMenu = ChoiceMenu(items: VehicleBrand.allCases.map(\.displayName))
    /// 五个手把按键各用一个下拉菜单；按键集合扩展时这里自动跟随。
    private var handlebarMenus: [HandlebarKey: ChoiceMenu] = [:]
    private let photoHintLabel = StatusLabel()
    private let bluetoothHintLabel = StatusLabel()
    private var pendingImage: UIImage?
    /// 保存时删除的旧图片；选择新图会取消这次恢复默认。
    private var removingPhotoFileName: String?
    private var awaitingWiFiReturn = false
    private var awaitingBluetoothReturn = false
    private var readingWiFi = false
    /// 读取 Wi-FI 名称专用的定位管理器：保留实例才能收到授权/精度变化回调（CarWithin 同样做法）。
    private let wifiLocationManager = CLLocationManager()
    private var awaitingWiFiPermission = false
    /// 每次读取的代号，用于忽略过期回调与超时任务。
    private var wifiFetchGeneration = 0
    private var wifiTimeout: DispatchWorkItem?
    /// 本次绑定 Wi-Fi 已读取的次数，用于 0.5/1.2 秒的分级重试。
    private var wifiReadAttempt = 0
    /// 是否已经为读取 Wi-Fi 名称请求过临时精确位置（每次进入绑定流程只请求一次）。
    private var requestedFullAccuracy = false
    private var learningAlert: UIAlertController?

    init(vehicle: Vehicle?, showConnection: Bool = false) {
        self.isNew = vehicle == nil
        self.showConnection = showConnection
        self.draft = vehicle ?? Vehicle(name: "", category: .sport)
        super.init(title: vehicle == nil ? "新增车辆" : "编辑车辆")
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func viewDidLoad() {
        super.viewDidLoad()
        wifiLocationManager.delegate = self
        nameField.text = draft.name
        noteField.text = draft.note
        wifiSSIDField.text = draft.wifiSSID
        wifiPasswordField.text = draft.wifiPassword
        wifiOpenSwitch.isOn = draft.wifiIsOpen ?? false
        wifiChannelField.text = String(draft.wifiChannel ?? 36)
        wifiChannelField.keyboardType = .numberPad
        bluetoothNameField.text = draft.bluetoothName
        bluetoothIdentifierField.text = draft.bluetoothIdentifier
        wifiPasswordField.isSecureTextEntry = true
        syncModelMenu()
        modelMenu.addTarget(self, action: #selector(modelChanged(_:)), for: .valueChanged)
        let brands = VehicleBrand.allCases
        brandMenu.selectedSegmentIndex = brands.firstIndex(of: draft.resolvedBrand) ?? 0
        brandMenu.addTarget(self, action: #selector(brandChanged(_:)), for: .valueChanged)
        for key in HandlebarKey.allCases {
            handlebarMenu(for: key)
        }
        photoHintLabel.text = "从相册选图后，保存时写入本机 Documents/VehicleImages。"
        bluetoothHintLabel.text = "蓝牙绑定会扫描附近的仪表；也可在下方手动填写。"
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(appDidBecomeActive),
                                               name: UIApplication.didBecomeActiveNotification,
                                               object: nil)
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: isNew ? "添加" : "保存",
                                                            style: .done,
                                                            target: self,
                                                            action: #selector(save))
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        // 弹出学习提示不是退出编辑页，不能在这时取消学习。
        if (isMovingFromParent || isBeingDismissed || navigationController?.isBeingDismissed == true),
           learningAlert != nil {
            HandlebarKeyService.shared.cancelLearning()
            learningAlert?.dismiss(animated: false)
            learningAlert = nil
        }
    }

    override func buildSections() -> [SettingsSection] {
        let photoDetail: () -> String? = { [weak self] in
            guard let self else { return nil }
            if self.removingPhotoFileName != nil { return "保存后恢复默认" }
            if self.pendingImage != nil { return "已选择新图片" }
            return self.draft.imageFileName == nil ? "未设置" : "已设置"
        }
        var rows: [SettingsRow] = [
            .control("品牌", icon: ("tag.fill", .systemIndigo), brandMenu),
            .control("型号", icon: ("car.fill", .systemTeal), modelMenu),
            .field("名称", nameField, placeholder: isNew ? "默认使用所选型号，可修改" : "请输入车辆名称"),
            .field("备注", noteField, placeholder: "可选"),
            .action("车辆图片",
                    icon: ("photo", .systemBlue),
                    detail: photoDetail) { [weak self] in
                self?.pickPhoto()
            },
            .note(photoHintLabel)
        ]
        if removingPhotoFileName != nil {
            rows.append(.info("车辆图片", "保存后恢复默认图片"))
        } else if draft.imageFileName != nil || pendingImage != nil {
            rows.append(.action("恢复默认图片",
                                icon: ("arrow.uturn.backward", .systemGray),
                                destructive: true) { [weak self] in self?.confirmResetPhoto() })
        }
        let connectionRows: [SettingsRow] = [
            .action("绑定 Wi-Fi",
                    icon: ("wifi", .systemBlue),
                    detail: { [weak self] in self?.enteredWiFiSSID ?? "未绑定" }) { [weak self] in
                self?.bindWiFiFromSystem()
            },
            .action("绑定蓝牙",
                    icon: ("bluetooth", .systemBlue),
                    detail: { [weak self] in self?.draft.boundBluetoothDescription ?? "未绑定" }) { [weak self] in
                self?.bindBluetoothFromSystem()
            },
            .note(bluetoothHintLabel),
            .field("Wi-Fi 名称", wifiSSIDField, placeholder: "仪表热点 SSID"),
            .field("Wi-Fi 密码", wifiPasswordField, placeholder: "受保护热点密码"),
            .control("开放网络（无密码）", wifiOpenSwitch),
            .field("兼容信道（1–196）", wifiChannelField, placeholder: "36"),
            .field("蓝牙名称", bluetoothNameField, placeholder: "例如 CFMOTO-58b04a"),
            .field("蓝牙标识", bluetoothIdentifierField, placeholder: "可选，UUID 精确绑定")
        ]
        var sections = [
            SettingsSection("车辆信息", footer: "车辆图片仅保存在 iPhone 本机，不会上传。", rows),
            SettingsSection("车辆连接绑定",
                            footer: "连接绑定按车辆保存，改完请点右上角“保存”。清空已有的 Wi-Fi 名称时，必须确认解除绑定。",
                            connectionRows)
        ]
        if showConnection { sections.swapAt(0, 1) }
        if !isNew {
            let vehicle = draft
            sections.append(SettingsSection("车辆专属输出", [
                .page("投屏画面与输出", icon: ("airplayvideo", .systemOrange),
                      detail: { VehicleOutputSettings(vehicle: vehicle).effectiveOutputTitle }) {
                    RDOutputSettingsViewController(vehicle: vehicle)
                }
            ]))
        }
        if draft.isCfmoto {
            var keyRows: [SettingsRow] = []
            for key in HandlebarKey.allCases {
                let menu = handlebarMenu(for: key)
                menu.selectedSegmentIndex = HandlebarAction.allCases.firstIndex(of: draft.handlebarAction(for: key)) ?? 0
                keyRows.append(.control(key.title, icon: (key.symbol, .systemTeal), menu))
                guard HandlebarInputPolicy.learnableKeys.contains(key) else { continue }
                let verb = draft.handlebarSignature(for: key) == nil ? "学习" : "重新学习"
                keyRows.append(.action("\(verb)\(key.title)",
                                       icon: ("hand.tap", Theme.shared.orange),
                                       detail: { [weak self] in self?.learningDetail(for: key) }) { [weak self] in
                    self?.beginHandlebarLearning(key)
                })
            }
            sections.append(SettingsSection("手把按键",
                                            footer: "只需学习上、下、SET 三个实体键。双击上、下键会自动识别，只需设置动作。学习前请连接仪表，保持 RideDeck 在前台并暂停音乐。按键设置按车辆保存。",
                                            keyRows))
        }
        if !isNew {
            let vehicle = draft
            sections.append(SettingsSection("车辆手账", [
                .page("保养与补能", icon: ("wrench.and.screwdriver", .systemOrange)) {
                    VehicleCareViewController(vehicle: vehicle)
                }
            ]))
            sections.append(SettingsSection([
                .action("设为当前车辆",
                        icon: ("checkmark.circle.fill", .systemGreen)) { [weak self] in
                    self?.useAsCurrent()
                },
                .action("删除车辆",
                        icon: ("trash", Theme.shared.destructive),
                        destructive: true) { [weak self] in
                    self?.confirmDelete()
                }
            ]))
        }
        return sections
    }

    private func syncModelMenu() {
        modelChoices = VehicleModelCatalog.models(for: draft.resolvedBrand)
        let index = modelChoices.firstIndex { $0.id == draft.modelID }.map { $0 + 1 } ?? 0
        modelMenu.replaceItems(["未指定型号"] + modelChoices.map(\.selectionTitle), selectedIndex: index)
        modelMenu.isEnabled = !modelChoices.isEmpty
    }

    @objc private func modelChanged(_ sender: ChoiceMenu) {
        let index = sender.selectedSegmentIndex - 1
        selectModel(modelChoices.indices.contains(index) ? modelChoices[index] : nil)
        reloadPage()
    }

    @objc private func brandChanged(_ sender: ChoiceMenu) {
        let brands = VehicleBrand.allCases
        guard brands.indices.contains(sender.selectedSegmentIndex) else { return }
        let brand = brands[sender.selectedSegmentIndex]
        if draft.resolvedBrand != brand { selectModel(nil) }
        draft.brand = brand
        syncModelMenu()
        // 品牌决定是否显示手把按键分组；先收起键盘，页面才会立即重建。
        view.endEditing(true)
        reloadPage()
    }

    private func selectModel(_ model: VehicleModelPreset?) {
        if isNew {
            nameField.text = VehicleModelCatalog.suggestedName(current: nameField.text ?? "",
                                                               previousModel: draft.projectionModel,
                                                               nextModel: model)
        }
        draft.selectProjectionModel(model)
    }

    @objc private func handlebarActionChanged(_ sender: ChoiceMenu) {
        guard let raw = sender.accessibilityIdentifier,
              let key = HandlebarKey(rawValue: raw),
              HandlebarAction.allCases.indices.contains(sender.selectedSegmentIndex) else { return }
        draft.setHandlebarAction(HandlebarAction.allCases[sender.selectedSegmentIndex], for: key)
    }

    /// 菜单只在第一次访问时创建，之后复用同一个控件；分组重建不会丢失选中项。
    @discardableResult
    private func handlebarMenu(for key: HandlebarKey) -> ChoiceMenu {
        if let existing = handlebarMenus[key] { return existing }
        let menu = ChoiceMenu(items: HandlebarAction.allCases.map(\.title))
        menu.selectedSegmentIndex = HandlebarAction.allCases.firstIndex(of: draft.handlebarAction(for: key)) ?? 0
        menu.accessibilityIdentifier = key.rawValue
        menu.addTarget(self, action: #selector(handlebarActionChanged(_:)), for: .valueChanged)
        handlebarMenus[key] = menu
        return menu
    }

    // MARK: - 手把按键学习

    private func learningDetail(for key: HandlebarKey) -> String? {
        guard let raw = draft.handlebarSignature(for: key) else { return "未学习" }
        if raw.hasPrefix("pxc:") { return "已学习 · 仪表按键" }
        switch HandlebarInputPolicy.canonicalSignature(raw) {
        case "volumeUp": return "已学习 · 音量加"
        case "volumeDown": return "已学习 · 音量减"
        case "togglePlayPause": return "已学习 · 播放/暂停"
        case "nextTrack": return "已学习 · 下一曲"
        case "previousTrack": return "已学习 · 上一曲"
        default: return "已学习"
        }
    }

    private func beginHandlebarLearning(_ key: HandlebarKey) {
        guard draft.isCfmoto, HandlebarInputPolicy.learnableKeys.contains(key), learningAlert == nil else { return }
        let alert = UIAlertController(title: "学习\(key.title)",
                                      message: "请单按一次手把上的\(key.title)，不要双击。\n没有反应时，请暂停音乐，并确认这辆车的仪表或蓝牙按键已连接。",
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "取消", style: .cancel) { [weak self] _ in
            HandlebarKeyService.shared.cancelLearning()
            self?.learningAlert = nil
        })
        if draft.handlebarSignature(for: key) != nil {
            alert.addAction(UIAlertAction(title: "清除学习", style: .destructive) { [weak self] _ in
                guard let self else { return }
                HandlebarKeyService.shared.cancelLearning()
                self.learningAlert = nil
                self.draft.setHandlebarSignature(nil, for: key)
                self.persistHandlebarLearning()
                self.reloadPage()
            })
        }
        learningAlert = alert
        present(alert, animated: true) { [weak self, weak alert] in
            guard let self, let alert, self.learningAlert === alert else { return }
            HandlebarKeyService.shared.beginLearning(key) { [weak self] key, signature in
                guard let self else { return }
                self.learningAlert?.dismiss(animated: true)
                self.learningAlert = nil
                self.draft.setHandlebarSignature(signature, for: key)
                for other in HandlebarInputPolicy.learnableKeys where other != key {
                    if self.draft.handlebarSignature(for: other).map(HandlebarInputPolicy.canonicalSignature) == signature {
                        self.draft.setHandlebarSignature(nil, for: other)
                    }
                }
                self.persistHandlebarLearning()
                self.reloadPage()
            }
        }
    }

    private func persistHandlebarLearning() {
        guard !isNew, var saved = VehicleStore.shared.vehicles.first(where: { $0.id == draft.id }) else { return }
        // 按键学习即时保存；车辆编辑页上其他尚未保存的字段不跟着写入。
        saved.handlebarSignatures = draft.handlebarSignatures
        VehicleStore.shared.update(saved)
    }

    // MARK: - Wi-Fi / 蓝牙绑定

    /// 打开系统 Wi-Fi 列表；返回 App 时自动读取当前网络并提示输入密码。
    private func bindWiFiFromSystem() {
        let status = wifiLocationManager.authorizationStatus
        let precise = wifiLocationManager.accuracyAuthorization != .reducedAccuracy
        let ip = ReceiverConfiguration.wifiIPv4Address() ?? "无"
        log("[Wi-Fi] 绑定请求：定位 \(describe(status))，\(precise ? "精确位置" : "大致位置")，当前 Wi-Fi IP \(ip)")
        switch status {
        case .denied, .restricted:
            showWiFiManualAlert(title: "定位权限未开启",
                                message: "读取当前 Wi-Fi 名称需要定位权限，iOS 14 起还要求“精确位置”。请到“设置 → 隐私与安全性 → 定位服务”允许 RideDeck，或直接手动填写 Wi-Fi 名称。")
            return
        case .notDetermined:
            awaitingWiFiPermission = true
            wifiLocationManager.requestWhenInUseAuthorization()
            showAlert("需要定位权限",
                      "允许定位后才能读取当前 Wi-Fi 名称；允许后会自动打开 Wi-Fi 设置，也可以直接手动填写。")
            return
        default:
            break
        }
        if !precise {
            log("[Wi-Fi] 定位仅“大致位置”，可能读不到 Wi-Fi 名称")
        }
        awaitingWiFiReturn = true
        wifiReadAttempt = 0
        requestedFullAccuracy = false
        openSystemSettings("App-Prefs:root=WIFI")
    }

    /// 用户刚允许定位：继续绑定流程，直接带去系统 Wi-Fi 列表（CarWithin 的授权回调同样续跑）。
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard awaitingWiFiPermission else { return }
        awaitingWiFiPermission = false
        guard manager.authorizationStatus == .authorizedWhenInUse || manager.authorizationStatus == .authorizedAlways else {
            log("[Wi-Fi] 用户未允许定位，改为手动填写")
            return
        }
        log("[Wi-Fi] 定位权限已允许，继续打开 Wi-Fi 列表")
        awaitingWiFiReturn = true
        wifiReadAttempt = 0
        requestedFullAccuracy = false
        openSystemSettings("App-Prefs:root=WIFI")
    }

    /// 打开系统蓝牙列表；返回 App 时扫描附近设备供选择。
    private func bindBluetoothFromSystem() {
        log("[蓝牙] 打开系统蓝牙设置页")
        awaitingBluetoothReturn = true
        openSystemSettings("App-Prefs:root=Bluetooth")
    }

    @objc private func appDidBecomeActive() {
        if awaitingWiFiReturn {
            log("[Wi-Fi] 已回到 App，开始读取当前网络")
            readCurrentWiFi()
        }
        if awaitingBluetoothReturn {
            awaitingBluetoothReturn = false
            scanBluetoothDevices()
        }
    }

    private func openSystemSettings(_ path: String) {
        guard let url = URL(string: path) else { return }
        log("[系统] 打开设置页 \(path)")
        UIApplication.shared.open(url, options: [:]) { [weak self] opened in
            guard !opened else { return }
            DispatchQueue.main.async {
                self?.log("[系统] 无法直接打开设置页 \(path)")
                self?.showAlert("请手动打开系统设置",
                                "系统不允许直接跳转，请前往“设置 → 无线局域网 / 蓝牙”完成连接，再回到 RideDeck 重新点一次。")
            }
        }
    }

    private func readCurrentWiFi() {
        guard !readingWiFi else { return }
        readingWiFi = true
        wifiReadAttempt += 1
        wifiFetchGeneration += 1
        let generation = wifiFetchGeneration
        let auth = wifiLocationManager.authorizationStatus
        let precise = wifiLocationManager.accuracyAuthorization != .reducedAccuracy
        let ip = ReceiverConfiguration.wifiIPv4Address() ?? "无"
        if !precise, !requestedFullAccuracy,
           auth == .authorizedWhenInUse || auth == .authorizedAlways {
            requestedFullAccuracy = true
            log("[Wi-Fi] 请求临时精确定位，用于读取 Wi-Fi 名称")
            wifiLocationManager.requestTemporaryFullAccuracyAuthorization(withPurposeKey: "WiFiName") { [weak self] error in
                if let error {
                    self?.log("[Wi-Fi] 临时精确位置申请失败：\(error.localizedDescription)")
                }
            }
        }
        log("[Wi-Fi] 第 \(wifiReadAttempt) 次读取当前网络（定位 \(describe(auth))，\(precise ? "精确位置" : "大致位置")，Wi-Fi IP \(ip)）")

        // fetchCurrent 偶尔不回调，4 秒超时兜底，避免一直停在“读取中”。
        wifiTimeout?.cancel()
        let timeout = DispatchWorkItem { [weak self] in
            guard let self, self.wifiFetchGeneration == generation, self.readingWiFi else { return }
            self.readingWiFi = false
            self.log("[Wi-Fi] 读取超时：fetchCurrent 4 秒未回调")
            self.finishWiFiReadFailure(auth: auth, precise: precise)
        }
        wifiTimeout = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: timeout)

        NEHotspotNetwork.fetchCurrent { [weak self] network in
            DispatchQueue.main.async {
                guard let self, self.wifiFetchGeneration == generation else { return }
                self.wifiTimeout?.cancel()
                self.wifiTimeout = nil
                self.readingWiFi = false
                if let network, !network.ssid.isEmpty {
                    let ssid = network.ssid
                    self.awaitingWiFiReturn = false
                    self.wifiReadAttempt = 0
                    self.log("[Wi-Fi] 读取成功：\(ssid)")
                    self.promptWiFiPassword(ssid, isOpen: !network.isSecure)
                    return
                }
                let reason = self.wifiReadFailureReason(auth: auth, precise: precise)
                self.log("[Wi-Fi] 第 \(self.wifiReadAttempt) 次读取为空：\(reason)")
                // 刚从系统设置切回来时网络信息可能还没就绪，分级重试两次。
                if self.awaitingWiFiReturn, self.wifiReadAttempt < 3 {
                    let delay = [0.5, 1.2][min(self.wifiReadAttempt - 1, 1)]
                    DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                        self?.readCurrentWiFi()
                    }
                    return
                }
                self.finishWiFiReadFailure(auth: auth, precise: precise)
            }
        }
    }

    /// 读取失败不修改表单，避免把别的车辆上次连接的热点写入本车。
    private func finishWiFiReadFailure(auth: CLAuthorizationStatus, precise: Bool) {
        awaitingWiFiReturn = false
        wifiReadAttempt = 0
        showWiFiManualAlert(title: "未读取到 Wi-Fi 名称",
                            message: wifiReadFailureReason(auth: auth, precise: precise) + "\n\n此车辆的 Wi-Fi 配置未改动。")
    }

    private func wifiReadFailureReason(auth: CLAuthorizationStatus, precise: Bool) -> String {
        switch auth {
        case .denied, .restricted:
            return "定位权限未开启。请到“设置 → 隐私与安全性 → 定位服务”允许 RideDeck，或手动填写 Wi-Fi 名称。"
        case .notDetermined:
            return "还没有允许定位。允许定位后重试，或手动填写 Wi-Fi 名称。"
        default:
            break
        }
        if !precise {
            return "定位只有“大致位置”，iOS 不允许读取 Wi-Fi 名称。请在定位设置里打开“精确位置”，或手动填写。"
        }
        if let ip = ReceiverConfiguration.wifiIPv4Address() {
            return "手机已连上 Wi-Fi（\(ip)），但系统没有返回名称：当前安装包的签名缺少 Wi-Fi 信息权限（Access WiFi Information）。重新签名时勾选该能力即可自动读取，现在请手动填写。"
        }
        return "手机当前没有 Wi-Fi 地址。请先在系统设置连上仪表热点，或手动填写名称。"
    }

    /// 读不到名称时的兜底：允许手动填写，或去开启精确定位后重试。
    private func showWiFiManualAlert(title: String, message: String) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "手动填写", style: .default) { [weak self] _ in
            guard let self else { return }
            self.log("[Wi-Fi] 用户选择手动填写 Wi-Fi 名称")
            self.reloadPage()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                self?.wifiSSIDField.becomeFirstResponder()
            }
        })
        alert.addAction(UIAlertAction(title: "重新读取", style: .default) { [weak self] _ in
            guard let self else { return }
            self.awaitingWiFiReturn = true
            self.wifiReadAttempt = 0
            self.readCurrentWiFi()
        })
        alert.addAction(UIAlertAction(title: "打开定位设置", style: .default) { [weak self] _ in
            self?.openSystemSettings("App-Prefs:root=PRIVACY&path=LOCATION")
        })
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        present(alert, animated: true)
    }

    private func describe(_ status: CLAuthorizationStatus) -> String {
        switch status {
        case .authorizedAlways: return "始终允许"
        case .authorizedWhenInUse: return "使用期间允许"
        case .denied: return "已拒绝"
        case .restricted: return "受限制"
        case .notDetermined: return "未决定"
        @unknown default: return "未知"
        }
    }

    private func log(_ message: String) {
        DiagnosticLogStore.shared.append(message)
    }

    private func promptWiFiPassword(_ ssid: String, isOpen: Bool) {
        let alert = UIAlertController(title: isOpen ? "使用当前 Wi-Fi？" : "输入 Wi-Fi 密码",
                                      message: "已读取当前网络“\(ssid)”。请确认是这辆车的仪表热点；回到车辆页点“保存”后才会应用。",
                                      preferredStyle: .alert)
        if !isOpen {
            let currentName = wifiSSIDField.text?.trimmingCharacters(in: .whitespacesAndNewlines)
            let currentPassword = currentName == ssid ? wifiPasswordField.text : nil
            alert.addTextField { field in
                field.placeholder = "密码（手动连接可留空）"
                field.isSecureTextEntry = true
                field.text = currentPassword
            }
        }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "填入连接设置", style: .default) { [weak self, weak alert] _ in
            guard let self else { return }
            self.wifiSSIDField.text = ssid
            self.wifiPasswordField.text = alert?.textFields?.first?.text ?? ""
            self.wifiOpenSwitch.isOn = isOpen
            self.refreshPageDetails()
            self.log("[Wi-Fi] 已填入待保存的网络：\(ssid)")
        })
        present(alert, animated: true)
    }

    private func scanBluetoothDevices() {
        bluetoothHintLabel.text = "正在扫描附近的蓝牙设备…"
        log("[蓝牙] 开始扫描附近设备")
        InstrumentBluetoothService.shared.scanForBinding { [weak self] devices in
            guard let self else { return }
            self.log("[蓝牙] 扫描结束：\(devices.count) 台")
            self.bluetoothHintLabel.text = devices.isEmpty
                ? "未发现设备：请确认仪表已开机、蓝牙权限已允许。" : "已发现 \(devices.count) 台，点“绑定蓝牙”可重新扫描。"
            guard !devices.isEmpty else { return }
            let sheet = UIAlertController(title: "选择仪表蓝牙",
                                          message: "选择后会把名称与标识保存到“\(self.draft.name)”。",
                                          preferredStyle: .actionSheet)
            for device in devices.prefix(12) {
                sheet.addAction(UIAlertAction(title: device.name, style: .default) { [weak self] _ in
                    guard let self else { return }
                    self.bluetoothNameField.text = device.name
                    self.bluetoothIdentifierField.text = device.identifier
                    self.draft.bluetoothName = device.name
                    self.draft.bluetoothIdentifier = device.identifier
                    self.reloadPage()
                })
            }
            sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
            if let popover = sheet.popoverPresentationController {
                popover.sourceView = self.view
                popover.sourceRect = CGRect(x: self.view.bounds.midX, y: self.view.bounds.midY,
                                            width: 1, height: 1)
            }
            self.present(sheet, animated: true)
        }
    }

    // MARK: - 保存 / 删除

    @objc private func save() { saveVehicle(makeCurrent: false) }

    private func useAsCurrent() { saveVehicle(makeCurrent: true) }

    private var enteredWiFiSSID: String? {
        guard let ssid = wifiSSIDField.text?.trimmingCharacters(in: .whitespacesAndNewlines), !ssid.isEmpty else { return nil }
        return ssid
    }

    private func saveVehicle(makeCurrent: Bool,
                             allowWiFiRemoval: Bool = false,
                             allowMissingConnections: Bool = false) {
        view.endEditing(true)
        if let oldSSID = draft.boundWiFiSSID, enteredWiFiSSID == nil, !allowWiFiRemoval {
            let alert = UIAlertController(title: "解除 Wi-Fi 绑定？",
                                          message: "已清空 Wi-Fi 名称。解除后将移除「\(draft.name)」的“\(oldSSID)”及其密码，不影响车辆档案或蓝牙绑定。",
                                          preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "恢复原绑定", style: .cancel) { [weak self] _ in
                guard let self else { return }
                self.wifiSSIDField.text = self.draft.wifiSSID
                self.wifiPasswordField.text = self.draft.wifiPassword
                self.wifiOpenSwitch.isOn = self.draft.wifiIsOpen ?? false
                self.wifiChannelField.text = String(self.draft.wifiChannel ?? 36)
                self.refreshPageDetails()
            })
            alert.addAction(UIAlertAction(title: "解除绑定并保存", style: .destructive) { [weak self] _ in
                self?.saveVehicle(makeCurrent: makeCurrent,
                                  allowWiFiRemoval: true,
                                  allowMissingConnections: allowMissingConnections)
            })
            present(alert, animated: true)
            return
        }
        let original = draft
        guard syncDraftFromFields(allowWiFiRemoval: allowWiFiRemoval) else { return }
        if isNew, !allowMissingConnections {
            let missing = missingConnectionBindings()
            if !missing.isEmpty {
                presentMissingConnectionPrompt(missing, makeCurrent: makeCurrent)
                return
            }
        }
        guard storePendingImage() else { draft = original; return }
        log("[车辆] 保存 \(draft.name)：Wi-Fi \(draft.wifiSSID ?? "无")，蓝牙 \(draft.bluetoothName ?? "无")，品牌 \(draft.brand?.displayName ?? "未选")")
        if isNew { VehicleStore.shared.add(draft) } else { VehicleStore.shared.update(draft) }
        if makeCurrent { VehicleStore.shared.select(draft) }
        if let removed = removingPhotoFileName {
            RideStore.shared.removeImage(fileName: removed)
            removingPhotoFileName = nil
        }
        navigationController?.popViewController(animated: true)
    }

    private func missingConnectionBindings() -> [String] {
        var missing: [String] = []
        if draft.boundWiFiSSID == nil { missing.append("仪表 Wi-Fi") }
        if draft.boundBluetoothDescription == nil { missing.append("车辆蓝牙") }
        return missing
    }

    private func presentMissingConnectionPrompt(_ missing: [String], makeCurrent: Bool) {
        let title = missing.count == 2 ? "还没有连接车辆设备" : "还没有连接\(missing[0])"
        let message = "建议先连接\(missing.joined(separator: "和"))，保存后才能使用一键启动的自动连接。也可以先保存车辆，稍后在车辆编辑页补充。"
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)

        if missing.contains("仪表 Wi-Fi") {
            alert.addAction(UIAlertAction(title: "连接仪表 Wi-Fi", style: .default) { [weak self] _ in
                self?.bindWiFiFromSystem()
            })
        }
        if missing.contains("车辆蓝牙") {
            alert.addAction(UIAlertAction(title: "连接车辆蓝牙", style: .default) { [weak self] _ in
                self?.bindBluetoothFromSystem()
            })
        }
        alert.addAction(UIAlertAction(title: "仍然保存", style: .default) { [weak self] _ in
            self?.saveVehicle(makeCurrent: makeCurrent, allowMissingConnections: true)
        })
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        present(alert, animated: true)
    }

    private func confirmDelete() {
        let alert = UIAlertController(title: "删除“\(draft.name)”？",
                                      message: "删除后无法撤销，车辆图片也会一并移除。",
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "删除", style: .destructive) { [weak self] _ in
            guard let self else { return }
            VehicleStore.shared.delete(self.draft)
            self.navigationController?.popViewController(animated: true)
        })
        present(alert, animated: true)
    }

    @discardableResult
    private func syncDraftFromFields(allowWiFiRemoval: Bool) -> Bool {
        let name = nameField.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !name.isEmpty else {
            showAlert("请输入车辆名称", "名称不能为空。")
            return false
        }
        let channelText = (wifiChannelField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard let channel = UInt8(channelText.isEmpty ? "36" : channelText), (1...196).contains(channel) else {
            showAlert("Wi-Fi 信道无效", "请输入 1–196，或留空使用 36。")
            return false
        }
        guard draft.applyWiFiEdit(ssid: enteredWiFiSSID, password: wifiPasswordField.text, channel: channel,
                                  isOpen: wifiOpenSwitch.isOn, allowRemoval: allowWiFiRemoval) else { return false }
        draft.name = name
        draft.note = noteField.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        draft.bluetoothName = bluetoothNameField.text?.trimmingCharacters(in: .whitespacesAndNewlines)
        draft.bluetoothIdentifier = bluetoothIdentifierField.text?.trimmingCharacters(in: .whitespacesAndNewlines)
        return true
    }

    @discardableResult
    private func storePendingImage() -> Bool {
        guard let image = pendingImage else { return true }
        guard let fileName = RideStore.shared.storeImage(image, for: draft.id) else {
            showAlert("图片保存失败", "请重试或换一张图片。")
            return false
        }
        draft.imageFileName = fileName
        pendingImage = nil
        return true
    }

    // MARK: - 相册选图

    private func confirmResetPhoto() {
        let alert = UIAlertController(title: "恢复默认车辆图片？",
                                      message: "保存后会删除当前自定义图片，主页改回按车型显示的默认图。",
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "恢复默认", style: .destructive) { [weak self] _ in
            guard let self else { return }
            self.removingPhotoFileName = self.draft.imageFileName
            self.pendingImage = nil
            self.draft.imageFileName = nil
            self.photoHintLabel.text = "保存后恢复默认图片。"
            self.reloadPage()
        })
        present(alert, animated: true)
    }

    private func pickPhoto() {
        guard UIImagePickerController.isSourceTypeAvailable(.photoLibrary) else {
            showAlert("相册不可用", "当前设备无法访问相册。")
            return
        }
        let picker = UIImagePickerController()
        picker.sourceType = .photoLibrary
        picker.allowsEditing = false
        picker.delegate = self
        present(picker, animated: true)
    }

    func imagePickerController(_ picker: UIImagePickerController,
                               didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
        defer { picker.dismiss(animated: true) }
        guard let image = info[.originalImage] as? UIImage else { return }
        pendingImage = image
        removingPhotoFileName = nil
        // StatusLabel.text 变化会通知 SettingsPageController 重新测量这一行。
        photoHintLabel.text = "已选择新图片，保存后生效。"
        refreshPageDetails()
    }

    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
        picker.dismiss(animated: true)
    }

    private func showAlert(_ title: String, _ message: String) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "好", style: .default))
        present(alert, animated: true)
    }
}
