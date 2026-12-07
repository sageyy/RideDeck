import UIKit
import MapKit

/// 一次性生成地图截图，不缓存底图。地图范围和路线都只使用实际准备分享的轨迹段。
@MainActor
final class RidePosterExport {
    private let segments: [[TrackPoint]]
    private let record: RideRecord
    private let masked: Bool
    private weak var host: UIViewController?
    private weak var anchor: UIView?
    private let progress = UIAlertController(title: "正在生成线路图片…", message: "正在加载苹果地图道路底图。", preferredStyle: .alert)
    private let snapshotter: MKMapSnapshotter
    private var timeout: Task<Void, Never>?
    private var resolved = false

    private init(segments: [[TrackPoint]], record: RideRecord, masked: Bool,
                 host: UIViewController, anchor: UIView, options: MKMapSnapshotter.Options) {
        self.segments = segments
        self.record = record
        self.masked = masked
        self.host = host
        self.anchor = anchor
        snapshotter = MKMapSnapshotter(options: options)
    }

    static func begin(segments: [[TrackPoint]], record: RideRecord, masked: Bool,
                      from host: UIViewController, anchor: UIView) {
        guard let options = RideRouteMap.options(for: segments, size: RideSharePoster.mapFrame.size,
                                                style: .light, scale: 2) else { return }
        let export = Self(segments: segments, record: record, masked: masked, host: host, anchor: anchor, options: options)
        export.progress.addAction(UIAlertAction(title: "取消", style: .cancel) { [weak export] _ in export?.cancel() })
        host.present(export.progress, animated: true) { export.start() }
    }

    private func start() {
        guard !resolved else { return }
        // 看不到底图时不中断分享流程，但由用户选择是否发示意图。
        timeout = Task { [self] in
            try? await Task.sleep(nanoseconds: 12_000_000_000)
            guard !Task.isCancelled else { return }
            complete(nil)
        }
        snapshotter.start(with: .main) { [weak self] snapshot, _ in
            Task { @MainActor in self?.complete(snapshot) }
        }
    }

    private func cancel() {
        resolved = true
        timeout?.cancel()
        timeout = nil
        snapshotter.cancel()
    }

    private func complete(_ snapshot: MKMapSnapshotter.Snapshot?) {
        guard !resolved else { return }
        resolved = true
        timeout?.cancel()
        timeout = nil
        if snapshot == nil { snapshotter.cancel() }
        progress.dismiss(animated: true) { [self] in
            guard let host, let anchor, anchor.window != nil else { return }
            if let snapshot {
                let image = RideSharePoster.image(segments: segments, record: record, masked: masked, map: snapshot)
                RideSharing.share([image], from: host, anchor: anchor)
            } else {
                offerFallback(from: host, anchor: anchor)
            }
        }
    }

    private func offerFallback(from host: UIViewController, anchor: UIView) {
        let alert = UIAlertController(title: "道路底图暂不可用",
                                      message: "可切换到能上网的网络后重试，也可仅分享轨迹示意和骑行数据。",
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "重试地图", style: .default) { [weak host, weak anchor, self] _ in
            guard let host, let anchor else { return }
            Self.begin(segments: segments, record: record, masked: masked, from: host, anchor: anchor)
        })
        alert.addAction(UIAlertAction(title: "仅分享轨迹图", style: .default) { [weak host, weak anchor, self] _ in
            guard let host, let anchor else { return }
            let image = RideSharePoster.image(segments: segments, record: record, masked: masked, map: nil)
            RideSharing.share([image], from: host, anchor: anchor)
        })
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        host.present(alert, animated: true)
    }
}

@MainActor
private enum RideSharePoster {
    private static let canvas = CGSize(width: 560, height: 804)
    static let mapFrame = CGRect(x: 28, y: 112, width: 504, height: 352)
    private static let background = UIColor(red: 0.07, green: 0.10, blue: 0.13, alpha: 1)
    private static let tile = UIColor(red: 0.11, green: 0.15, blue: 0.19, alpha: 1)
    private static let muted = UIColor(white: 0.72, alpha: 1)
    private static let orange = UIColor(red: 1, green: 0.56, blue: 0.14, alpha: 1)

