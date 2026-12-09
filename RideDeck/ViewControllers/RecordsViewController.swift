import UIKit

/// 骑行记录列表：日期时间 + 右箭头，三格里程/时长/最大倾角（橙）。
/// 点击卡片进入 RideDetailViewController(record:)；无记录时显示空状态。
final class RecordsViewController: UIViewController {

    private let headerView = UIView()
    private let headerContent = UIStackView()
    private var readingColumns = 3
    private let titleLabel = UIView.rd_label("骑行记录", size: GlassDesign.pageTitle, weight: .semibold)
    private let manageButton = UIButton(type: .system)
    private let selectAllButton = UIButton(type: .system)
    private let deleteButton = UIButton(type: .system)

    private let scrollView = UIScrollView()
    private let contentStack = UIStackView()

    private let emptyView = UIView()
    private let emptyIcon = UIImageView(image: UIImage(systemName: "bicycle"))
    private let emptyTitle = UIView.rd_label("暂无骑行记录", size: GlassDesign.sectionTitle, weight: .semibold)
    private let emptyHint = UIView.rd_label("开始骑行后，记录会显示在这里", size: GlassDesign.caption)

    private var records: [RideRecord] = []
    private var isManaging = false
    private var selectedIDs: Set<UUID> = []

    // MARK: - 生命周期

