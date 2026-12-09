import UIKit

private typealias DockLayout = GlassDesign.FloatingDock

/// Bottom presentation of the existing UITabBarController slots, not a separate navigator.
final class RideTabDock: UIView {
    var onSelect: ((Int) -> Void)?
    private let buttons: [RideTabButton]

    init(items: [UITabBarItem], rideIndex: Int) {
        buttons = items.enumerated().map { index, item in
            RideTabButton(item: item, isRide: index == rideIndex)
        }
        super.init(frame: .zero)
        isOpaque = false
        rd_applyCardStyle(radius: 0, role: .floatingDock)
        heightAnchor.constraint(greaterThanOrEqualToConstant: DockLayout.minimumHeight).isActive = true
        let row = UIStackView(arrangedSubviews: buttons)
        row.axis = .horizontal
        row.distribution = .fillEqually
        let padding = GlassDesign.tight
        rd_fill(with: row, insets: UIEdgeInsets(top: padding, left: padding, bottom: padding, right: padding))
        for (index, button) in buttons.enumerated() {
            button.addAction(UIAction { [weak self] _ in self?.onSelect?(index) }, for: .touchUpInside)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        // The unpainted corners do not intercept touches on the page behind the dock.
        super.point(inside: point, with: event) &&
            UIBezierPath(roundedRect: bounds, cornerRadius: DockLayout.cornerRadius(for: bounds.size)).contains(point)
    }

    func updateSelection(_ index: Int) {
        for (i, button) in buttons.enumerated() { button.isSelected = i == index }
    }
}

private final class RideTabButton: UIButton {
    private let item: UITabBarItem
    private let isRide: Bool
    private let caption = UILabel()
    private let glyph = UIImageView()
    private let glyphBackground = RideDockBadge()

    init(item: UITabBarItem, isRide: Bool) {
        self.item = item
        self.isRide = isRide
        super.init(frame: .zero)
        isAccessibilityElement = true
        accessibilityLabel = item.title

        let iconSlot = UIView()
        iconSlot.heightAnchor.constraint(equalToConstant: DockLayout.rideDiameter).isActive = true
        iconSlot.addSubview(glyphBackground)
        glyphBackground.translatesAutoresizingMaskIntoConstraints = false
        let width = glyphBackground.widthAnchor.constraint(equalToConstant: isRide ? DockLayout.rideDiameter : DockLayout.selectionWidth)
        width.priority = .defaultHigh
        let height = isRide ? glyphBackground.heightAnchor.constraint(equalTo: glyphBackground.widthAnchor)
            : glyphBackground.heightAnchor.constraint(equalToConstant: DockLayout.selectionHeight)
        NSLayoutConstraint.activate([width, height,
            glyphBackground.widthAnchor.constraint(lessThanOrEqualTo: iconSlot.widthAnchor),
            glyphBackground.centerXAnchor.constraint(equalTo: iconSlot.centerXAnchor),
            glyphBackground.centerYAnchor.constraint(equalTo: iconSlot.centerYAnchor)
        ])
        glyph.contentMode = .scaleAspectFit
        glyphBackground.addSubview(glyph)
        glyph.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            glyph.centerXAnchor.constraint(equalTo: glyphBackground.centerXAnchor),
            glyph.centerYAnchor.constraint(equalTo: glyphBackground.centerYAnchor),
            glyph.widthAnchor.constraint(equalToConstant: isRide ? 20 : 22),
            glyph.heightAnchor.constraint(equalTo: glyph.widthAnchor)
        ])

        caption.text = item.title
        caption.textAlignment = .center
        caption.adjustsFontSizeToFitWidth = true
        caption.minimumScaleFactor = 0.85
        caption.numberOfLines = 2
        caption.lineBreakMode = .byCharWrapping
        caption.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        caption.adjustsFontForContentSizeCategory = true
        let stack = UIStackView(arrangedSubviews: [iconSlot, caption])
        stack.axis = .vertical
        stack.spacing = DockLayout.labelGap
        stack.isUserInteractionEnabled = false
        rd_fill(with: stack, insets: UIEdgeInsets(top: 0, left: DockLayout.labelGap, bottom: 0, right: DockLayout.labelGap))
        heightAnchor.constraint(greaterThanOrEqualToConstant: GlassDesign.minimumTarget).isActive = true
        updateStyle()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
    override var isSelected: Bool { didSet { if oldValue != isSelected { updateStyle() } } }
    override var isHighlighted: Bool { didSet { glyph.alpha = isHighlighted ? 0.66 : 1 } }

    private func updateStyle() {
        caption.rd_useFont(size: GlassDesign.tabLabel, weight: isSelected || isRide ? .semibold : .medium)
        let accent = Theme.dynamicColor(\.lean)
        let secondary = Theme.dynamicColor(\.secondary)
        caption.textColor = isRide || isSelected ? accent : secondary
        glyph.image = (isSelected ? item.selectedImage ?? item.image : item.image)?.withRenderingMode(.alwaysTemplate)
        glyph.tintColor = isRide ? .white : (isSelected ? accent : secondary)
        glyphBackground.backgroundColor = isRide ? Theme.color(GlassDesign.action)
            : (isSelected ? Theme.dynamicColor(\.selection) : .clear)
        accessibilityTraits = isSelected ? [.button, .selected] : .button
    }
}

/// Rounds itself after its own Auto Layout pass, even when a compact width shrinks it.
private final class RideDockBadge: UIView {
    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = DockLayout.cornerRadius(for: bounds.size)
    }
}
