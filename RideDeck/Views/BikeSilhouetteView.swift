import UIKit

/// 车型线稿占位图：用 UIBezierPath 在 320x150 的虚拟画布上画摩托侧影，
/// 按 VehicleCategory 区分仿赛 / 街跑 / 踏板 / ADV 四种姿态，不依赖任何图片资源。
final class BikeSilhouetteView: UIView {

    var category: VehicleCategory = .sport {
        didSet { setNeedsDisplay() }
    }

    private var strokeColor: UIColor = .label

    override init(frame: CGRect) {
        super.init(frame: frame)
        commonInit()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        commonInit()
    }

    private func commonInit() {
        backgroundColor = .clear
        isOpaque = false
        contentMode = .redraw
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(themeChanged),
                                               name: .rideDeckThemeChanged,
                                               object: nil)
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    @objc private func themeChanged() { setNeedsDisplay() }

    override func draw(_ rect: CGRect) {
        guard rect.width > 0, rect.height > 0, let context = UIGraphicsGetCurrentContext() else { return }

        // 与原型 SVG 的 viewBox="0 0 320 150" 保持一致，等比缩放并居中。
        let canvas = CGSize(width: 320, height: 150)
        let scale = min(rect.width / canvas.width, rect.height / canvas.height)
        strokeColor = Theme.shared.text.withAlphaComponent(Theme.shared.isDark ? 0.9 : 0.85)

        context.saveGState()
        context.translateBy(x: rect.midX, y: rect.midY)
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -canvas.width / 2, y: -canvas.height / 2)

        switch category {
        case .sport:   drawSport()
        case .street:  drawStreet()
        case .scooter: drawScooter()
        case .adv:     drawADV()
        }