    static func image(segments: [[TrackPoint]], record: RideRecord, masked: Bool,
                      map: MKMapSnapshotter.Snapshot?) -> UIImage {
        let units = SettingsStore.shared.unitSystem
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        format.opaque = true
        return UIGraphicsImageRenderer(size: canvas, format: format).image { output in
            background.setFill()
            output.fill(CGRect(origin: .zero, size: canvas))
            text("RideDeck", x: 28, y: 23, width: 504, size: 33, weight: .heavy)
            text("骑行线路", x: 28, y: 69, width: 504, size: 20, weight: .semibold, color: muted)
            if masked {
                // 只用图标标记隐藏状态，不在图片里用文字暴露隐私选择。
                let badge = UIImage(systemName: "eye.slash.fill")?
                    .withTintColor(muted, renderingMode: .alwaysOriginal)
                badge?.draw(in: CGRect(x: 490, y: 69, width: 20, height: 20))
            }
            if let map {
                map.image.draw(in: mapFrame) // 保留完整快照和地图归属，不裁剪角落。
                RideRouteMap.drawRoute(segments, on: map, in: mapFrame, context: output.cgContext, color: orange)
            } else {
                tile.setFill()
                output.fill(mapFrame)
                RideTraceView.draw(segments: segments, in: mapFrame,
                                   insets: UIEdgeInsets(top: 35, left: 32, bottom: 35, right: 32),
                                   line: orange, guide: UIColor.white.withAlphaComponent(0.13), grid: false)
            }
            drawStats(record, units: units)
            let note = map == nil ? "全程数据 · 轨迹示意，无道路底图" : "统计按全程显示 · 线路叠加于苹果地图"
            text(note, x: 28, y: 741, width: 504, size: 14, weight: .medium, color: muted)
            if record.descent?.estimated == true {
                text("累计下降为旧版轨迹海拔估算", x: 28, y: 765, width: 504, size: 13, weight: .regular, color: muted)
            }
        }
    }

    private static func drawStats(_ record: RideRecord, units: RideUnitSystem) {
        let descent = record.descent
        let leanSides = record.maxLeftLean > 0 || record.maxRightLean > 0
            ? "左 \(fixed(record.maxLeftLean, digits: 0))°  右 \(fixed(record.maxRightLean, digits: 0))°" : nil
        let duration = record.duration >= 60 ? "\(record.durationMinutes) min" : "\(fixed(record.duration, digits: 0)) s"
        let data: [(title: String, value: String, detail: String?)] = [
            ("里程", "\(units.formattedDistance(record.distance)) \(units.distanceUnit)", nil),
            ("骑行用时", duration, nil),
            ("最高车速", "\(units.formattedSpeed(record.maxSpeed)) \(units.speedUnit)", nil),
            ("平均车速", "\(units.formattedSpeed(record.averageSpeed)) \(units.speedUnit)", nil),
            ("最大倾角", "\(fixed(record.maxLean, digits: 0))°", leanSides),
            ("最大 G 值", "\(fixed(record.maxG, digits: 2)) g", nil),
            ("累计爬升", "\(fixed(record.elevationGain, digits: 0)) m", nil),
            ("累计下降", descent.map { "\($0.estimated ? "≈" : "")\(fixed($0.meters, digits: 0)) m" } ?? "—", nil),
            ("最高海拔", "\(fixed(record.maxAltitude, digits: 0)) m", nil)
        ]
        let width = (mapFrame.width - 20) / 3
        for (index, stat) in data.enumerated() {
            let x = mapFrame.minX + CGFloat(index % 3) * (width + 10)
            let y = mapFrame.maxY + 14 + CGFloat(index / 3) * 85
            tile.setFill()
            UIBezierPath(roundedRect: CGRect(x: x, y: y, width: width, height: 77), cornerRadius: 12).fill()
            text(stat.title, x: x + 12, y: y + 8, width: width - 24, size: 14, weight: .medium, color: muted)
            text(stat.value, x: x + 12, y: y + 27, width: width - 24, size: 23, weight: .bold,
                 color: index == 2 || index == 4 ? orange : .white)
            if let detail = stat.detail {
                text(detail, x: x + 12, y: y + 55, width: width - 24, size: 12, weight: .medium, color: muted)
            }
        }
    }

    private static func fixed(_ value: Double, digits: Int = 1) -> String {
        guard value.isFinite else { return "—" }
        return String(format: "%.*f", digits, value)
    }


    private static func text(_ value: String, x: CGFloat, y: CGFloat, width: CGFloat, size: CGFloat,
                             weight: UIFont.Weight, color: UIColor = .white) {
        let string = value as NSString
        let font = UIFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
        let actual = string.size(withAttributes: [.font: font]).width
        let fitted = actual > width ? font.withSize(size * width / actual) : font
        string.draw(at: CGPoint(x: x, y: y), withAttributes: [.foregroundColor: color, .font: fitted])
    }
}
