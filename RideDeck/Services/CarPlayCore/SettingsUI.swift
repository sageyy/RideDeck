import UIKit

/// A pull-down choice with the subset of the UISegmentedControl API the app uses, so a setting can
/// switch from segments to a menu without touching the code that reads it.
final class ChoiceMenu: UIControl {
    private var items: [String]
    private var disabledItems = Set<Int>()
    private let button = UIButton(type: .system)
    var selectedSegmentIndex: Int = 0 { didSet { refresh() } }
    var numberOfSegments: Int { items.count }
    var selectedTitle: String { items.indices.contains(selectedSegmentIndex) ? items[selectedSegmentIndex] : "" }

    init(items: [String]) {
        self.items = items
        super.init(frame: .zero)
        var configuration = UIButton.Configuration.plain()
        configuration.image = UIImage(systemName: "chevron.up.chevron.down",
                                      withConfiguration: UIImage.SymbolConfiguration(textStyle: .footnote, scale: .small))
        configuration.imagePlacement = .trailing; configuration.imagePadding = GlassDesign.tight
        configuration.titleLineBreakMode = .byWordWrapping
        configuration.contentInsets = .init(top: GlassDesign.tight, leading: GlassDesign.small,
                                             bottom: GlassDesign.tight, trailing: GlassDesign.small)
        button.configuration = configuration
        button.rd_style(.secondary)
        button.titleLabel?.numberOfLines = 0
        button.showsMenuAsPrimaryAction = true
        button.translatesAutoresizingMaskIntoConstraints = false
        addSubview(button)
        NSLayoutConstraint.activate([button.leadingAnchor.constraint(equalTo: leadingAnchor), button.trailingAnchor.constraint(equalTo: trailingAnchor),
                                     button.topAnchor.constraint(equalTo: topAnchor), button.bottomAnchor.constraint(equalTo: bottomAnchor)])
        refresh()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func replaceItems(_ titles: [String], selectedIndex: Int) {
        items = titles
        disabledItems.removeAll()
        selectedSegmentIndex = selectedIndex
    }

    func setTitle(_ title: String?, forSegmentAt index: Int) {
        guard items.indices.contains(index) else { return }
        items[index] = title ?? ""; refresh()
    }
    func setEnabled(_ enabled: Bool, forSegmentAt index: Int) {
        if enabled { disabledItems.remove(index) } else { disabledItems.insert(index) }
        refresh()
    }
    override var isEnabled: Bool { didSet { button.isEnabled = isEnabled } }
    override var intrinsicContentSize: CGSize {
        let measured = button.intrinsicContentSize
        guard let configuration = button.configuration else { return measured }
        let font = button.titleLabel?.font ?? .preferredFont(forTextStyle: .body)
        let titleWidth = (selectedTitle as NSString).size(withAttributes: [.font: font]).width
        let insets = configuration.contentInsets
        let imageWidth = configuration.image.map { $0.size.width + configuration.imagePadding } ?? 0
        let width = ceil(titleWidth + insets.leading + insets.trailing + imageWidth + 2)
        return CGSize(width: max(measured.width, width), height: max(GlassDesign.minimumTarget, measured.height))
    }
    override func sizeThatFits(_ size: CGSize) -> CGSize { intrinsicContentSize }

    private func refresh() {
        button.configuration?.title = selectedTitle
        button.menu = UIMenu(children: items.enumerated().map { index, title in
            UIAction(title: title, attributes: disabledItems.contains(index) ? .disabled : [],
                     state: index == selectedSegmentIndex ? .on : .off) { [weak self] _ in
                guard let self, self.selectedSegmentIndex != index else { return }
                self.selectedSegmentIndex = index
                self.sendActions(for: .valueChanged)
            }
        })
        invalidateIntrinsicContentSize()
        // As a table accessory view the frame is not managed by Auto Layout.
        if translatesAutoresizingMaskIntoConstraints { frame.size = intrinsicContentSize }
        superview?.setNeedsLayout()
    }
}

/// A status line whose text changes while a settings page is open; the page re-measures its row.
final class StatusLabel: UILabel {
    static let didChange = Notification.Name("CarWithinStatusLabelDidChange")
    override var text: String? {
        didSet { if text != oldValue { NotificationCenter.default.post(name: Self.didChange, object: self) } }
    }
}

/// Rounded, colored icon tiles in the style of the iOS Settings app.
enum SettingsIcon {
    private static var cache: [String: UIImage] = [:]
    static func image(_ symbol: String, _ color: UIColor) -> UIImage {
        let fill = color.resolvedColor(with: Theme.shared.appearanceTraits)
        let key = "\(symbol)|\(fill.description)"
        if let cached = cache[key] { return cached }
        let size = CGSize(width: GlassDesign.settingsIcon, height: GlassDesign.settingsIcon)
        let image = UIGraphicsImageRenderer(size: size).image { _ in
            fill.setFill()
            UIBezierPath(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: GlassDesign.badgeRadius).fill()
            let configuration = UIImage.SymbolConfiguration(pointSize: 16, weight: .semibold)
            let source = symbol == "bluetooth" ? BluetoothGlyph.image : UIImage(systemName: symbol, withConfiguration: configuration)
            if let glyph = source?.withTintColor(.white, renderingMode: .alwaysOriginal) {
                let fitted = glyph.size.width > 22 ? CGSize(width: 22, height: glyph.size.height * 22 / glyph.size.width) : glyph.size
                glyph.draw(in: CGRect(x: (size.width - fitted.width) / 2, y: (size.height - fitted.height) / 2, width: fitted.width, height: fitted.height))
            }
        }
        cache[key] = image
        return image
    }
}

/// 蓝牙图标不依赖 SF Symbols；模板图可用于连接状态色或设置页的白色图标。
enum BluetoothGlyph {
    static let image = UIGraphicsImageRenderer(size: CGSize(width: 16, height: 16)).image { _ in
        let path = UIBezierPath()
        path.move(to: CGPoint(x: 4, y: 4))
        path.addLine(to: CGPoint(x: 12, y: 11.5))
        path.addLine(to: CGPoint(x: 8, y: 15))
        path.addLine(to: CGPoint(x: 8, y: 1))
        path.addLine(to: CGPoint(x: 12, y: 4.5))
        path.addLine(to: CGPoint(x: 4, y: 12))
        path.lineWidth = 1.5
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        UIColor.black.setStroke()
        path.stroke()
    }.withRenderingMode(.alwaysTemplate)
}

struct SettingsRow {
    enum Kind {
        /// Opens another page.
        case page(() -> UIViewController)
        /// A switch, choice menu or other small control at the trailing edge.
        case control(UIView)
        /// A tappable row.
        case action(() -> Void)
        /// A full-width custom view (text field row, status text, log).
        case view(UIView)
        /// Read-only title and value.
        case info
    }
    var title: String
    var icon: (symbol: String, color: UIColor)?
    var detail: (() -> String?)?
    var kind: Kind
    var destructive = false
    var opensExternalLink = false
    var checked: (() -> Bool)?
    var onDelete: (() -> Void)?
    var subtitle: (() -> String?)?