    override func viewDidLoad() {
        super.viewDidLoad()
        view.rd_applyCardStyle(radius: 0, role: .backdrop)
        setupHeader()
        setupScroll()
        buildEmptyState()
        registerNotifications()
        reload()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: false)
        reload()
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    // MARK: - 页面搭建

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        scrollView.rd_reserveDock(in: self)
        let width = view.safeAreaLayoutGuide.layoutFrame.width
        let largeType = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        let axis: NSLayoutConstraint.Axis = (isManaging && width < 420) || largeType ? .vertical : .horizontal
        if headerContent.axis != axis {
            headerContent.axis = axis
            headerContent.alignment = axis == .vertical ? .fill : .center
        }
        let columns = GlassDesign.columns(width: width - 2 * (GlassDesign.inset + GlassDesign.cardInset),
                                          preferred: 3, largeType: largeType)
        guard columns != readingColumns else { return }
        readingColumns = columns
        for card in contentStack.arrangedSubviews {
            let content = card.subviews.first { $0 is UIStackView } as? UIStackView
            (content?.arrangedSubviews.last as? RDAdaptiveGrid)?.setColumns(columns)
        }
    }

    private func setupHeader() {
        view.addSubview(headerView)
        headerView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            headerView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            headerView.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            headerView.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor)
        ])
        headerView.rd_applyCardStyle(radius: 0, role: .backdrop)
        titleLabel.numberOfLines = 0
        manageButton.setTitle("管理", for: .normal)
        selectAllButton.setTitle("全选", for: .normal)
        deleteButton.setTitle("删除", for: .normal)
        manageButton.rd_style(.quiet)
        selectAllButton.rd_style(.secondary)
        deleteButton.rd_style(.danger)
        [manageButton, selectAllButton, deleteButton].forEach {
            let width = $0.widthAnchor.constraint(greaterThanOrEqualToConstant: GlassDesign.minimumTarget)
            width.priority = UILayoutPriority(999) // Hidden arranged buttons must be allowed to collapse.
            width.isActive = true
            $0.addTarget(self, action: #selector(headerButtonTapped(_:)), for: .touchUpInside)
        }
        selectAllButton.isHidden = true
        deleteButton.isHidden = true
        let actions = UIStackView(arrangedSubviews: [selectAllButton, deleteButton, manageButton])
        actions.spacing = GlassDesign.tight
        actions.alignment = .center
        [titleLabel, actions].forEach { headerContent.addArrangedSubview($0) }
        headerContent.spacing = GlassDesign.small
        headerContent.alignment = .center
        headerContent.distribution = .equalSpacing
        headerView.rd_fill(with: headerContent, insets: .init(top: GlassDesign.tight, left: GlassDesign.inset,
                                                               bottom: GlassDesign.tight, right: GlassDesign.inset))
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
        contentStack.spacing = GlassDesign.gap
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

    private func buildEmptyState() {
        emptyIcon.contentMode = .scaleAspectFit
        emptyTitle.textAlignment = .center
        emptyHint.textAlignment = .center
        emptyTitle.numberOfLines = 0
        emptyHint.numberOfLines = 0

        let stack = UIStackView(arrangedSubviews: [emptyIcon, emptyTitle, emptyHint])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 12
        emptyView.rd_fill(with: stack)
        NSLayoutConstraint.activate([
            emptyIcon.widthAnchor.constraint(equalToConstant: 56),
            emptyIcon.heightAnchor.constraint(equalToConstant: 56),
            emptyView.heightAnchor.constraint(greaterThanOrEqualToConstant: 220)
        ])
    }

    // MARK: - 列表

    private func registerNotifications() {
        [Notification.Name.rideDeckThemeChanged, .rideStateChanged, .rideRecordsChanged,
         .rideDeckSettingsChanged].forEach {
            NotificationCenter.default.addObserver(self, selector: #selector(handle(_:)), name: $0, object: nil)
        }
    }

    @objc private func handle(_ notification: Notification) {
        switch notification.name {
        case .rideDeckThemeChanged, .rideStateChanged, .rideRecordsChanged, .rideDeckSettingsChanged:
            reload()
        default:
            break
        }
    }

    private func reload() {
        let offset = scrollView.contentOffset
        records = RideStore.shared.records()
        selectedIDs.formIntersection(Set(records.map(\.id)))
        contentStack.arrangedSubviews.forEach { $0.removeFromSuperview() }

        if records.isEmpty {
            emptyView.isHidden = false
            contentStack.addArrangedSubview(emptyView)
        } else {
            emptyView.isHidden = true
            for record in records {
                contentStack.addArrangedSubview(recordCard(record))
            }
        }
        updateManagementButtons()
        applyTheme()
        scrollView.contentOffset = offset
    }

    private func recordCard(_ record: RideRecord) -> UIView {
        let card = UIView.rd_card(role: .row)

        let dateLabel = UIView.rd_label(record.formattedDate, size: GlassDesign.body, weight: .semibold, lines: 0)
        let trailingView: UIView
        if isManaging {
            let selected = selectedIDs.contains(record.id)
            let mark = UIImageView(image: UIImage(systemName: selected ? "checkmark.circle.fill" : "circle"))
            mark.tintColor = selected ? Theme.shared.orange : Theme.shared.secondaryText
            mark.contentMode = .scaleAspectFit
            NSLayoutConstraint.activate([
                mark.widthAnchor.constraint(equalToConstant: 24),
                mark.heightAnchor.constraint(equalToConstant: 24)
            ])
            mark.accessibilityLabel = selected ? "已选择" : "未选择"
            trailingView = mark
        } else {
            trailingView = UIView.rd_label("›", size: 20, weight: .medium,
                                           color: Theme.shared.lightText)
        }
        let header = UIStackView(arrangedSubviews: [dateLabel, trailingView])
        header.axis = .horizontal
        header.alignment = .center
        header.distribution = .equalSpacing

        let grid = RDAdaptiveGrid()
        let units = SettingsStore.shared.unitSystem
        grid.setItems([
            metric(value: units.formattedDistance(record.distance), unit: units.distanceUnit, caption: "里程", orange: false),
            metric(value: "\(record.durationMinutes)", unit: "min", caption: "时长", orange: false),
            metric(value: "\(Int(record.maxLean.rounded()))", unit: "°", caption: "最大倾角", orange: true)
        ], columns: readingColumns)

        let stack = UIStackView(arrangedSubviews: [header, grid])
        stack.axis = .vertical
        stack.spacing = GlassDesign.gap
        card.rd_fill(with: stack, insets: UIEdgeInsets(top: GlassDesign.inset, left: GlassDesign.cardInset,
                                                      bottom: GlassDesign.inset, right: GlassDesign.cardInset))

        card.accessibilityIdentifier = record.id.uuidString
        card.isUserInteractionEnabled = true
        card.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(cardTapped(_:))))
        return card
    }

    private func metric(value: String, unit: String, caption: String, orange: Bool) -> UIView {
        let valueLabel = UIView.rd_label(value, size: GlassDesign.readout, weight: .semibold,
                                        color: orange ? Theme.shared.lean : Theme.shared.text)
        valueLabel.rd_useFont(size: GlassDesign.readout, weight: .semibold, monospaced: true)
        valueLabel.adjustsFontSizeToFitWidth = true
        valueLabel.minimumScaleFactor = 0.75
        let valueStack = UIStackView(arrangedSubviews: [
            valueLabel,
            UIView.rd_label(unit, size: GlassDesign.caption, weight: .medium, color: Theme.shared.secondaryText)
        ])
        valueStack.axis = .horizontal
        valueStack.alignment = .firstBaseline
        valueStack.spacing = 2

        let captionLabel = UIView.rd_label(caption, size: GlassDesign.caption, color: Theme.shared.secondaryText)
        let cell = UIStackView(arrangedSubviews: [valueStack, captionLabel])
        cell.axis = .vertical
        cell.alignment = .leading
        cell.spacing = 4
        return cell
    }

    @objc private func cardTapped(_ gesture: UITapGestureRecognizer) {
        guard let identifier = gesture.view?.accessibilityIdentifier,
              let id = UUID(uuidString: identifier),
              let record = records.first(where: { $0.id == id }) else { return }
        if isManaging {
            if selectedIDs.contains(id) { selectedIDs.remove(id) } else { selectedIDs.insert(id) }
            reload()
            return
        }
        let detail = RideDetailViewController(record: record)
        if let navigationController {
            navigationController.pushViewController(detail, animated: true)
        } else {
            present(detail, animated: true)
        }
    }

    @objc private func headerButtonTapped(_ sender: UIButton) {
        switch sender {
        case manageButton:
            isManaging.toggle()
            selectedIDs.removeAll()
            reload()
        case selectAllButton:
            if selectedIDs.count == records.count {
                selectedIDs.removeAll()
            } else {
                selectedIDs = Set(records.map(\.id))
            }
            reload()
        case deleteButton:
            confirmDeletion()
        default:
            break
        }
    }

    private func updateManagementButtons() {
        manageButton.isHidden = records.isEmpty
        manageButton.setTitle(isManaging ? "完成" : "管理", for: .normal)
        selectAllButton.isHidden = !isManaging
        deleteButton.isHidden = !isManaging
        selectAllButton.setTitle(selectedIDs.count == records.count ? "取消全选" : "全选", for: .normal)
        deleteButton.isEnabled = !selectedIDs.isEmpty
    }

    private func confirmDeletion() {
        let ids = selectedIDs
        guard !ids.isEmpty else { return }
        if let currentID = RideRecorder.shared.currentRideID, ids.contains(currentID) {
            let alert = UIAlertController(title: "不能删除当前骑行",
                                          message: "正在记录或等待恢复的骑行不能删除。",
                                          preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "知道了", style: .default))
            present(alert, animated: true)
            return
        }
        let alert = UIAlertController(title: "删除骑行记录",
                                      message: "将删除 \(ids.count) 条记录，删除后无法恢复。",
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "删除", style: .destructive) { [weak self] _ in
            guard let self else { return }
            let deleted = RideStore.shared.delete(recordIDs: Array(ids))
            guard deleted > 0 else {
                let failure = UIAlertController(title: "删除失败", message: "请稍后重试。", preferredStyle: .alert)
                failure.addAction(UIAlertAction(title: "知道了", style: .default))
                self.present(failure, animated: true)
                return
            }
            self.selectedIDs.removeAll()
            self.isManaging = false
            self.reload()
        })
        present(alert, animated: true)
    }

    // MARK: - 主题

    private func applyTheme() {
        let theme = Theme.shared
        view.backgroundColor = theme.background
        titleLabel.textColor = theme.text
        emptyIcon.tintColor = theme.secondaryText
        emptyTitle.textColor = theme.text
        emptyHint.textColor = theme.secondaryText
    }
}
