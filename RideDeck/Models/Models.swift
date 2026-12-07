import Foundation

enum VehicleCategory: String, Codable, CaseIterable {
    case sport = "仿赛"
    case street = "街跑"
    case scooter = "踏板"
    case adv = "ADV"

    var displayName: String { rawValue }
}

/// 车辆品牌。手把按键方案按品牌区分：目前只有春风使用 CarWithin 的五键方案。
enum VehicleBrand: String, Codable, CaseIterable {
    case cfmoto
    case zhangxue
    case sundiroHonda
    case wuyangHonda
    case ninebot
    case zeeho
    case tailg
    case benelli
    case voge
    case zontes
    case qianjiang
    case kove
    case morini
    case shouqu
    case cyclone
    case other

    var displayName: String {
        switch self {
        case .cfmoto: return "春风 CFMOTO"
        case .zhangxue: return "张雪机车"
        case .sundiroHonda: return "新大洲本田"
        case .wuyangHonda: return "五羊-本田"
        case .ninebot: return "九号 Ninebot"
        case .zeeho: return "极核 ZEEHO"
        case .tailg: return "台铃 TAILG"
        case .benelli: return "贝纳利"
        case .voge: return "无极"
        case .zontes: return "升仕"
        case .qianjiang: return "钱江"
        case .kove: return "凯越"
        case .morini: return "摩托莫里尼"
        case .shouqu: return "首驱"
        case .cyclone: return "赛科龙"
        case .other: return "其他品牌"
        }
    }
}

/// 春风手把上的物理按键。后续车型新增按键时在这里补 case，绑定与设置页会自动展开。
enum HandlebarKey: String, Codable, CaseIterable {
    case up, down, set, upDouble, downDouble

    var title: String {
        switch self {
        case .up: return "上键"
        case .down: return "下键"
        case .set: return "SET 键"
        case .upDouble: return "双击上键"
        case .downDouble: return "双击下键"
        }
    }

    var symbol: String {
        switch self {
        case .up: return "chevron.up"
        case .down: return "chevron.down"
        case .set: return "gearshape"
        case .upDouble: return "chevron.up.2"
        case .downDouble: return "chevron.down.2"
        }
    }

    /// 与 CarWithin 春风默认方案一致。
    var defaultAction: HandlebarAction {
        switch self {
        case .up: return .knobPrevious
        case .down: return .knobNext
        case .set: return .select
        case .upDouble: return .previous
        case .downDouble: return .next
        }
    }
}

/// 手把按键映射到的动作，与 CarWithin 的 HandlebarKeyAction 一一对应。
enum HandlebarAction: String, Codable, CaseIterable {
    case none
    case knobPrevious, knobNext
    case previous, playPause, next
    case select, back, home, siri, hookSwitch
    case volumeUp, volumeDown
    case exitCarPlay, markRidePoint

    var title: String {
        switch self {
        case .none: return "无动作"
        case .knobPrevious: return "上一项"
        case .knobNext: return "下一项"
        case .previous: return "上一曲"
        case .playPause: return "播放/暂停"
        case .next: return "下一曲"
        case .select: return "选择"
        case .back: return "返回"
        case .home: return "主页"
        case .siri: return "Siri"
        case .hookSwitch: return "接听/挂断"
        case .volumeUp: return "音量+"
        case .volumeDown: return "音量-"
        case .exitCarPlay: return "退出 CarPlay"
        case .markRidePoint: return "标记骑行地点"
        }
    }

    var symbol: String {
        switch self {
        case .none: return "slash"
        case .knobPrevious: return "chevron.up"
        case .knobNext: return "chevron.down"
        case .previous: return "backward.fill"
        case .playPause: return "playpause.fill"
        case .next: return "forward.fill"
        case .select: return "smallcircle.filled.circle"
        case .back: return "chevron.backward"
        case .home: return "house.fill"
        case .siri: return "mic.fill"
        case .hookSwitch: return "phone.fill"
        case .volumeUp: return "speaker.wave.2.fill"
        case .volumeDown: return "speaker.wave.1.fill"
        case .exitCarPlay: return "rectangle.portrait.and.arrow.right"
        case .markRidePoint: return "mappin.circle"
        }
    }

    /// 直接交给 CarPlay 会话的 HID 控制；无动作与退出由调用方单独处理。
    var carPlayControl: CarPlayControl? {
        switch self {
        case .knobPrevious: return .knobPrevious
        case .knobNext: return .knobNext
        case .previous: return .previous
        case .playPause: return .playPause
        case .next: return .next
        case .select: return .select
        case .back: return .back
        case .home: return .home
        case .siri: return .siri
        case .hookSwitch: return .hookSwitch
        case .volumeUp: return .volumeUp
        case .volumeDown: return .volumeDown
        case .none, .exitCarPlay, .markRidePoint: return nil
        }
    }
}