    static func page(_ title: String, icon: (String, UIColor)? = nil, detail: (() -> String?)? = nil, _ make: @escaping () -> UIViewController) -> Self {
        SettingsRow(title: title, icon: icon, detail: detail, kind: .page(make))
    }
    static func control(_ title: String, icon: (String, UIColor)? = nil, _ control: UIView) -> Self {
        SettingsRow(title: title, icon: icon, kind: .control(control))
    }
    static func action(_ title: String, icon: (String, UIColor)? = nil, destructive: Bool = false, detail: (() -> String?)? = nil,
                       _ run: @escaping () -> Void) -> Self {
        SettingsRow(title: title, icon: icon, detail: detail, kind: .action(run), destructive: destructive)
    }
    static func externalLink(_ title: String, icon: (String, UIColor), detail: String? = nil, _ open: @escaping () -> Void) -> Self {
        SettingsRow(title: title, icon: icon, detail: { detail }, kind: .action(open), opensExternalLink: true)
    }
    static func view(_ view: UIView) -> Self { SettingsRow(title: "", kind: .view(view)) }
    static func info(_ title: String, _ value: String) -> Self { SettingsRow(title: title, detail: { value }, kind: .info) }
    static func info(_ title: String, detail: @escaping () -> String?) -> Self {
        SettingsRow(title: title, detail: detail, kind: .info)
    }

