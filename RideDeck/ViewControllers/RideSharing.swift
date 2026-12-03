import UIKit
import MapKit

@MainActor
enum RideSharing {
    enum Format: Equatable { case gpx, picture }

    static func choosePrivacy(for format: Format, record: RideRecord, from host: UIViewController, anchor: UIView) {
        guard !record.track.isEmpty else { notice("这次骑行没有可分享的 GPS 轨迹。", on: host); return }
        let alert = UIAlertController(title: format == .gpx ? "导出 GPX 线路" : "分享线路图片",
                                      message: "推荐隐藏起点和终点周围 500 米内的轨迹。GPX 可在支持该格式的导航 App 中导入。",
                                      preferredStyle: .actionSheet)
        alert.addAction(UIAlertAction(title: "隐藏起终点附近（推荐）", style: .default) { [weak host, weak anchor] _ in
            guard let host, let anchor else { return }
            export(format, record: record, masking: true, from: host, anchor: anchor)
        })
        alert.addAction(UIAlertAction(title: "分享完整轨迹", style: .default) { [weak host, weak anchor] _ in
            guard let host, let anchor else { return }
            export(format, record: record, masking: false, from: host, anchor: anchor)
        })
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        present(alert, from: host, anchor: anchor)
    }

    private static func export(_ format: Format, record: RideRecord, masking: Bool, from host: UIViewController, anchor: UIView) {
        let segments = RideRoute.segments(record.track, maskingEnds: masking).filter { $0.count >= 2 }
        guard !segments.isEmpty else {
            notice(masking ? "隐藏起终点附近后，剩余轨迹不足以分享。" : "没有足够的连续轨迹点。", on: host)
            return
        }
        if format == .picture {
            share([picture(segments, record: record, masked: masking)], from: host, anchor: anchor)
            return
        }
        guard let data = RideRoute.gpx(segments) else { return }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let url = directory.appendingPathComponent("RideDeck-骑行线路.gpx")
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
            share([url], from: host, anchor: anchor, cleanup: directory)
        } catch {
            try? FileManager.default.removeItem(at: directory)
            notice("未能生成 GPX 文件，请检查存储后重试。", on: host)
        }
    }

    static func share(_ items: [Any], from host: UIViewController, anchor: UIView, cleanup: URL? = nil) {
        let activity = UIActivityViewController(activityItems: items, applicationActivities: nil)
        if let cleanup {
            activity.completionWithItemsHandler = { _, _, _, _ in try? FileManager.default.removeItem(at: cleanup) }
        }
        activity.popoverPresentationController?.sourceView = anchor
        activity.popoverPresentationController?.sourceRect = anchor.bounds
        host.present(activity, animated: true)
    }

    private static func picture(_ segments: [[TrackPoint]], record: RideRecord, masked: Bool) -> UIImage {
        let size = CGSize(width: 560, height: 660)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor(red: 0.07, green: 0.10, blue: 0.13, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            func text(_ title: String, x: CGFloat, y: CGFloat, size: CGFloat, weight: UIFont.Weight, color: UIColor = .white) {
                (title as NSString).draw(at: CGPoint(x: x, y: y), withAttributes: [.foregroundColor: color, .font: UIFont.systemFont(ofSize: size, weight: weight)])
            }
            text("RideDeck", x: 30, y: 28, size: 31, weight: .heavy)
            text(masked ? "骑行线路 · 已隐藏起终点附近" : "骑行线路", x: 30, y: 77, size: 22, weight: .semibold, color: .lightGray)
            RideTraceView.draw(segments: segments, in: CGRect(x: 30, y: 126, width: 500, height: 398),
                               insets: UIEdgeInsets(top: 23, left: 23, bottom: 23, right: 23),
                               line: .systemOrange, guide: UIColor.white.withAlphaComponent(0.12))
            text("\(String(format: "%.1f", record.distance)) km     \(record.durationMinutes) min", x: 30, y: 554, size: 30, weight: .bold)
            text("本次骑行统计 · 示意轨迹，不含道路底图", x: 30, y: 604, size: 18, weight: .medium, color: .lightGray)
        }
    }

    static func navigate(to point: TrackPoint, name: String, from host: UIViewController, anchor: UIView) {
        guard RideRoute.isValid(point) else { return }
        let alert = UIAlertController(title: name, message: "其他地图 App 会重新规划到这个点，不会沿原骑行线路导航。", preferredStyle: .actionSheet)
        alert.addAction(UIAlertAction(title: "苹果地图", style: .default) { _ in
            let coordinate = CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude)
            let item = MKMapItem(placemark: MKPlacemark(coordinate: coordinate))
            item.name = name
            item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving])
        })
        // 使用 Apple GPS 坐标，交由地图 App 按其 URI 文档处理坐标转换。
        let lat = String(point.latitude), lon = String(point.longitude)
        let amap = ["sourceApplication": "RideDeck", "dlat": lat, "dlon": lon, "dname": name, "dev": "1", "t": "0"]
        let baidu = ["destination": "latlng:\(lat),\(lon)|name:\(name.replacingOccurrences(of: "|", with: " "))",
                     "mode": "driving", "coord_type": "wgs84", "src": "ios.ridedeck.RideDeck"]
        for (label, endpoint, query) in [("高德地图", "iosamap://path", amap), ("百度地图", "baidumap://map/direction", baidu)] {
            alert.addAction(UIAlertAction(title: label, style: .default) { [weak host] _ in
                var parts = URLComponents(string: endpoint)
                parts?.queryItems = query.sorted(by: { $0.key < $1.key }).map { URLQueryItem(name: $0.key, value: $0.value) }
                guard let url = parts?.url else { return }
                UIApplication.shared.open(url, options: [:]) { opened in
                    if !opened, let host { notice("无法打开\(label)，请确认已安装或改用苹果地图。", on: host) }
                }
            })
        }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        present(alert, from: host, anchor: anchor)
    }

    static func present(_ alert: UIAlertController, from host: UIViewController, anchor: UIView) {
        alert.popoverPresentationController?.sourceView = anchor
        alert.popoverPresentationController?.sourceRect = anchor.bounds
        host.present(alert, animated: true)
    }

    private static func notice(_ text: String, on host: UIViewController) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak host] in
            let alert = UIAlertController(title: "骑行线路", message: text, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "好", style: .cancel))
            host?.present(alert, animated: true)
        }
    }
}
