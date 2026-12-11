import UIKit

private typealias DockLayout = GlassDesign.FloatingDock

/// Bottom presentation of the existing UITabBarController slots, not a separate navigator.
final class RideTabDock: UIView {
    var onSelect: ((Int) -> Void)?
    private let buttons: [RideTabButton]
    private let row: UIStackView
    private let rideIndex: Int
    private let selectionTrack = RideDockSelectionView()
    private var selectionIndex: Int?

    init(items: [UITabBarItem], rideIndex: Int) {
        let buttons = items.enumerated().map { index, item in
            RideTabButton(item: item, isRide: index == rideIndex)
        }
        self.buttons = buttons
        row = UIStackView(arrangedSubviews: buttons)
        self.rideIndex = rideIndex
        super.init(frame: .zero)
        isOpaque = false
        rd_applyCardStyle(radius: 0, role: .floatingDock)
        heightAnchor.constraint(greaterThanOrEqualToConstant: DockLayout.minimumHeight).isActive = true

        // Keep the moving glass behind the controls, including the fixed Ride badge.
        selectionTrack.frame = bounds
        selectionTrack.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(selectionTrack)

        row.axis = .horizontal
        row.distribution = .fillEqually
        row.alignment = .fill
        let padding = GlassDesign.tight
        rd_fill(with: row, insets: UIEdgeInsets(top: padding, left: padding, bottom: padding, right: padding))
        for (index, button) in buttons.enumerated() {
            button.addAction(UIAction { [weak self] _ in self?.onSelect?(index) }, for: .touchUpInside)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func layoutSubviews() {
        super.layoutSubviews()
        row.layoutIfNeeded()
        placeSelectionIndicator(animated: false)
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        // The unpainted corners do not intercept touches on the page behind the dock.
        super.point(inside: point, with: event) &&
            UIBezierPath(roundedRect: bounds, cornerRadius: DockLayout.cornerRadius(for: bounds.size)).contains(point)
    }

    func updateSelection(_ index: Int) {
        // Both UITabBarController selection properties can report the same change.
        guard buttons.indices.contains(index), index != rideIndex, index != selectionIndex else { return }
        if let previous = selectionIndex { buttons[previous].isSelected = false }
        selectionIndex = index
        buttons[index].isSelected = true
        placeSelectionIndicator(animated: true)
    }

    private func placeSelectionIndicator(animated: Bool) {
        guard let selectionIndex else { return }
        let button = buttons[selectionIndex]
        let slot = button.convert(button.bounds, to: self)
        guard slot.width > 0, slot.height > 0 else { return }
        let frame = DockLayout.selectionFrame(in: slot, dockBounds: bounds)
        selectionTrack.place(index: selectionIndex, frame: frame, animated: animated)
    }
}

private final class RideTabButton: UIButton {
    private let item: UITabBarItem
    private let isRide: Bool
    private let caption = UILabel()
    private let glyph = UIImageView()

    init(item: UITabBarItem, isRide: Bool) {
        self.item = item
        self.isRide = isRide
        super.init(frame: .zero)
        isAccessibilityElement = true
        accessibilityLabel = item.title

        let iconSlot = UIView()
        let glyphSize = isRide ? DockLayout.rideGlyphSize : DockLayout.tabGlyphSize
        iconSlot.heightAnchor.constraint(equalToConstant: isRide ? DockLayout.rideDiameter : glyphSize).isActive = true
        let glyphHost: UIView
        if isRide {
            let rideBadge = RideDockBadge()
            rideBadge.backgroundColor = Theme.color(GlassDesign.action)
            iconSlot.addSubview(rideBadge)
            rideBadge.translatesAutoresizingMaskIntoConstraints = false
            let width = rideBadge.widthAnchor.constraint(equalToConstant: DockLayout.rideDiameter)
            width.priority = .defaultHigh
            NSLayoutConstraint.activate([width,
                rideBadge.heightAnchor.constraint(equalTo: rideBadge.widthAnchor),
                rideBadge.widthAnchor.constraint(lessThanOrEqualTo: iconSlot.widthAnchor),
                rideBadge.centerXAnchor.constraint(equalTo: iconSlot.centerXAnchor),
                rideBadge.centerYAnchor.constraint(equalTo: iconSlot.centerYAnchor)
            ])
            glyphHost = rideBadge
        } else {
            glyphHost = iconSlot
        }
        glyph.contentMode = .scaleAspectFit
        glyphHost.addSubview(glyph)
        glyph.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            glyph.centerXAnchor.constraint(equalTo: glyphHost.centerXAnchor),
            glyph.centerYAnchor.constraint(equalTo: glyphHost.centerYAnchor),
            glyph.widthAnchor.constraint(equalToConstant: glyphSize),
            glyph.heightAnchor.constraint(equalTo: glyph.widthAnchor)
        ])

        caption.text = item.title
        caption.textAlignment = .center
        caption.adjustsFontSizeToFitWidth = true
        caption.minimumScaleFactor = 0.85
        caption.numberOfLines = 2
        caption.lineBreakMode = .byCharWrapping
        caption.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        // Selection changes colors and images, not the label metrics or the dock's layout.
        caption.rd_useFont(size: GlassDesign.tabLabel, weight: isRide ? .semibold : .medium)
        let stack = UIStackView(arrangedSubviews: [iconSlot, caption])
        stack.axis = .vertical
        stack.spacing = DockLayout.labelGap
        stack.isUserInteractionEnabled = false
        addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: DockLayout.labelGap),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -DockLayout.labelGap),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            stack.topAnchor.constraint(greaterThanOrEqualTo: topAnchor)
        ])
        heightAnchor.constraint(greaterThanOrEqualToConstant: GlassDesign.minimumTarget).isActive = true
        updateStyle()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
    override var isSelected: Bool { didSet { if oldValue != isSelected { updateStyle() } } }
    override var isHighlighted: Bool { didSet { glyph.alpha = isHighlighted ? 0.66 : 1 } }

    private func updateStyle() {
        let foreground: UIColor = isSelected ? .label : Theme.dynamicColor(\.secondary)
        caption.textColor = isRide ? Theme.dynamicColor(\.lean) : foreground
        glyph.image = (isSelected ? item.selectedImage ?? item.image : item.image)?.withRenderingMode(.alwaysTemplate)
        glyph.tintColor = isRide ? .white : foreground
        accessibilityTraits = isSelected ? [.button, .selected] : .button
    }
}

/// The red shortcut has its own opaque face and depth, outside the glass morph group.
private final class RideDockBadge: UIView {
    private let gloss = CAGradientLayer()

    init() {
        super.init(frame: .zero)
        layer.cornerCurve = .continuous
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.24
        layer.shadowRadius = 4
        layer.shadowOffset = CGSize(width: 0, height: 2)
        gloss.colors = [UIColor.white.withAlphaComponent(0.20).cgColor, UIColor.clear.cgColor,
                        UIColor.black.withAlphaComponent(0.16).cgColor]
        gloss.locations = [0, 0.40, 1]
        gloss.borderColor = UIColor.white.withAlphaComponent(0.22).cgColor
        gloss.cornerCurve = .continuous
        gloss.masksToBounds = true
        layer.addSublayer(gloss)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let radius = DockLayout.cornerRadius(for: bounds.size)
        layer.cornerRadius = radius
        layer.shadowPath = UIBezierPath(ovalIn: bounds).cgPath
        gloss.frame = bounds
        gloss.cornerRadius = radius
        gloss.borderWidth = 1 / max(traitCollection.displayScale, 1)
        CATransaction.commit()
    }
}