    static func guide(_ title: String, icon: (String, UIColor), _ description: String) -> Self {
        SettingsRow(title: title, icon: icon, kind: .info, subtitle: { description })
    }

    /// "Title ............ [text field]" as a full-width row.
    static func field(_ title: String, _ field: UITextField, placeholder: String? = nil) -> Self {
        let label = UIView.rd_label(title, lines: 0)
        field.borderStyle = .none; field.textAlignment = .right; field.clearButtonMode = .whileEditing
        field.autocorrectionType = .no; field.autocapitalizationType = .none
        field.smartQuotesType = .no; field.smartDashesType = .no; field.spellCheckingType = .no
        field.accessibilityLabel = title
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        if let placeholder { field.placeholder = placeholder }
        field.textColor = Theme.dynamicColor(\.secondary)
        field.tintColor = Theme.dynamicColor(\.lean)
        field.font = UIFontMetrics(forTextStyle: .body).scaledFont(for: .systemFont(ofSize: GlassDesign.body))
        field.adjustsFontForContentSizeCategory = true
        return .view(SettingsValueStack(title: label, value: field))
    }
    /// Secondary text shown as its own row (live status lines).
    static func note(_ label: UILabel) -> Self {
        label.rd_useFont(size: GlassDesign.caption)
        label.textColor = Theme.dynamicColor(\.secondary)
        label.numberOfLines = 0
        return .view(label)
    }
}

/// The actual field/menu survives trait changes. Only its adjacent label and the axis reflow.
private final class SettingsValueStack: UIStackView {
    private let value: UIView

    init(title: UILabel, value: UIView, icon: UIImage? = nil) {
        self.value = value
        super.init(frame: .zero)
        title.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
        let heading = UIStackView()
        heading.alignment = .center
        heading.spacing = GlassDesign.gap
        if let icon {
            let image = UIImageView(image: icon)
            image.contentMode = .scaleAspectFit
            image.widthAnchor.constraint(equalToConstant: GlassDesign.settingsIcon).isActive = true
            image.heightAnchor.constraint(equalTo: image.widthAnchor).isActive = true
            image.isAccessibilityElement = false
            heading.addArrangedSubview(image)
        }
        heading.addArrangedSubview(title)
        value.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        [heading, value].forEach { addArrangedSubview($0) }
        alignment = .center
        spacing = GlassDesign.gap
        heightAnchor.constraint(greaterThanOrEqualToConstant: GlassDesign.minimumTarget).isActive = true
    }

    required init(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func layoutSubviews() {
        let column = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
            || (bounds.width > 0 && bounds.width < 260)
        let direction: NSLayoutConstraint.Axis = column ? .vertical : .horizontal
        if axis != direction {
            axis = direction
            alignment = column ? .fill : .center
            (value as? UITextField)?.textAlignment = column ? .natural : .right
        }
        super.layoutSubviews()
    }
}

struct SettingsSection {
    var header: String?
    var footer: String?
    var rows: [SettingsRow]
    init(_ header: String?, footer: String? = nil, _ rows: [SettingsRow]) {
        self.header = header; self.footer = footer; self.rows = rows
    }
    init(footer: String?, _ rows: [SettingsRow]) { self.init(nil, footer: footer, rows) }
    init(_ rows: [SettingsRow]) { self.init(nil, footer: nil, rows) }
}

/// One settings page. Sections are rebuilt each time the page appears, so details stay current.
final class SettingsPageController: UITableViewController {
    private let build: () -> [SettingsSection]
    private var sections: [SettingsSection] = []
    private var cells: [IndexPath: UITableViewCell] = [:]
    private var reloadPending = false
    private var layoutPending = false
    var onAppear: (() -> Void)?
    var onLeave: (() -> Void)?

