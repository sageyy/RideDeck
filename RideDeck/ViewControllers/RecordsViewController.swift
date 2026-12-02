import UIKit

/// 骑行记录列表：日期时间 + 右箭头，三格里程/时长/最大倾角（橙）。
/// 点击卡片进入 RideDetailViewController(record:)；无记录时显示空状态。
final class RecordsViewController: UIViewController {

    private let headerView = UIView()
    private let titleLabel = UIView.rd_label("骑行记录", size: 22, weight: .heavy)

    private let scrollView = UIScrollView()
    private let contentStack = UIStackView()

    private let emptyView = UIView()
    private let emptyIcon = UIImageView(image: UIImage(systemName: "bicycle"))
    private let emptyTitle = UIView.rd_label("暂无骑行记录", size: 16, weight: .bold)
    private let emptyHint = UIView.rd_label("开始骑行后，记录会显示在这里", size: 13)

    private var records: [RideRecord] = []

    // MARK: - 生命周期

    override func viewDidLoad() {
        super.viewDidLoad()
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

    private func setupHeader() {
        view.addSubview(headerView)
        headerView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            headerView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            headerView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            headerView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            headerView.heightAnchor.constraint(equalToConstant: 68)
        ])
        headerView.addSubview(titleLabel)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            titleLabel.leadingAnchor.constraint(equalTo: headerView.leadingAnchor, constant: 20),
            titleLabel.centerYAnchor.constraint(equalTo: headerView.centerYAnchor)
        ])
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
            contentStack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -100),
            contentStack.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor, constant: -32)
        ])
    }

    private func buildEmptyState() {
        emptyIcon.contentMode = .scaleAspectFit
        emptyTitle.textAlignment = .center
        emptyHint.textAlignment = .center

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
        [Notification.Name.rideDeckThemeChanged, .rideStateChanged].forEach {
            NotificationCenter.default.addObserver(self, selector: #selector(handle(_:)), name: $0, object: nil)
        }
    }

    @objc private func handle(_ notification: Notification) {
        switch notification.name {
        case .rideDeckThemeChanged, .rideStateChanged:
            reload()
        default:
            break
        }
    }

    private func reload() {
        records = RideStore.shared.records()
        contentStack.arrangedSubviews.forEach { $0.removeFromSuperview() }

        if records.isEmpty {
            emptyView.isHidden = false
            contentStack.addArrangedSubview(emptyView)
        } else {
            emptyView.isHidden = true
            for (index, record) in records.enumerated() {
                let card = recordCard(record, tag: index)
                contentStack.addArrangedSubview(card)
            }
        }
        applyTheme()
    }

    private func recordCard(_ record: RideRecord, tag: Int) -> UIView {
        let card = UIView.rd_card()

        let dateLabel = UIView.rd_label(record.formattedDate, size: 15, weight: .bold)
        let arrowLabel = UIView.rd_label("›", size: 20, weight: .medium,
                                        color: Theme.shared.lightText)
        let header = UIStackView(arrangedSubviews: [dateLabel, arrowLabel])
        header.axis = .horizontal
        header.alignment = .center
        header.distribution = .equalSpacing

        let grid = UIStackView()
        grid.axis = .horizontal
        grid.distribution = .fillEqually
        grid.spacing = 12
        grid.addArrangedSubview(metric(value: String(format: "%.1f", record.distance),
                                       unit: "km", caption: "里程", orange: false))
        grid.addArrangedSubview(metric(value: "\(record.durationMinutes)",
                                       unit: "min", caption: "时长", orange: false))
        grid.addArrangedSubview(metric(value: "\(Int(record.maxLean.rounded()))",
                                       unit: "°", caption: "最大倾角", orange: true))

        let stack = UIStackView(arrangedSubviews: [header, grid])
        stack.axis = .vertical
        stack.spacing = 16
        card.rd_fill(with: stack, insets: UIEdgeInsets(top: 20, left: 20, bottom: 20, right: 20))

        card.tag = tag
        card.isUserInteractionEnabled = true
        card.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(openRecord(_:))))
        return card
    }

    private func metric(value: String, unit: String, caption: String, orange: Bool) -> UIView {
        let valueLabel = UIView.rd_label(value, size: 20, weight: .heavy,
                                        color: orange ? Theme.shared.orange : Theme.shared.text)
        let valueStack = UIStackView(arrangedSubviews: [
            valueLabel,
            UIView.rd_label(unit, size: 12, weight: .medium, color: Theme.shared.secondaryText)
        ])
        valueStack.axis = .horizontal
        valueStack.alignment = .firstBaseline
        valueStack.spacing = 2

        let captionLabel = UIView.rd_label(caption, size: 12, color: Theme.shared.secondaryText)
        let cell = UIStackView(arrangedSubviews: [valueStack, captionLabel])
        cell.axis = .vertical
        cell.alignment = .leading
        cell.spacing = 4
        return cell
    }

    @objc private func openRecord(_ gesture: UITapGestureRecognizer) {
        guard let view = gesture.view, records.indices.contains(view.tag) else { return }
        let record = records[view.tag]
        let detail = RideDetailViewController(record: record)
        if let navigationController = navigationController {
            navigationController.pushViewController(detail, animated: true)
        } else {
            present(detail, animated: true)
        }
    }

    // MARK: - 主题

    private func applyTheme() {
        let theme = Theme.shared
        view.backgroundColor = theme.background
        headerView.backgroundColor = theme.background
        titleLabel.textColor = theme.text
        emptyIcon.tintColor = theme.secondaryText
        emptyTitle.textColor = theme.text
        emptyHint.textColor = theme.secondaryText
        contentStack.arrangedSubviews
            .filter { $0 !== emptyView }
            .forEach { $0.rd_applyCardStyle() }
    }
}