/// 车辆档案；车辆图片为相册导入后的本地文件名（Documents/VehicleImages 下）。
struct Vehicle: Identifiable, Codable, Equatable {
    var id: UUID
    var name: String
    var category: VehicleCategory
    var imageFileName: String?
    var note: String
    /// 品牌决定手把按键方案；旧数据没有该字段时按“其他品牌”处理。
    var brand: VehicleBrand?
    /// 该车绑定的仪表 Wi-Fi 热点；切换车辆时自动套用。
    var wifiChannel: UInt8?
    var wifiIsOpen: Bool?
    var wifiSSID: String?
    var wifiPassword: String?
    /// 该车绑定的仪表蓝牙；名称用于扫描匹配，标识可精确锁定设备。
    var bluetoothName: String?
    var bluetoothIdentifier: String?
    /// 手把按键映射（HandlebarKey.rawValue → HandlebarAction.rawValue），按车辆保存。
    var handlebarBindings: [String: String]?
    /// 学习到的手把按键信号（HandlebarKey.rawValue → 媒体事件 rawValue），按车辆保存。
    var handlebarSignatures: [String: String]?
    /// 无型号的旧车辆档案继续保留原品牌及剪影类别。
    var modelID: String?

    init(id: UUID = UUID(), name: String, category: VehicleCategory, imageFileName: String? = nil, note: String = "",
         brand: VehicleBrand? = nil,
         wifiSSID: String? = nil, wifiPassword: String? = nil,
         bluetoothName: String? = nil, bluetoothIdentifier: String? = nil,
         handlebarBindings: [String: String]? = nil,
         handlebarSignatures: [String: String]? = nil,
         modelID: String? = nil) {
        self.id = id
        self.name = name
        self.category = category
        self.imageFileName = imageFileName
        self.note = note
        self.brand = brand
        self.wifiSSID = wifiSSID
        self.wifiPassword = wifiPassword
        self.bluetoothName = bluetoothName
        self.bluetoothIdentifier = bluetoothIdentifier
        self.handlebarBindings = handlebarBindings
        self.handlebarSignatures = handlebarSignatures
        self.modelID = modelID
    }

    var resolvedBrand: VehicleBrand { brand ?? .other }

    var boundWiFiSSID: String? { Self.nonBlank(wifiSSID) }

    var boundBluetoothDescription: String? {
        Self.nonBlank(bluetoothName) ?? Self.nonBlank(bluetoothIdentifier).map { _ in "已绑定设备标识" }
    }

    /// 清空已有的 SSID 必须显式确认，拒绝时整组 Wi-Fi 参数保持原样。
    mutating func applyWiFiEdit(ssid: String?, password: String?, channel: UInt8, isOpen: Bool,
                                allowRemoval: Bool) -> Bool {
        let name = Self.nonBlank(ssid)
        guard name != nil || boundWiFiSSID == nil || allowRemoval else { return false }
        wifiSSID = name
        wifiPassword = name == nil || isOpen || password?.isEmpty == true ? nil : password
        // 信道也供手动连接时的 CarPlay 握手使用，无需绑定 SSID。
        wifiChannel = channel
        wifiIsOpen = name == nil ? nil : isOpen
        return true
    }

    private static func nonBlank(_ value: String?) -> String? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
        return value
    }

    /// 春风使用 CarWithin 的五键方案，其他品牌暂不显示手把按键。
    var isCfmoto: Bool { resolvedBrand == .cfmoto }

    func handlebarAction(for key: HandlebarKey) -> HandlebarAction {
        guard let raw = handlebarBindings?[key.rawValue],
              let action = HandlebarAction(rawValue: raw) else { return key.defaultAction }
        return action
    }

    mutating func setHandlebarAction(_ action: HandlebarAction, for key: HandlebarKey) {
        var bindings = handlebarBindings ?? [:]
        bindings[key.rawValue] = action.rawValue
        handlebarBindings = bindings
    }

    func handlebarSignature(for key: HandlebarKey) -> String? {
        handlebarSignatures?[key.rawValue]
    }

    var hasLearnedHandlebarKey: Bool {
        !(handlebarSignatures?.isEmpty ?? true)
    }

    mutating func setHandlebarSignature(_ signature: String?, for key: HandlebarKey) {
        var signatures = handlebarSignatures ?? [:]
        if let signature {
            signatures[key.rawValue] = signature
        } else {
            signatures.removeValue(forKey: key.rawValue)
        }
        handlebarSignatures = signatures.isEmpty ? nil : signatures
    }

    static let presets: [Vehicle] = [
        Vehicle(name: "ZX-4R", category: .sport, brand: .other),
        Vehicle(name: "Ninja 650", category: .street, brand: .other),
        Vehicle(name: "XMAX 300", category: .scooter, brand: .other),
        Vehicle(name: "Versys 650", category: .adv, brand: .other)
    ]
}