    init(title: String, build: @escaping () -> [SettingsSection]) {
        self.build = build
        super.init(style: .insetGrouped)
        self.title = title
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func viewDidLoad() {
        super.viewDidLoad()
        GlassListStyle.install(on: tableView)
        tableView.contentInsetAdjustmentBehavior = .always
        tableView.keyboardDismissMode = .interactive
        navigationItem.largeTitleDisplayMode = .never
        NotificationCenter.default.addObserver(self, selector: #selector(statusChanged(_:)), name: StatusLabel.didChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(editingEnded(_:)), name: UITextField.textDidEndEditingNotification, object: nil)
    }
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        tableView.rd_reserveDock(in: self, spacing: GlassDesign.scrollTail)
    }
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        reload()
        onAppear?()
    }
    override func viewWillDisappear(_ animated: Bool) {
        view.endEditing(true)
        super.viewWillDisappear(animated)
    }
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        onLeave?()
    }
    func reload() {
        // Reparenting shared fields mid-edit interrupts the cursor and marked text (e.g. Pinyin).
        guard !containsEditingField(tableView) else { reloadPending = true; return }
        reloadPending = false
        sections = build(); cells.removeAll()
        tableView.reloadData()
    }
    private func containsEditingField(_ view: UIView) -> Bool {
        if let field = view as? UITextField, field.isFirstResponder { return true }
        return view.subviews.contains { containsEditingField($0) }
    }
    @objc private func editingEnded(_ note: Notification) {
        guard let field = note.object as? UITextField, field.isDescendant(of: tableView) else { return }
        // Wait for focus to move to the next field before deciding whether it is safe to rebuild.
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.containsEditingField(self.tableView) else { return }
            if self.reloadPending { self.reload() }
            if self.layoutPending {
                self.layoutPending = false
                UIView.performWithoutAnimation { self.tableView.performBatchUpdates(nil) }
            }
        }
    }
    func refreshDetails() {
        for indexPath in tableView.indexPathsForVisibleRows ?? [] {
            let row = sections[indexPath.section].rows[indexPath.row]
            guard let detail = row.subtitle ?? row.detail,
                  let cell = tableView.cellForRow(at: indexPath),
                  var content = cell.contentConfiguration as? UIListContentConfiguration else { continue }
            content.secondaryText = detail()
            cell.contentConfiguration = content
        }
    }
    @objc private func statusChanged(_ note: Notification) {
        guard let label = note.object as? UIView, label.isDescendant(of: tableView) else { return }
        guard !containsEditingField(tableView) else { layoutPending = true; return }
        UIView.performWithoutAnimation { tableView.performBatchUpdates(nil) }
    }

