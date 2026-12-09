import UIKit

/// Bottom presentation of the existing UITabBarController slots, not a separate navigator.
final class RideTabDock: UIView {
    var onSelect: ((Int) -> Void)?
    private let buttons: [RideTabButton]

    init(items: [UITabBarItem], rideIndex: Int) {
        buttons = items.enumerated().map { index, item in
            RideTabButton(item: item, isRide: index == rideIndex)
        }
        super.init(frame: .zero)
        rd_applyCardStyle(radius: GlassDesign.dockRadius, role: .chrome)
        let row = UIStackView(arrangedSubviews: buttons)
        row.axis = .horizontal
        row.distribution = .fillEqually
        rd_fill(with: row, insets: UIEdgeInsets(top: GlassDesign.tight, left: 0, bottom: GlassDesign.tight, right: 0))
        for (index, button) in buttons.enumerated() {
            button.addAction(UIAction { [weak self] _ in self?.onSelect?(index) }, for: .touchUpInside)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func updateSelection(_ index: Int) {
        for (i, button) in buttons.enumerated() { button.isSelected = i == index }
    }
}

private final class RideTabButton: UIButton {
    private let item: UITabBarItem
    private let isRide: Bool
    private let caption = UILabel()
    private let glyph = UIImageView()
    private let circle = UIView()

    init(item: UITabBarItem, isRide: Bool) {
        self.item = item
        self.isRide = isRide
        super.init(frame: .zero)
        isAccessibilityElement = true
        accessibilityLabel = item.title

        let iconSlot = UIView()
        iconSlot.heightAnchor.constraint(equalToConstant: GlassDesign.rideCircle).isActive = true
        let iconBackground = isRide ? circle : iconSlot
        if isRide {
            iconSlot.addSubview(circle)
            circle.translatesAutoresizingMaskIntoConstraints = false
            circle.backgroundColor = Theme.color(GlassDesign.action)
            circle.layer.cornerCurve = .continuous
            let diameter = circle.widthAnchor.constraint(equalToConstant: GlassDesign.rideCircle)
            diameter.priority = .defaultHigh
            NSLayoutConstraint.activate([diameter,
                circle.widthAnchor.constraint(lessThanOrEqualTo: iconSlot.widthAnchor),
                circle.heightAnchor.constraint(equalTo: circle.widthAnchor),
                circle.centerXAnchor.constraint(equalTo: iconSlot.centerXAnchor),
                circle.centerYAnchor.constraint(equalTo: iconSlot.centerYAnchor)])
        }
        glyph.contentMode = .scaleAspectFit
        iconBackground.addSubview(glyph)
        glyph.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            glyph.centerXAnchor.constraint(equalTo: iconBackground.centerXAnchor),
            glyph.centerYAnchor.constraint(equalTo: iconBackground.centerYAnchor),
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
        stack.spacing = GlassDesign.tight
        stack.isUserInteractionEnabled = false
        rd_fill(with: stack, insets: UIEdgeInsets(top: GlassDesign.tight, left: 2, bottom: GlassDesign.tight, right: 2))
        heightAnchor.constraint(greaterThanOrEqualToConstant: GlassDesign.minimumTarget).isActive = true
        updateStyle()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
    override var isSelected: Bool { didSet { if oldValue != isSelected { updateStyle() } } }
    override var isHighlighted: Bool { didSet { glyph.alpha = isHighlighted ? 0.66 : 1 } }

    override func layoutSubviews() {
        super.layoutSubviews()
        if isRide { circle.layer.cornerRadius = circle.bounds.height / 2 }
    }

    private func updateStyle() {
        caption.rd_useFont(size: GlassDesign.tabLabel, weight: isSelected || isRide ? .semibold : .medium)
        caption.textColor = Theme.dynamicColor(isRide ? \.lean : (isSelected ? \.text : \.secondary))
        glyph.image = (isSelected ? item.selectedImage ?? item.image : item.image)?.withRenderingMode(.alwaysTemplate)
        glyph.tintColor = isRide ? .white : Theme.dynamicColor(isSelected ? \.text : \.secondary)
        accessibilityTraits = isSelected ? [.button, .selected] : .button
    }
}
