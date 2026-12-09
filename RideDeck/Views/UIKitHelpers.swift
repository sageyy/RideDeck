import UIKit

/// 通用 UIKit 小工具：卡片工厂、圆角/阴影、标签与布局辅助。
/// 所有颜色、圆角均取自 Theme.shared；主题切换时由页面调用 rd_applyCardStyle 等刷新。
/// 这里的扩展统一使用 rd_ 前缀，避免与其他模块的扩展或类型重名。
extension UIView {

    /// Existing UIKit card factory, backed by the same material policy as SwiftUI GlassCard.
    static func rd_card(radius: CGFloat = GlassDesign.cardRadius, role: GlassSurfaceRole = .card) -> UIView {
        let view = UIView()
        view.rd_applyCardStyle(radius: radius, role: role)
        return view
    }

    /// Can also style an existing button or header without replacing it or its actions.
    func rd_applyCardStyle(radius: CGFloat = GlassDesign.cardRadius, role: GlassSurfaceRole = .card) {
        backgroundColor = .clear
        let surface: GlassSurfaceView
        if let existing = subviews.first(where: { $0 is GlassSurfaceView }) as? GlassSurfaceView {
            surface = existing
        } else {
            surface = GlassSurfaceView(role: role, radius: radius)
            surface.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            surface.frame = bounds
            insertSubview(surface, at: 0)
        }
        surface.configure(role: role, radius: radius)
    }

    var rd_hasCardSurface: Bool { subviews.contains { $0 is GlassSurfaceView } }

    /// 统一样式的标签工厂。
    static func rd_label(_ text: String = "",
                         size: CGFloat = GlassDesign.body,
                         weight: UIFont.Weight = .regular,
                         color: UIColor? = nil,
                         lines: Int = 1,
                         scaled: Bool = true) -> UILabel {
        let label = UILabel()
        label.text = text
        label.rd_useFont(size: size, weight: weight, scaled: scaled)
        label.textColor = color ?? Theme.dynamicColor(\.text)
        label.numberOfLines = lines
        return label
    }

    /// 把子视图铺满自身（Auto Layout）。
    func rd_fill(with subview: UIView, insets: UIEdgeInsets = .zero) {
        addSubview(subview)
        subview.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            subview.leadingAnchor.constraint(equalTo: leadingAnchor, constant: insets.left),
            subview.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -insets.right),
            subview.topAnchor.constraint(equalTo: topAnchor, constant: insets.top),
            subview.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -insets.bottom)
        ])
    }

    /// 清空所有子视图（重建列表卡片时使用）。
    func rd_removeAllSubviews() {
        subviews.forEach { $0.removeFromSuperview() }
    }
}

/// Base sizes are our visual tokens; UIKit scales the resulting font for the text category.
extension UILabel {
    /// Labels draw text into their own layer; a backing subview would cover that text.
    func rd_styleBadge(_ role: GlassSurfaceRole, radius: CGFloat = GlassDesign.badgeRadius) {
        backgroundColor = UIColor { traits in
            let palette = role.isFocus ? GlassDesign.Focus.palette
                                       : GlassDesign.palette(dark: traits.userInterfaceStyle == .dark)
            return Theme.color(role.fill(palette))
        }
        layer.cornerRadius = radius
        layer.cornerCurve = .continuous
        clipsToBounds = true
    }

    func rd_useFont(size: CGFloat, weight: UIFont.Weight = .regular,
                    monospaced: Bool = false, scaled: Bool = true, maximumPointSize: CGFloat? = nil) {
        let base = monospaced ? UIFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
                              : UIFont.systemFont(ofSize: size, weight: weight)
        let style: UIFont.TextStyle
        if size >= GlassDesign.pageTitle { style = .title2 }
        else if size >= GlassDesign.sectionTitle { style = .headline }
        else if size <= GlassDesign.caption { style = .footnote }
        else { style = .body }
        let metrics = UIFontMetrics(forTextStyle: style)
        if !scaled { font = base }
        else if let maximumPointSize { font = metrics.scaledFont(for: base, maximumPointSize: maximumPointSize) }
        else { font = metrics.scaledFont(for: base) }
        adjustsFontForContentSizeCategory = scaled
    }
}

enum RDControlLook {
    case primary, secondary, quiet, danger, icon, focusIcon, focusSecondary, focusQuiet
}