    override func numberOfSections(in tableView: UITableView) -> Int { sections.count }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { sections[section].rows.count }
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? { sections[section].header }
    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? { sections[section].footer }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if let cell = cells[indexPath] { return cell }
        // Controls are shared objects owned by the main screen, so cells are never reused.
        let row = sections[indexPath.section].rows[indexPath.row]
        let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
        let customRow: UIView?
        switch row.kind {
        case .view(let content): customRow = content
        case .control(let control):
            if control is ChoiceMenu {
                control.removeFromSuperview()
                control.translatesAutoresizingMaskIntoConstraints = false
                customRow = SettingsValueStack(title: UIView.rd_label(row.title, lines: 0), value: control,
                    icon: row.icon.map { SettingsIcon.image($0.symbol, $0.color) })
            } else { customRow = nil }
        default: customRow = nil
        }
        GlassListStyle.style(cell, row: indexPath.row, count: sections[indexPath.section].rows.count,
                             drawsSurface: customRow?.rd_hasCardSurface != true)
        cell.selectionStyle = .none
        if let custom = customRow {
            custom.removeFromSuperview()
            custom.translatesAutoresizingMaskIntoConstraints = false
            cell.contentView.addSubview(custom)
            let margins = cell.contentView.layoutMarginsGuide
            NSLayoutConstraint.activate([custom.leadingAnchor.constraint(equalTo: margins.leadingAnchor),
                custom.trailingAnchor.constraint(equalTo: margins.trailingAnchor),
                custom.topAnchor.constraint(equalTo: margins.topAnchor), custom.bottomAnchor.constraint(equalTo: margins.bottomAnchor)])
        } else {
            let subtitle = row.subtitle?()
            var content = subtitle == nil ? UIListContentConfiguration.valueCell() : UIListContentConfiguration.subtitleCell()
            content.text = row.title
            content.textProperties.color = Theme.dynamicColor(\.text)
            content.secondaryTextProperties.color = Theme.dynamicColor(\.secondary)
            content.secondaryText = subtitle ?? row.detail?()
            content.textProperties.numberOfLines = 0
            content.secondaryTextProperties.numberOfLines = 0
            if let icon = row.icon { content.image = SettingsIcon.image(icon.symbol, icon.color) }
            if row.destructive { content.textProperties.color = Theme.dynamicColor(\.destructive) }
            switch row.kind {
            case .page:
                cell.accessoryType = .disclosureIndicator; cell.selectionStyle = .default
            case .control(let control):
                control.removeFromSuperview()
                control.translatesAutoresizingMaskIntoConstraints = true
                control.sizeToFit()
                cell.accessoryView = control
            case .action:
                cell.selectionStyle = .default
                if row.opensExternalLink {
                    let indicator = UIImageView(image: UIImage(systemName: "arrow.up.right"))
                    indicator.tintColor = .secondaryLabel
                    indicator.sizeToFit()
                    cell.accessoryView = indicator
                    cell.accessibilityHint = CWL("打开外部链接")
                }
                if !row.destructive, row.icon == nil, row.checked == nil { content.textProperties.color = .tintColor }
            case .view, .info:
                break
            }
            if let checked = row.checked { cell.accessoryType = checked() ? .checkmark : .none }
            cell.contentConfiguration = content
        }
        cells[indexPath] = cell
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let row = sections[indexPath.section].rows[indexPath.row]
        switch row.kind {
        case .page(let make):
            view.endEditing(true)
            navigationController?.pushViewController(make(), animated: true)
        case .action(let run):
            view.endEditing(true)
            run()
            if row.checked != nil || row.detail != nil { reload() }
        default: break
        }
    }

    override func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        guard let delete = sections[indexPath.section].rows[indexPath.row].onDelete else { return nil }
        let configuration = UISwipeActionsConfiguration(actions: [UIContextualAction(style: .destructive, title: CWL("删除")) { [weak self] _, _, done in
            guard let self else { done(false); return }
            let title = self.sections[indexPath.section].rows[indexPath.row].title
            let confirmation = UIAlertController(title: CWL("删除“{1}”？", [String(describing: title)]), message: CWL("删除后无法撤销。"), preferredStyle: .alert)
            confirmation.addAction(UIAlertAction(title: CWL("取消"), style: .cancel) { _ in done(false) })
            confirmation.addAction(UIAlertAction(title: CWL("删除"), style: .destructive) { _ in
                delete(); self.reload(); done(true)
            })
            self.present(confirmation, animated: true)
        }])
        configuration.performsFirstActionWithFullSwipe = false
        return configuration
    }
}

