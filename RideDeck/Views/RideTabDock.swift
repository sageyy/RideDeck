import UIKit

private typealias DockLayout = GlassDesign.FloatingDock

/// Bottom presentation of the existing UITabBarController slots, not a separate navigator.
final class RideTabDock: UIView {
    var onSelect: ((Int) -> Void)?
    private let buttons: [RideTabButton]
    private let row: UIStackView
    private let rideIndex: Int
    private let selectionIndicator = UIView()
    private var selectionIndex: Int?
    private var indicatorTarget: CGRect?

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

        // A single highlight above the material, below all the controls (including Ride).
        selectionIndicator.isOpaque = false
        selectionIndicator.isHidden = true
        selectionIndicator.isUserInteractionEnabled = false
        selectionIndicator.accessibilityElementsHidden = true
        selectionIndicator.layer.cornerCurve = .continuous
        addSubview(selectionIndicator)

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

    override func didMoveToWindow() {
        super.didMoveToWindow()
        let center = NotificationCenter.default
        for name in [UIAccessibility.reduceTransparencyStatusDidChangeNotification,
                     UIAccessibility.reduceMotionStatusDidChangeNotification] {
            center.removeObserver(self, name: name, object: nil)
            if window != nil {
                center.addObserver(self, selector: #selector(accessibilityChanged), name: name, object: nil)
            }
        }
        accessibilityChanged()
    }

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
        let target = DockLayout.selectionFrame(in: slot)
        // A subsequent layout pass must not snap an in-flight spring to the same target.
        guard target != indicatorTarget else { return }
        let canAnimate = animated && indicatorTarget != nil && window != nil && !UIAccessibility.isReduceMotionEnabled
        indicatorTarget = target
        let place = {
            self.selectionIndicator.frame = target
            self.selectionIndicator.layer.cornerRadius = DockLayout.cornerRadius(for: target.size)
        }
        if canAnimate {
            UIView.animate(withDuration: DockLayout.springDuration, delay: 0,
                           usingSpringWithDamping: DockLayout.springDamping, initialSpringVelocity: 0,
                           options: [.beginFromCurrentState, .allowUserInteraction], animations: place)
        } else {
            UIView.performWithoutAnimation {
                selectionIndicator.layer.removeAllAnimations()
                place()
                selectionIndicator.isHidden = false
            }
        }
    }

    @objc private func accessibilityChanged() {
        let reduceMotion = UIAccessibility.isReduceMotionEnabled
        if reduceMotion || window == nil { selectionIndicator.layer.removeAllAnimations() }
        let solid = UIAccessibility.isReduceTransparencyEnabled || reduceMotion
        selectionIndicator.backgroundColor = UIColor { traits in
            let fill = DockLayout.selectionFill(dark: traits.userInterfaceStyle == .dark, solid: solid)
            return Theme.color(fill.rgb, alpha: fill.alpha)
        }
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
        let accent = Theme.dynamicColor(\.lean)
        let secondary = Theme.dynamicColor(\.secondary)
        caption.textColor = isRide || isSelected ? accent : secondary
        glyph.image = (isSelected ? item.selectedImage ?? item.image : item.image)?.withRenderingMode(.alwaysTemplate)
        glyph.tintColor = isRide ? .white : (isSelected ? accent : secondary)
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
