import SwiftUI
import UIKit

private typealias DockStyle = GlassDesign.FloatingDock

private struct DockSelectionTarget: Equatable, Sendable {
    let index: Int
    let frame: CGRect
}

/// Decoration only: one renderer, clipped to the shelf and always below the buttons.
final class RideDockSelectionView: UIView {
    private var target: DockSelectionTarget?
    private var material: GlassDesign.Material?
    private var native: (view: UIView, state: DockLiquidSelectionState)?
    private var legacy: DockLegacySelection?

    init() {
        super.init(frame: .zero)
        isOpaque = false
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        clipsToBounds = true
        layer.cornerCurve = .continuous
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        let center = NotificationCenter.default
        for name in [UIAccessibility.reduceTransparencyStatusDidChangeNotification,
                     UIAccessibility.reduceMotionStatusDidChangeNotification] {
            center.removeObserver(self, name: name, object: nil)
            if window != nil {
                center.addObserver(self, selector: #selector(refreshMaterial), name: name, object: nil)
            }
        }
        refreshMaterial()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = DockStyle.cornerRadius(for: bounds.size)
    }

    func place(index: Int, frame: CGRect, animated: Bool) {
        let next = DockSelectionTarget(index: index, frame: frame)
        // Unrelated layout passes may arrive during a spring; don't reapply its target.
        guard next != target else { return }
        let canAnimate = animated && target != nil && window != nil && !UIAccessibility.isReduceMotionEnabled
        target = next
        native?.state.move(to: next, animated: canAnimate)
        legacy?.move(to: frame, animated: canAnimate)
    }

    @objc private func refreshMaterial() {
        let next: GlassDesign.Material? = window == nil ? nil : GlassSurfaceView.resolvedMaterial()
        if next != material {
            native?.view.removeFromSuperview()
            legacy?.removeFromSuperview()
            native = nil
            legacy = nil
            material = next
            guard let next else { return }

            if #available(iOS 26.0, *), next == .liquidGlass {
                let state = DockLiquidSelectionState(target: target)
                let view = UIHostingConfiguration { DockLiquidSelection(state: state) }
                    .margins(.all, 0)
                    .makeContentView()
                view.backgroundColor = .clear
                view.isOpaque = false
                view.frame = bounds
                view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                addSubview(view)
                native = (view, state)
            } else {
                let view = DockLegacySelection(solid: next == .solid)
                addSubview(view)
                legacy = view
                if let target { view.move(to: target.frame, animated: false) }
            }
        } else if UIAccessibility.isReduceMotionEnabled, let target {
            // Both accessibility preferences can resolve to solid; cancel a slide even
            // when enabling Reduce Motion does not change the current renderer.
            legacy?.move(to: target.frame, animated: false)
        }
    }
}

@MainActor
private final class DockLiquidSelectionState: ObservableObject {
    struct Presentation: Sendable {
        var target: DockSelectionTarget?
        var stretchTrigger: Int = 0
    }

    @Published private(set) var presentation: Presentation

    init(target: DockSelectionTarget?) { presentation = Presentation(target: target) }

    func move(to target: DockSelectionTarget, animated: Bool) {
        var next = presentation
        next.target = target
        if animated {
            next.stretchTrigger &+= 1
            withAnimation(.spring(response: DockStyle.springResponse, dampingFraction: Double(DockStyle.springDamping))) {
                presentation = next
            }
        } else {
            var transaction = Transaction(animation: nil)
            transaction.disablesAnimations = true
            withTransaction(transaction) { presentation = next }
        }
    }
}

@available(iOS 26.0, *)
private struct DockLiquidSelection: View {
    @ObservedObject var state: DockLiquidSelectionState
    @Namespace private var glassNamespace