/// 设置页顶部的三段式选择：灰色底槽 + 白色滑块，对应仪表显示方式的截图样式。
final class SettingsSegmentedControl: UIControl {
    private let container = UIView()
    private let indicator = UIView()
    private var buttons: [UIButton] = []
    var selectedSegmentIndex = 0 {
        didSet {
            guard selectedSegmentIndex != oldValue else { return }
            updateSelection(animated: true)
        }
    }

    init(items: [String]) {
        super.init(frame: .zero)
        container.rd_applyCardStyle(radius: GlassDesign.controlRadius, role: .inset)
        container.isUserInteractionEnabled = false
        addSubview(container)

        indicator.rd_applyCardStyle(radius: GlassDesign.badgeRadius, role: .row)
        indicator.isUserInteractionEnabled = false
        addSubview(indicator)

        for (index, title) in items.enumerated() {
            let button = UIButton(type: .system)
            button.setTitle(title, for: .normal)
            button.tag = index
            button.addTarget(self, action: #selector(tapped(_:)), for: .touchUpInside)
            addSubview(button)
            buttons.append(button)
        }
        translatesAutoresizingMaskIntoConstraints = false
        updateSelection(animated: false)
        accessibilityLabel = CWL("仪表显示")
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private var vertical = false
    private var isAnimatingSelection = false

    override var intrinsicContentSize: CGSize {
        let font = UIFontMetrics(forTextStyle: .body).scaledFont(for: .systemFont(ofSize: GlassDesign.body),
                                                                  compatibleWith: traitCollection)
        let height = max(GlassDesign.minimumTarget, ceil(font.lineHeight) + 2 * GlassDesign.small)
        let count = vertical || traitCollection.preferredContentSizeCategory.isAccessibilityCategory ? buttons.count : 1
        return CGSize(width: UIView.noIntrinsicMetric, height: height * CGFloat(max(1, count)))
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if previousTraitCollection?.preferredContentSizeCategory != traitCollection.preferredContentSizeCategory {
            invalidateIntrinsicContentSize()
            setNeedsLayout()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let newVertical = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
            || (bounds.width > 0 && bounds.width < 260)
        if vertical != newVertical {
            vertical = newVertical
            invalidateIntrinsicContentSize()
        }
        container.frame = bounds
        for (index, button) in buttons.enumerated() { button.frame = segmentFrame(at: index) }
        if !isAnimatingSelection { indicator.frame = selectedFrame }
    }

    private func segmentFrame(at index: Int) -> CGRect {
        let count = CGFloat(max(1, buttons.count))
        if vertical {
            let height = bounds.height / count
            return CGRect(x: 0, y: height * CGFloat(index), width: bounds.width, height: height)
        }
        let width = bounds.width / count
        return CGRect(x: width * CGFloat(index), y: 0, width: width, height: bounds.height)
    }

    private var selectedFrame: CGRect {
        let frame = segmentFrame(at: selectedSegmentIndex)
        guard frame.width > 2 * GlassDesign.tight, frame.height > 2 * GlassDesign.tight else { return .zero }
        return frame.insetBy(dx: GlassDesign.tight, dy: GlassDesign.tight)
    }

    private func updateSelection(animated: Bool) {
        for (index, button) in buttons.enumerated() {
            let selected = index == selectedSegmentIndex
            button.setTitleColor(Theme.dynamicColor(selected ? \.text : \.secondary), for: .normal)
            button.titleLabel?.rd_useFont(size: GlassDesign.body, weight: selected ? .semibold : .regular)
            button.titleLabel?.numberOfLines = 0
            button.titleLabel?.textAlignment = .center
            button.accessibilityTraits = selected ? [.button, .selected] : .button
        }
        guard animated, !UIAccessibility.isReduceMotionEnabled, selectedFrame.width > 1 else { indicator.frame = selectedFrame; return }
        isAnimatingSelection = true
        UIView.animate(withDuration: 0.22, delay: 0, options: [.curveEaseOut]) {
            self.indicator.frame = self.selectedFrame
        } completion: { _ in
            self.isAnimatingSelection = false
        }
    }

    @objc private func tapped(_ sender: UIButton) {
        guard sender.tag != selectedSegmentIndex else { return }
        selectedSegmentIndex = sender.tag
        sendActions(for: .valueChanged)
    }
}

/// 皮肤卡片上的小胶囊标签（如「青色发光」），带内边距。
final class SettingsBadgeLabel: UILabel {
    private let insets = UIEdgeInsets(top: 3, left: 8, bottom: 3, right: 8)

    override func drawText(in rect: CGRect) {
        super.drawText(in: rect.inset(by: insets))
    }

    override var intrinsicContentSize: CGSize {
        let size = super.intrinsicContentSize
        return CGSize(width: size.width + insets.left + insets.right,
                      height: size.height + insets.top + insets.bottom)
    }
}

/// A skin card has independent selection, preview and editing actions.
final class DashboardSkinTile: UIView {
    let skin: DashboardSkin
    private let imageView = UIImageView()
    private let thumbnailButton = UIButton(type: .custom)
    private let chooseButton = UIButton(type: .system)
    private var lastConfiguration: DashboardSkinConfiguration?
    private var lastUnits: RideUnitSystem?

    var isChosen = false {
        didSet { updateSelection() }
    }

    private func updateSelection() {
        rd_applyCardStyle(radius: GlassDesign.controlRadius, role: isChosen ? .selection : .inset)
        chooseButton.setImage(UIImage(systemName: isChosen ? "checkmark.circle.fill" : "circle"), for: .normal)
        chooseButton.accessibilityTraits = isChosen ? [.button, .selected] : .button
    }

    init(skin: DashboardSkin, onSelect: @escaping () -> Void, onPreview: @escaping () -> Void,
         onEdit: @escaping () -> Void) {
        self.skin = skin
        super.init(frame: .zero)
        rd_applyCardStyle(radius: GlassDesign.controlRadius, role: .inset)
        layer.cornerRadius = GlassDesign.controlRadius // Clip dashboard media, not an independent card.
        layer.cornerCurve = .continuous
        layer.masksToBounds = true
        imageView.contentMode = .scaleAspectFit
        imageView.backgroundColor = .black
        imageView.translatesAutoresizingMaskIntoConstraints = false
        let badge = SettingsBadgeLabel()
        badge.text = skin.badge
        badge.rd_useFont(size: GlassDesign.tabLabel, weight: .semibold, maximumPointSize: GlassDesign.Focus.maximumUnit)
        badge.rd_styleBadge(.live)
        badge.textColor = Theme.color(GlassDesign.Focus.palette.text)
        badge.translatesAutoresizingMaskIntoConstraints = false

        var configuration = UIButton.Configuration.plain()
        configuration.title = skin.title
        configuration.imagePadding = 5
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0)
        chooseButton.configuration = configuration
        chooseButton.rd_style(.quiet)
        chooseButton.titleLabel?.numberOfLines = 0
        chooseButton.contentHorizontalAlignment = .leading
        chooseButton.tintColor = .label
        chooseButton.accessibilityHint = CWL("使用这款皮肤")
        chooseButton.addAction(UIAction { _ in onSelect() }, for: .touchUpInside)
        // Same action as the title; expose just the title action to VoiceOver.
        thumbnailButton.isAccessibilityElement = false
        thumbnailButton.translatesAutoresizingMaskIntoConstraints = false
        thumbnailButton.addAction(UIAction { _ in onSelect() }, for: .touchUpInside)
        chooseButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        let actions = UIStackView(arrangedSubviews: [
            Self.action(CWL("预览"), skin: skin, run: onPreview),
            Self.action(CWL("设置"), skin: skin, run: onEdit),
        ])
        actions.distribution = .fillEqually; actions.spacing = 6
        let controls = UIStackView(arrangedSubviews: [chooseButton, actions])
        controls.axis = .vertical
        controls.translatesAutoresizingMaskIntoConstraints = false
        addSubview(imageView); addSubview(badge); addSubview(thumbnailButton); addSubview(controls)
        NSLayoutConstraint.activate([
            thumbnailButton.topAnchor.constraint(equalTo: imageView.topAnchor),
            thumbnailButton.leadingAnchor.constraint(equalTo: imageView.leadingAnchor),
            thumbnailButton.trailingAnchor.constraint(equalTo: imageView.trailingAnchor),
            thumbnailButton.bottomAnchor.constraint(equalTo: imageView.bottomAnchor),
            imageView.topAnchor.constraint(equalTo: topAnchor),
            imageView.leadingAnchor.constraint(equalTo: leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: trailingAnchor),
            imageView.heightAnchor.constraint(equalTo: imageView.widthAnchor, multiplier: skin.supportsMapWindow ? 0.42 : 9.0 / 16),
            badge.trailingAnchor.constraint(equalTo: imageView.trailingAnchor, constant: -6),
            badge.topAnchor.constraint(equalTo: imageView.topAnchor, constant: 6),
            controls.topAnchor.constraint(equalTo: imageView.bottomAnchor),
            controls.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            controls.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            controls.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
        ])
        updateSelection()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func updatePreview(_ configuration: DashboardSkinConfiguration, units: RideUnitSystem) {
        guard configuration != lastConfiguration || units != lastUnits else { return }
        lastConfiguration = configuration; lastUnits = units
        let size = skin.supportsMapWindow ? CGSize(width: 720, height: 302) : CGSize(width: 360, height: 203)
        imageView.image = DashboardSkinRenderer.previewImage(configuration: configuration, size: size, units: units)
    }

    private static func action(_ title: String, skin: DashboardSkin, run: @escaping () -> Void) -> UIButton {
        let button = UIButton(type: .system)
        var style = UIButton.Configuration.plain()
        style.title = title
        style.titleLineBreakMode = .byWordWrapping
        style.contentInsets = .init(top: GlassDesign.tight, leading: GlassDesign.tight,
                                    bottom: GlassDesign.tight, trailing: GlassDesign.tight)
        button.configuration = style
        button.rd_style(.secondary)
        button.accessibilityLabel = "\(skin.title) · \(title)"
        button.addAction(UIAction { _ in run() }, for: .touchUpInside)
        return button
    }
}

/// Only renders thumbnails when the section is shown or that skin's preferences change.
final class DashboardSkinPickerView: UIView {
    var onSelect: ((DashboardSkin) -> Void)?
    var onPreview: ((DashboardSkin) -> Void)?
    var onEdit: ((DashboardSkin) -> Void)?
    private var tiles: [DashboardSkinTile] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        for skin in DashboardSkin.allCases {
            tiles.append(DashboardSkinTile(skin: skin,
                onSelect: { [weak self] in self?.onSelect?(skin) },
                onPreview: { [weak self] in self?.onPreview?(skin) },
                onEdit: { [weak self] in self?.onEdit?(skin) }))
        }
        let rows = tiles.filter { $0.skin.supportsMapWindow }.map { $0 as UIView }
        let other = tiles.filter { !$0.skin.supportsMapWindow }
        let pairs = stride(from: 0, to: other.count, by: 2).map { start -> UIView in
            let row = UIStackView(arrangedSubviews: Array(other[start..<min(start + 2, other.count)]))
            row.distribution = .fillEqually; row.spacing = 12
            return row
        }
        let grid = UIStackView(arrangedSubviews: rows + pairs)
        grid.axis = .vertical; grid.spacing = 12
        rd_fill(with: grid)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func markSelected(_ skin: DashboardSkin) {
        for tile in tiles where tile.isChosen != (tile.skin == skin) { tile.isChosen = tile.skin == skin }
    }

    func update(settings: VehicleOutputSettings, units: RideUnitSystem) {
        markSelected(settings.dashboardSkin)
        for tile in tiles { tile.updatePreview(settings.dashboardConfiguration(for: tile.skin), units: units) }
    }
}