extension UIButton {
    /// Styles the existing UIButton; does not replace its action, title, image, or enabled state.
    func rd_style(_ look: RDControlLook, radius: CGFloat = GlassDesign.controlRadius,
                  size: CGFloat = GlassDesign.body) {
        let surface: GlassSurfaceRole?
        let foreground: UIColor
        switch look {
        case .primary: surface = .action; foreground = .white
        case .secondary: surface = .inset; foreground = Theme.dynamicColor(\.text)
        case .quiet: surface = nil; foreground = Theme.dynamicColor(\.lean)
        case .danger: surface = .inset; foreground = Theme.dynamicColor(\.destructive)
        case .icon: surface = .chrome; foreground = Theme.dynamicColor(\.text)
        case .focusIcon: surface = .live; foreground = Theme.color(GlassDesign.Focus.palette.text)
        case .focusSecondary: surface = .focusInset; foreground = Theme.color(GlassDesign.Focus.palette.text)
        case .focusQuiet: surface = nil; foreground = Theme.color(GlassDesign.Focus.palette.secondary)
        }
        if let surface { rd_applyCardStyle(radius: radius, role: surface) }
        if var config = configuration {
            config.baseForegroundColor = foreground
            config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
                var attributes = incoming
                attributes.font = UIFontMetrics(forTextStyle: .body).scaledFont(
                    for: .systemFont(ofSize: size, weight: .semibold))
                return attributes
            }
            configuration = config
        } else {
            setTitleColor(foreground, for: .normal)
            titleLabel?.rd_useFont(size: size, weight: .semibold)
            titleLabel?.numberOfLines = 0
            titleLabel?.textAlignment = .center
            contentEdgeInsets = .init(top: GlassDesign.small, left: GlassDesign.small,
                bottom: GlassDesign.small, right: GlassDesign.small)
        }
        tintColor = foreground
        if !constraints.contains(where: { $0.identifier == "RideDeck.minimumButtonHeight" }) {
            let minimum = heightAnchor.constraint(greaterThanOrEqualToConstant: GlassDesign.minimumTarget)
            minimum.priority = UILayoutPriority(999)
            minimum.identifier = "RideDeck.minimumButtonHeight"
            minimum.isActive = true
        }
    }
}

/// Hosts a native symbol button in front of (not inside) its decorative material backing.
final class RDSymbolControl: UIView {
    let button = UIButton(type: .system)
    private let pointSize: CGFloat

    init(symbol: String, label: String, role: GlassSurfaceRole, radius: CGFloat,
         foreground: UIColor, pointSize: CGFloat = GlassDesign.sectionTitle) {
        self.pointSize = pointSize
        super.init(frame: .zero)
        rd_applyCardStyle(radius: radius, role: role)
        setSymbol(symbol, foreground: foreground)
        button.accessibilityLabel = label
        rd_fill(with: button)
        let minimum = heightAnchor.constraint(greaterThanOrEqualToConstant: GlassDesign.minimumTarget)
        minimum.priority = UILayoutPriority(999)
        minimum.isActive = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func setSymbol(_ symbol: String, foreground: UIColor) {
        var config = UIButton.Configuration.plain()
        config.image = UIImage(systemName: symbol)?.withRenderingMode(.alwaysTemplate)
        config.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: pointSize, weight: .semibold)
        config.baseForegroundColor = foreground
        config.contentInsets = .zero
        config.cornerStyle = .capsule
        button.configuration = config
    }
}

/// Keeps the same item instances/callbacks when a readout grid reflows.
final class RDAdaptiveGrid: UIStackView {
    private var items: [UIView] = []
    private var currentColumns = 0
    var gridSpacing = GlassDesign.gap

    func setItems(_ newItems: [UIView], columns: Int) {
        items = newItems
        currentColumns = 0
        setColumns(columns)
    }

    func setColumns(_ count: Int) {
        let columns = max(1, count)
        guard currentColumns != columns else { return }
        currentColumns = columns
        items.forEach { $0.removeFromSuperview() }
        arrangedSubviews.forEach { $0.removeFromSuperview() }
        axis = .vertical
        spacing = gridSpacing
        for offset in stride(from: 0, to: items.count, by: columns) {
            let row = UIStackView(arrangedSubviews: Array(items[offset..<min(offset + columns, items.count)]))
            row.axis = .horizontal
            row.distribution = .fillEqually
            row.spacing = gridSpacing
            addArrangedSubview(row)
        }
    }
}

extension UIScrollView {
    /// Protect the last content from the dock without shortening the scroll viewport.
    func rd_reserveDock(in owner: UIViewController, spacing: CGFloat = 0) {
        let tabs = (owner.tabBarController ?? owner.parent?.tabBarController) as? MainTabBarController
        let dockTop = tabs?.dockTop(in: self)
        if #available(iOS 26.0, *), dockTop != nil, !bottomEdgeEffect.isHidden {
            bottomEdgeEffect.isHidden = true
        }
        let automatic = max(0, adjustedContentInset.bottom - contentInset.bottom)
        let target = GlassDesign.scrollBottomInset(viewportBottom: bounds.maxY, dockTop: dockTop,
                                                  automaticInset: automatic, spacing: spacing)
        if abs(contentInset.bottom - target) > 0.5 { contentInset.bottom = target }
        if abs(verticalScrollIndicatorInsets.bottom - target) > 0.5 { verticalScrollIndicatorInsets.bottom = target }
    }
}