    var body: some View {
        let presentation = state.presentation
        let namespace = glassNamespace
        GeometryReader { geometry in
            // Only the selection belongs to this group. A full shelf span keeps even
            // an end-to-end change within Apple's matched-geometry proximity range.
            GlassEffectContainer(spacing: geometry.size.width) {
                Color.clear.keyframeAnimator(initialValue: CGFloat.zero, trigger: presentation.stretchTrigger) { _, stretch in
                    if let target = presentation.target {
                        DockLiquidLens(target: target, stretch: stretch, namespace: namespace)
                    }
                } keyframes: { _ in
                    CubicKeyframe(CGFloat(1), duration: DockStyle.stretchRise)
                    CubicKeyframe(CGFloat.zero, duration: DockStyle.stretchRelease)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

@available(iOS 26.0, *)
private struct DockLiquidLens: View {
    let target: DockSelectionTarget
    let stretch: CGFloat
    let namespace: Namespace.ID

    nonisolated init(target: DockSelectionTarget, stretch: CGFloat, namespace: Namespace.ID) {
        self.target = target
        self.stretch = stretch
        self.namespace = namespace
    }

    var body: some View {
        let frame = target.frame
        let extra = DockStyle.stretchWidth(for: frame.width) * min(1, max(0, stretch))
        Color.clear
            .frame(width: frame.width + extra, height: frame.height)
            .glassEffect(.regular, in: Capsule(style: .continuous))
            .glassEffectID("dock-selection", in: namespace)
            .glassEffectTransition(.matchedGeometry)
            .position(x: frame.midX, y: frame.midY)
            // Replace the slot view, not the logical glass identity. Let
            // the system morph the glass, with no SwiftUI opacity swap.
            .id(target.index)
            .transition(.identity)
    }
}

/// A neutral lens over the existing shelf blur: no extra backdrop pass or frame timer.
private final class DockLegacySelection: UIView {
    private let solid: Bool
    private let finish = CAGradientLayer()

    init(solid: Bool) {
        self.solid = solid
        super.init(frame: .zero)
        isHidden = true
        isOpaque = false
        layer.cornerCurve = .continuous
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowRadius = 3
        layer.shadowOffset = CGSize(width: 0, height: 1.5)
        finish.cornerCurve = .continuous
        finish.masksToBounds = true
        layer.addSublayer(finish)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { refreshFinish() }
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if traitCollection.hasDifferentColorAppearance(comparedTo: previousTraitCollection) ||
            previousTraitCollection?.displayScale != traitCollection.displayScale { refreshFinish() }
    }

    private func refreshFinish() {
        let dark = traitCollection.userInterfaceStyle == .dark
        let fill = DockStyle.selectionFill(dark: dark, solid: solid)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        backgroundColor = Theme.color(fill.rgb, alpha: fill.alpha)
        let edge: UIColor
        finish.locations = nil
        if solid {
            finish.colors = nil
            edge = UIColor.label.resolvedColor(with: traitCollection).withAlphaComponent(0.28)
        } else if dark {
            finish.colors = [UIColor.white.withAlphaComponent(0.23).cgColor,
                             UIColor.white.withAlphaComponent(0.02).cgColor,
                             UIColor.black.withAlphaComponent(0.13).cgColor]
            finish.locations = [0, 0.42, 1]
            edge = UIColor.white.withAlphaComponent(0.25)
        } else {
            // Let the shelf show through the face; shade only the lower bevel.
            let clearWhite = UIColor.white.withAlphaComponent(0).cgColor
            let bevel = UIColor.black.withAlphaComponent(DockStyle.legacyLightSelectionBevelOpacity).cgColor
            finish.colors = [UIColor.white.withAlphaComponent(0.56).cgColor, clearWhite, clearWhite, bevel]
            finish.locations = [0, 0.38, NSNumber(value: Double(DockStyle.legacyLightSelectionBevelStart)), 1]
            edge = UIColor.black.withAlphaComponent(0.10)
        }
        finish.borderColor = edge.cgColor
        finish.borderWidth = 1 / max(traitCollection.displayScale, 1)
        layer.shadowOpacity = DockStyle.selectionShadowOpacity(dark: dark, solid: solid)
        updateShadowPath()
        CATransaction.commit()
    }

    private func updateShadowPath() {
        layer.shadowPath = layer.shadowOpacity > 0 && !bounds.isEmpty
            ? UIBezierPath(roundedRect: bounds, cornerRadius: layer.cornerRadius).cgPath : nil
    }

    func move(to frame: CGRect, animated: Bool) {
        let visible = layer.presentation() ?? layer
        let start = visible.position
        let startWidth = visible.bounds.width * visible.transform.m11
        let startHeight = visible.bounds.height * visible.transform.m22
        let canAnimate = animated && !isHidden

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.removeAllAnimations()
        self.frame = frame
        let radius = DockStyle.cornerRadius(for: bounds.size)
        layer.cornerRadius = radius
        updateShadowPath()
        finish.frame = bounds
        finish.cornerRadius = radius
        isHidden = false
        CATransaction.commit()
        guard canAnimate else { return }

        layer.add(spring("position", from: NSValue(cgPoint: start), to: NSValue(cgPoint: layer.position)),
                  forKey: "dock.slide")
        let stretch = CAKeyframeAnimation(keyPath: "transform.scale.x")
        let pulseDuration = DockStyle.stretchRise + DockStyle.stretchRelease
        stretch.values = [startWidth / frame.width, 1 + DockStyle.stretchWidth(for: frame.width) / frame.width, 1]
        stretch.keyTimes = [0, NSNumber(value: DockStyle.stretchRise / pulseDuration), 1]
        stretch.timingFunctions = [CAMediaTimingFunction(name: .easeOut), CAMediaTimingFunction(name: .easeInEaseOut)]
        stretch.duration = pulseDuration
        layer.add(stretch, forKey: "dock.stretch")
        if abs(startHeight - frame.height) > 0.01 {
            layer.add(spring("transform.scale.y", from: startHeight / frame.height, to: 1), forKey: "dock.height")
        }
    }

    private func spring(_ keyPath: String, from: Any, to: Any) -> CASpringAnimation {
        let spring = CASpringAnimation(keyPath: keyPath)
        let frequency = 2 * CGFloat.pi / CGFloat(DockStyle.springResponse)
        spring.mass = 1
        spring.stiffness = frequency * frequency
        spring.damping = 2 * DockStyle.springDamping * frequency
        spring.fromValue = from
        spring.toValue = to
        spring.duration = spring.settlingDuration
        return spring
    }
}
