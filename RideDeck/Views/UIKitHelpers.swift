import UIKit

/// 通用 UIKit 小工具：卡片工厂、圆角/阴影、标签与布局辅助。
/// 所有颜色、圆角均取自 Theme.shared；主题切换时由页面调用 rd_applyCardStyle 等刷新。
/// 这里的扩展统一使用 rd_ 前缀，避免与其他模块的扩展或类型重名。
extension UIView {

    /// 生成一张标准 RideDeck 卡片（大圆角、细描边、统一阴影）。
    static func rd_card(radius: CGFloat = Theme.largeRadius) -> UIView {
        let view = UIView()
        view.rd_applyCardStyle(radius: radius)
        return view
    }

    /// 应用卡片外观。注意：layer.masksToBounds 必须为 false 才能显示阴影。
    func rd_applyCardStyle(radius: CGFloat = Theme.largeRadius) {
        backgroundColor = Theme.shared.card
        layer.cornerRadius = radius
        layer.borderWidth = 1.0 / UIScreen.main.scale
        layer.borderColor = Theme.shared.border.cgColor
        layer.masksToBounds = false
        rd_applyCardShadow()
    }

    /// 应用主题定义的卡片阴影。
    func rd_applyCardShadow() {
        let shadow = Theme.shared.cardShadow
        layer.shadowColor = shadow.color.cgColor
        layer.shadowOpacity = shadow.opacity
        layer.shadowRadius = shadow.radius
        layer.shadowOffset = shadow.offset
        layer.masksToBounds = false
    }

    /// 统一样式的标签工厂。
    static func rd_label(_ text: String = "",
                         size: CGFloat = 14,
                         weight: UIFont.Weight = .regular,
                         color: UIColor? = nil) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = .systemFont(ofSize: size, weight: weight)
        label.textColor = color ?? Theme.shared.text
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
