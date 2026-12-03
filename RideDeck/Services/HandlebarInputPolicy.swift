import Foundation

/// 春风只学习实体键。旧版存下的双击签名不参与匹配，双击动作配置照常保留。
enum HandlebarInputPolicy {
    static let learnableKeys: [HandlebarKey] = [.up, .down, .set]
    static let doublePressWindow: TimeInterval = 0.35
    static let repeatWindow: TimeInterval = 0.12

    static func doubleKey(for key: HandlebarKey) -> HandlebarKey? {
        switch key {
        case .up: return .upDouble
        case .down: return .downDouble
        default: return nil
        }
    }

    static func isDoublePress(previous: HandlebarKey, current: HandlebarKey, interval: TimeInterval) -> Bool {
        previous == current && doubleKey(for: current) != nil &&
            (repeatWindow...doublePressWindow).contains(interval)
    }

    /// PXC 帧的标识/令牌可能随每次按压变化；保留命令和负载以区分共用命令的按键。
    static func canonicalSignature(_ raw: String) -> String {
        let parts = raw.split(separator: ":", maxSplits: 3, omittingEmptySubsequences: false)
        if parts.count == 4, parts[0] == "pxc", UInt32(parts[1]) != nil {
            return "pxc:\(parts[1]):0:\(parts[3])"
        }
        switch raw {
        case "play", "pause": return "togglePlayPause"
        // 兼容旧版误把双击录成实体键的情况。
        case "volumeUpDouble": return "volumeUp"
        case "volumeDownDouble": return "volumeDown"
        default: return raw
        }
    }

    static func key(for signature: String, in vehicle: Vehicle, fallback: HandlebarKey? = nil) -> HandlebarKey? {
        let event = canonicalSignature(signature)
        if let learned = learnableKeys.first(where: { key in
            vehicle.handlebarSignature(for: key).map(canonicalSignature) == event
        }) { return learned }
        guard let fallback, !learnableKeys.contains(fallback) || vehicle.handlebarSignature(for: fallback) == nil else {
            return nil
        }
        return fallback
    }

    static func needsExclusiveMedia(in vehicle: Vehicle) -> Bool {
        learnableKeys.contains { key in
            guard let event = vehicle.handlebarSignature(for: key).map(canonicalSignature),
                  ["togglePlayPause", "nextTrack", "previousTrack"].contains(event) else { return false }
            return vehicle.handlebarAction(for: key) != .none ||
                doubleKey(for: key).map { vehicle.handlebarAction(for: $0) != .none } == true
        }
    }
}