/// 单个轨迹采样点，按时间序列落库，用于详情页回放。
struct TrackPoint: Codable, Equatable {
    var latitude: Double
    var longitude: Double
    var altitude: Double
    var speed: Double
    var timestamp: Date
    /// 暂停、GPS 中断或恢复后开始一段新轨迹；旧版记录没有这个字段。
    var segmentStart: Bool? = nil
    /// 旧记录没有垂直精度信息；新记录会排除无效海拔。
    var altitudeValid: Bool? = nil
    /// Position-matched lean, absent on older rides or when motion was unavailable.
    var lean: TrackLean? = nil
}

struct TrackLean: Codable, Equatable {
    /// Calibrated: negative is left, positive is right. Reference-only: unsigned.
    let degrees: Int
    var referenceOnly: Bool? = nil

    static func fromMotion(magnitude: Double, signed: Double?, secondsApart: TimeInterval) -> Self? {
        let angle = signed ?? magnitude
        let limits: ClosedRange<Double> = signed == nil ? 0...65 : -65...65
        guard (-0.5...1).contains(secondsApart), limits.contains(angle) else { return nil }
        return Self(degrees: Int(angle.rounded()), referenceOnly: signed == nil ? true : nil)
    }

    var mapLabel: String {
        let prefix: String
        if referenceOnly == true { prefix = "参考 " }
        else if degrees < 0 { prefix = "左 " }
        else if degrees > 0 { prefix = "右 " }
        else { prefix = "" }
        return "\(prefix)\(degrees.magnitude)°"
    }
}

enum RideMarkerKind: String, Codable, CaseIterable {
    case favorite, scenery, rest, fuel

    var title: String {
        switch self {
        case .favorite: return "地点标记"
        case .scenery: return "风景"
        case .rest: return "休息"
        case .fuel: return "补能"
        }
    }
}

struct RideMarker: Identifiable, Codable, Equatable {
    var id = UUID()
    var point: TrackPoint
    var name = ""
    var kind: RideMarkerKind = .favorite

    var title: String { name.isEmpty ? kind.title : name }
}

/// 一次采样（传感器 + 定位），进入骑行后按固定频率产生。
struct RideSample: Codable, Equatable {
    var timestamp: Date
    var speed: Double
    var lean: Double
    var gForce: Double
    var altitude: Double
    var coordinate: TrackPoint?
}

/// 一次完整骑行记录。速度与海拔曲线、轨迹保存在同一条记录里。
struct RideRecord: Identifiable, Codable, Equatable {
    var id: UUID
    var date: Date
    var vehicleID: UUID
    var vehicleName: String
    var distance: Double
    var duration: TimeInterval
    var averageSpeed: Double
    var maxSpeed: Double
    var maxLean: Double
    var maxLeftLean: Double
    var maxRightLean: Double
    var maxG: Double
    var maxAltitude: Double
    var elevationGain: Double
    var speeds: [Double]
    var altitudes: [Double]
    var track: [TrackPoint]
    var markers: [RideMarker]? = nil
    var elevationLoss: Double? = nil
    var elevationLossIsEstimated: Bool? = nil

    var formattedDate: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy/MM/dd HH:mm"
        return formatter.string(from: date)
    }

    var durationMinutes: Int { max(0, Int((duration / 60).rounded())) }
}

/// UI 层订阅的实时快照；暂停期间仍可显示传感器读数，但不累计里程/时长/轨迹。
struct RideSnapshot {
    var speed: Double = 0
    var maxSpeed: Double = 0
    var lean: Double = 0
    /// 有符号倾角只用于界面显示左右方向；未标定时 hasSignedLean 为 false。
    var signedLean: Double = 0
    var hasSignedLean = false
    var gForce: Double = 0
    /// 横向/纵向分量，仅在已知车头方向时有效；只用于仪表显示。
    var lateralG: Double = 0
    var longitudinalG: Double = 0
    var hasDirectionalG = false
    var altitude: Double = 0
    var distance: Double = 0
    var elapsed: TimeInterval = 0
    var isRecording = false
    var isPaused = false
    var locationDenied = false
}