        context.restoreGState()
    }

    // MARK: - 绘图原语

    /// 画一条或多条连续折线 / 曲线。
    private func line(_ width: CGFloat = 2.5, alpha: CGFloat = 1, _ drawing: (UIBezierPath) -> Void) {
        let path = UIBezierPath()
        path.lineWidth = width
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        drawing(path)
        strokeColor.withAlphaComponent(alpha).setStroke()
        path.stroke()
    }

    /// 画轮胎 / 轮毂圆。dashed 用于 ADV 的块状胎纹。
    private func circle(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat,
                        width: CGFloat = 2.5, dashed: Bool = false, alpha: CGFloat = 1) {
        let path = UIBezierPath(ovalIn: CGRect(x: x - radius, y: y - radius,
                                               width: radius * 2, height: radius * 2))
        path.lineWidth = width
        if dashed { path.setLineDash([4, 4], count: 2, phase: 0) }
        strokeColor.withAlphaComponent(alpha).setStroke()
        path.stroke()
    }

    private func wheels(rearX: CGFloat, frontX: CGFloat, y: CGFloat,
                        rearR: CGFloat = 26, frontR: CGFloat = 24, dashed: Bool = false) {
        circle(rearX, y, rearR, width: 3.5, dashed: dashed)
        circle(rearX, y, 9, width: 2)
        circle(frontX, y, frontR, width: 3.5, dashed: dashed)
        circle(frontX, y, 9, width: 2)
    }

    // MARK: - 仿赛：低趴包围、前倾风挡、短尾

    private func drawSport() {
        wheels(rearX: 86, frontX: 236, y: 104)
        line(2.5) { p in
            p.move(to: CGPoint(x: 86, y: 104))
            p.addLine(to: CGPoint(x: 138, y: 78))
            p.addLine(to: CGPoint(x: 156, y: 104))
            p.close()
        }
        line(3.5) { p in                 // 油箱 / 前包围
            p.move(to: CGPoint(x: 128, y: 80))
            p.addCurve(to: CGPoint(x: 200, y: 54),
                       controlPoint1: CGPoint(x: 158, y: 52), controlPoint2: CGPoint(x: 186, y: 50))
            p.addQuadCurve(to: CGPoint(x: 236, y: 78),
                           controlPoint: CGPoint(x: 226, y: 56))
        }
        line(3.5) { p in                 // 风挡
            p.move(to: CGPoint(x: 236, y: 78))
            p.addQuadCurve(to: CGPoint(x: 252, y: 48), controlPoint: CGPoint(x: 250, y: 64))
            p.addLine(to: CGPoint(x: 262, y: 46))
        }
        line(3.5) { p in                 // 低趴车把
            p.move(to: CGPoint(x: 252, y: 48))
            p.addLine(to: CGPoint(x: 238, y: 44))
        }
        line(4) { p in                   // 短尾座椅
            p.move(to: CGPoint(x: 120, y: 80))
            p.addLine(to: CGPoint(x: 150, y: 74))
        }
        line(3.5) { p in                 // 前叉
            p.move(to: CGPoint(x: 236, y: 104))
            p.addLine(to: CGPoint(x: 252, y: 48))
        }
        line(3, alpha: 0.5) { p in       // 低位排气
            p.move(to: CGPoint(x: 100, y: 118))
            p.addQuadCurve(to: CGPoint(x: 200, y: 120), controlPoint: CGPoint(x: 150, y: 128))
        }
    }

    // MARK: - 街跑：裸露车架、圆形大灯、上扬车把

    private func drawStreet() {
        wheels(rearX: 86, frontX: 236, y: 104, rearR: 25, frontR: 25)
        line(2.5) { p in                 // 后摇臂 + 车架三角
            p.move(to: CGPoint(x: 86, y: 104))
            p.addLine(to: CGPoint(x: 150, y: 96))
            p.addLine(to: CGPoint(x: 172, y: 66))
            p.addLine(to: CGPoint(x: 212, y: 72))
            p.addLine(to: CGPoint(x: 236, y: 104))
        }
        line(3) { p in                   // 油箱
            p.move(to: CGPoint(x: 132, y: 74))
            p.addQuadCurve(to: CGPoint(x: 186, y: 62), controlPoint: CGPoint(x: 158, y: 52))
            p.addLine(to: CGPoint(x: 198, y: 78))
        }
        line(4) { p in                   // 座椅
            p.move(to: CGPoint(x: 110, y: 72))
            p.addLine(to: CGPoint(x: 152, y: 68))
        }
        circle(230, 74, 11, width: 2.5)  // 圆大灯
        line(3) { p in                   // 上扬车把
            p.move(to: CGPoint(x: 214, y: 56))
            p.addLine(to: CGPoint(x: 232, y: 42))
            p.addLine(to: CGPoint(x: 254, y: 46))
        }
        line(3.5) { p in                 // 正置前叉
            p.move(to: CGPoint(x: 236, y: 104))
            p.addLine(to: CGPoint(x: 228, y: 62))
        }
        line(3, alpha: 0.5) { p in
            p.move(to: CGPoint(x: 118, y: 116))
            p.addQuadCurve(to: CGPoint(x: 206, y: 116), controlPoint: CGPoint(x: 162, y: 126))
        }
    }

    // MARK: - 踏板：低位踏板、前护板、无跨骑大梁

    private func drawScooter() {
        wheels(rearX: 80, frontX: 244, y: 108, rearR: 26, frontR: 26)
        line(3.5) { p in                 // 前护板
            p.move(to: CGPoint(x: 200, y: 108))
            p.addLine(to: CGPoint(x: 206, y: 54))
            p.addQuadCurve(to: CGPoint(x: 234, y: 54), controlPoint: CGPoint(x: 220, y: 44))
            p.addLine(to: CGPoint(x: 244, y: 108))
        }
        line(3) { p in                   // 踏板底座
            p.move(to: CGPoint(x: 118, y: 114))
            p.addLine(to: CGPoint(x: 204, y: 114))
        }
        line(3) { p in                   // 坐下凹式车架
            p.move(to: CGPoint(x: 80, y: 108))
            p.addLine(to: CGPoint(x: 128, y: 72))
            p.addLine(to: CGPoint(x: 186, y: 72))
            p.addLine(to: CGPoint(x: 200, y: 108))
        }
        line(4) { p in                   // 座垫
            p.move(to: CGPoint(x: 116, y: 70))
            p.addQuadCurve(to: CGPoint(x: 172, y: 68), controlPoint: CGPoint(x: 144, y: 60))
        }
        line(3) { p in                   // 后车身外壳
            p.move(to: CGPoint(x: 116, y: 70))
            p.addQuadCurve(to: CGPoint(x: 104, y: 108), controlPoint: CGPoint(x: 96, y: 84))
        }
        line(3) { p in                   // 车把与后视镜
            p.move(to: CGPoint(x: 206, y: 54))
            p.addLine(to: CGPoint(x: 232, y: 44))
            p.move(to: CGPoint(x: 216, y: 50))
            p.addLine(to: CGPoint(x: 224, y: 34))
        }
    }

    // MARK: - ADV：高风挡、长行程前叉、高位排气与边箱

    private func drawADV() {
        wheels(rearX: 82, frontX: 238, y: 104, rearR: 27, frontR: 27, dashed: true)
        line(3.5) { p in                 // 长行程前叉
            p.move(to: CGPoint(x: 238, y: 104))
            p.addLine(to: CGPoint(x: 250, y: 42))
        }
        line(3) { p in                   // 高风挡
            p.move(to: CGPoint(x: 250, y: 42))
            p.addLine(to: CGPoint(x: 258, y: 18))
            p.addLine(to: CGPoint(x: 268, y: 20))
        }
        line(3) { p in                   // 宽车把
            p.move(to: CGPoint(x: 250, y: 42))
            p.addLine(to: CGPoint(x: 230, y: 36))
        }
        line(2.5) { p in                 // 主车架
            p.move(to: CGPoint(x: 82, y: 104))
            p.addLine(to: CGPoint(x: 140, y: 74))
            p.addLine(to: CGPoint(x: 186, y: 78))
            p.addLine(to: CGPoint(x: 238, y: 104))
        }
        line(3) { p in                   // 油箱
            p.move(to: CGPoint(x: 138, y: 74))
            p.addQuadCurve(to: CGPoint(x: 190, y: 58), controlPoint: CGPoint(x: 162, y: 48))
            p.addLine(to: CGPoint(x: 198, y: 76))
        }
        line(4) { p in                   // 高位长座
            p.move(to: CGPoint(x: 108, y: 68))
            p.addLine(to: CGPoint(x: 150, y: 64))
        }
        line(2.5, alpha: 0.7) { p in     // 前挡泥板
            p.move(to: CGPoint(x: 218, y: 78))
            p.addQuadCurve(to: CGPoint(x: 260, y: 76), controlPoint: CGPoint(x: 240, y: 66))
        }
        line(2.5, alpha: 0.7) { p in     // 后货架 + 边箱
            p.move(to: CGPoint(x: 68, y: 72))
            p.addLine(to: CGPoint(x: 112, y: 72))
            p.move(to: CGPoint(x: 66, y: 76))
            p.addLine(to: CGPoint(x: 66, y: 100))
            p.addLine(to: CGPoint(x: 92, y: 100))
            p.addLine(to: CGPoint(x: 92, y: 76))
        }
        line(2.5, alpha: 0.5) { p in     // 高位排气
            p.move(to: CGPoint(x: 116, y: 116))
            p.addQuadCurve(to: CGPoint(x: 186, y: 108), controlPoint: CGPoint(x: 154, y: 112))
        }
    }
}
