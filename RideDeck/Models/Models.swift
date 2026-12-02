import Foundation

enum VehicleCategory: String, Codable, CaseIterable {
    case sport = "仿赛"
    case street = "街跑"
    case scooter = "踏板"
    case adv = "ADV"

    var displayName: String { rawValue }
}

/// 车辆档案；车辆图片为相册导入后的本地文件名（Documents/VehicleImages 下）。
struct Vehicle: Identifiable, Codable, Equatable {
    var id: UUID
    var name: String
    var category: VehicleCategory
    var imageFileName: String?
    var note: String
    /// 该车绑定的仪表 Wi-Fi 热点；切换车辆时自动套用。
    var wifiSSID: String?
    var wifiPassword: String?
    /// 该车绑定的仪表蓝牙；名称用于扫描匹配，标识可精确锁定设备。
    var bluetoothName: String?
    var bluetoothIdentifier: String?

    init(id: UUID = UUID(), name: String, category: VehicleCategory, imageFileName: String? = nil, note: String = "",
         wifiSSID: String? = nil, wifiPassword: String? = nil,
         bluetoothName: String? = nil, bluetoothIdentifier: String? = nil) {
        self.id = id
        self.name = name
        self.category = category
        self.imageFileName = imageFileName
        self.note = note
        self.wifiSSID = wifiSSID
        self.wifiPassword = wifiPassword
        self.bluetoothName = bluetoothName
        self.bluetoothIdentifier = bluetoothIdentifier
    }

    static let presets: [Vehicle] = [
        Vehicle(name: "ZX-4R", category: .sport),
        Vehicle(name: "Ninja 650", category: .street),
        Vehicle(name: "XMAX 300", category: .scooter),
        Vehicle(name: "Versys 650", category: .adv)
    ]
}

/// 单个轨迹采样点，按时间序列落库，用于详情页回放。
struct TrackPoint: Codable, Equatable {
    var latitude: Double
    var longitude: Double
    var altitude: Double
    var speed: Double
    var timestamp: Date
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
    var lean: Double = 0
    var gForce: Double = 0
    var altitude: Double = 0
    var distance: Double = 0
    var elapsed: TimeInterval = 0
    var isRecording = false
    var isPaused = false
    var locationDenied = false
}
