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

    /// 统一样式的标签工厂。
    static func rd_label(_ text: String = "",
                         size: CGFloat = 14,
                         weight: UIFont.Weight = .regular,
                         color: UIColor? = nil) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = .systemFont(ofSize: size, weight: weight)
        label.textColor = color ?? Theme.dynamicColor(\.text)
        label.numberOfLines = 1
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
