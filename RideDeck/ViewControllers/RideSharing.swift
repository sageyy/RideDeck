import UIKit
import MapKit
import LinkPresentation

/// 裸 UIImage 交给分享面板时，系统预览偶尔只显示空白占位；补上链接元数据，
/// 让顶部预览稳定显示缩略图与标题。实际分享内容仍是原图。
final class RideShareImageItem: NSObject, UIActivityItemSource {
    private let image: UIImage
    private let title: String

    init(image: UIImage, title: String) {
        self.image = image
        self.title = title
    }

    func activityViewControllerPlaceholderItem(_ activityViewController: UIActivityViewController) -> Any {
        image
    }

    func activityViewController(_ activityViewController: UIActivityViewController,
                                itemForActivityType activityType: UIActivity.ActivityType?) -> Any? {
        image
    }

    func activityViewControllerLinkMetadata(_ activityViewController: UIActivityViewController) -> LPLinkMetadata? {
        let metadata = LPLinkMetadata()
        metadata.title = title
        let provider = NSItemProvider(object: image)
        metadata.imageProvider = provider
        metadata.iconProvider = provider
        return metadata
    }
}

@MainActor
enum RideSharing {
    enum Format: Equatable { case gpx, picture }

    static func choosePrivacy(for format: Format, record: RideRecord, from host: UIViewController, anchor: UIView) {
        guard !record.track.isEmpty else { notice("这次骑行没有可分享的 GPS 轨迹。", on: host); return }
        let masksByDefault = SettingsStore.shared.shareMasksEndpointsByDefault
        let baseMessage = format == .gpx
            ? "隐藏起终点周围 500 米内的轨迹。GPX 可在支持该格式的导航 App 中导入。"
            : "隐藏起终点周围 500 米内的轨迹。道路底图可能需要联网加载，骑行统计仍按全程显示。"
        let alert = UIAlertController(title: format == .gpx ? "导出 GPX 线路" : "分享线路图片",
                                      message: "\(baseMessage)\n当前默认：\(masksByDefault ? "隐藏起终点" : "分享完整轨迹")。",
                                      preferredStyle: .actionSheet)
        let hide = UIAlertAction(title: masksByDefault ? "隐藏起终点附近（默认）" : "隐藏起终点附近",
                                 style: .default) { [weak host, weak anchor] _ in
            guard let host, let anchor else { return }
            export(format, record: record, masking: true, from: host, anchor: anchor)
        }
        let full = UIAlertAction(title: masksByDefault ? "分享完整轨迹" : "分享完整轨迹（默认）",
                                 style: .default) { [weak host, weak anchor] _ in
            guard let host, let anchor else { return }
            export(format, record: record, masking: false, from: host, anchor: anchor)
        }
        if masksByDefault { alert.addAction(hide); alert.addAction(full) }
        else { alert.addAction(full); alert.addAction(hide) }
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
            RidePosterExport.begin(segments: segments, record: record, masked: masking, from: host, anchor: anchor)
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

    /// 高德公开 URI 不支持导入任意折线；用途经点让高德规划一条接近原始轨迹的骑行路线。
    static func openInAmap(record: RideRecord, from host: UIViewController) {
        guard let points = RideRoute.segments(record.track).filter({ $0.count >= 2 })
                .max(by: { $0.count < $1.count }) else {
            notice("这次骑行没有可分享的 GPS 轨迹。", on: host)
            return
        }
        let start = points[0], end = points[points.count - 1]
        let via = RideRoute.waypoints(from: points, limit: 12)
        let locale = Locale(identifier: "en_US_POSIX")
        func formatted(_ value: Double) -> String { String(format: "%.6f", locale: locale, value) }
        func display(_ point: TrackPoint) -> (latitude: Double, longitude: Double) {
            RideRoute.gcj02(latitude: point.latitude, longitude: point.longitude)
        }
        let startGCJ = display(start), endGCJ = display(end)
        let viaGCJ = via.map(display)

        var query: [String: String] = [
            "sourceApplication": "RideDeck",
            "slat": formatted(startGCJ.latitude), "slon": formatted(startGCJ.longitude), "sname": "起点",
            "dlat": formatted(endGCJ.latitude), "dlon": formatted(endGCJ.longitude), "dname": "终点",
            "dev": "0", "t": "0", "m": "0"
        ]
        if !viaGCJ.isEmpty {
            query["vian"] = "\(viaGCJ.count)"
            query["vialons"] = viaGCJ.map { formatted($0.longitude) }.joined(separator: "|")
            query["vialats"] = viaGCJ.map { formatted($0.latitude) }.joined(separator: "|")
            query["vianames"] = Array(repeating: "", count: viaGCJ.count).joined(separator: "|")
        }

        var components = URLComponents(string: "iosamap://path")
        components?.queryItems = query.keys.sorted().map { URLQueryItem(name: $0, value: query[$0]) }
        guard let url = components?.url else { return }
        UIApplication.shared.open(url, options: [:]) { opened in
            guard !opened else { return }
            notice("无法打开高德地图，请确认已安装或改用 GPX 分享。", on: host)
        }
    }

    static func share(_ items: [Any], from host: UIViewController, anchor: UIView, cleanup: URL? = nil) {
        let prepared = items.map { item -> Any in
            guard let image = item as? UIImage else { return item }
            return RideShareImageItem(image: image, title: "RideDeck 骑行线路")
        }
        let activity = UIActivityViewController(activityItems: prepared, applicationActivities: nil)
        if let cleanup {
            activity.completionWithItemsHandler = { _, _, _, _ in try? FileManager.default.removeItem(at: cleanup) }
        }
        activity.popoverPresentationController?.sourceView = anchor
        activity.popoverPresentationController?.sourceRect = anchor.bounds
        host.present(activity, animated: true)
    }

    static func navigate(to point: TrackPoint, name: String, from host: UIViewController, anchor: UIView) {
        guard RideRoute.isValid(point) else { return }
        let alert = UIAlertController(title: name, message: "其他地图 App 会重新规划到这个点，不会沿原骑行线路导航。", preferredStyle: .actionSheet)
        alert.addAction(UIAlertAction(title: "苹果地图", style: .default) { _ in
            let display = RideRoute.gcj02(latitude: point.latitude, longitude: point.longitude)
            let coordinate = CLLocationCoordinate2D(latitude: display.latitude, longitude: display.longitude)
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
