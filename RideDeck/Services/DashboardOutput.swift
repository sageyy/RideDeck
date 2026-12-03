import Foundation

enum DashboardOutput: Int, CaseIterable {
    case automatic, browser, cfmoto, zhangxue, carLife, airPlay, ninebot43, ninebot5, ninebot7, tailing, zeeho62, zeehoSEPlus, zeehoAE2, carLink, phone, motorcycle, qianjiang, zeehoAE4i, zeehoAE5i, zxmoto

    var title: String {
        switch self {
        case .automatic: "按车辆自动识别"
        case .browser: "浏览器（HTTP / HTTPS）"
        case .cfmoto: "春风仪表（自适应）"
        case .zhangxue: "张雪仪表（自适应）"
        case .carLife: "CarLife（实验）"
        case .airPlay: "AirPlay"
        case .ninebot43: "九号 4.3 寸"
        case .ninebot5: "九号 5 寸"
        case .ninebot7: "九号 7 寸"
        case .tailing: "台铃 4.3 寸"
        case .zeeho62: "极核 6.2 寸"
        case .zeehoSEPlus: "极核 SE+ 5/5.5 寸"
        case .zeehoAE2: "极核 AE2 Pro 5 寸"
        case .carLink: "CarLink Relay（实验）"
        case .phone: "仅本机"
        case .motorcycle: "车型专用仪表"
        case .qianjiang: "钱江赛 450 / 骁 650"
        case .zeehoAE4i: "极核 AE4i Pro+"
        case .zeehoAE5i: "极核 AE5i Pro"
        case .zxmoto: "张雪 500RR 专用协议"
        }
    }

    var pxc: Bool { self == .cfmoto || self == .zhangxue }
    /// Only outputs that accept an independent source canvas (PXC scales to its own media size).
    var supportsProjectionLayout: Bool { pxc || self == .phone || self == .browser || self == .airPlay }
    var defaultIP: String {
        switch self {
        case .ninebot43: "192.168.169.1"
        case .ninebot5, .ninebot7, .tailing: "192.168.1.1"
        default: ""
        }
    }

    /// 仪表协议仍保留原枚举值，避免旧版每车配置升级后指向错误的输出。
    static let selectableModes: [Self] = [.automatic, .browser, .phone, .airPlay]
    var isSelectableMode: Bool { Self.selectableModes.contains(self) }
}
