import CoreImage
import CoreLocation
import UIKit

/// Renders a small, noninteractive telemetry panel once per changed text. The
/// same bitmap is shown locally and composited into Ninebot's encoded video.
final class BMSOverlayPresenter {
    private let imageView = UIImageView()
    private var cachedText: String?
    private var cachedImage: CGImage?
    private var cachedConfiguration: ANTBMSCardConfiguration?
    private var constraints: [NSLayoutConstraint] = []
    var onImage: ((CGImage?, ANTBMSCardConfiguration) -> Void)?

    func attach(to surface: UIView) {
        imageView.isUserInteractionEnabled = false
        imageView.isAccessibilityElement = true
        imageView.accessibilityLabel = "电池实时信息"
        imageView.contentMode = .scaleAspectFit
        imageView.translatesAutoresizingMaskIntoConstraints = false
        imageView.isHidden = true
        surface.addSubview(imageView)
        cachedConfiguration = nil // Layout must be rebuilt even if telemetry arrived before attachment.
    }

    func update(enabled: Bool, reading: ANTBMSReading?, status: String,
                configuration: ANTBMSCardConfiguration) {
        guard enabled else {
            let wasVisible = !imageView.isHidden
            imageView.isHidden = true
            cachedText = nil; cachedImage = nil; cachedConfiguration = nil
            if wasVisible { onImage?(nil, configuration) }
            return
        }
        let text: String
        if let reading {
            text = configuration.lines(for: reading).joined(separator: "\n")
        } else {
            text = "ANT BMS · 无实时数据\n" + (status.contains("过期") || status.contains("断开") || status.contains("重连")
                ? "连接失联，等待恢复" : "等待电池数据")
        }
        let previousLineCount = cachedText?.components(separatedBy: "\n").count
        let lineCount = min(2, text.components(separatedBy: "\n").count)
        let changed = text != cachedText || cachedConfiguration != configuration || imageView.isHidden
        let needsLayout = previousLineCount != lineCount || cachedConfiguration != configuration
        if text != cachedText || cachedConfiguration?.background != configuration.background {
            cachedImage = Self.render(text, alarm: reading?.hasAlarm == true, background: configuration.background)
            imageView.image = cachedImage.map { UIImage(cgImage: $0) }
            imageView.accessibilityValue = text.replacingOccurrences(of: "\n", with: "，")
        }
        cachedText = text; cachedConfiguration = configuration
        imageView.isHidden = false
        if let surface = imageView.superview, needsLayout {
            layout(on: surface, configuration: configuration, lineCount: lineCount)
        }
        if changed { onImage?(cachedImage, configuration) }
    }

    /// Used by settings only. A sample reading must never enter the live overlay.
    static func preview(_ reading: ANTBMSReading, configuration: ANTBMSCardConfiguration) -> CGImage? {
        render(configuration.lines(for: reading).joined(separator: "\n"),
               alarm: reading.hasAlarm, background: configuration.background)
    }

    private func layout(on surface: UIView, configuration: ANTBMSCardConfiguration, lineCount: Int) {
        NSLayoutConstraint.deactivate(constraints)
        constraints = [
            configuration.position.isAtRight
                ? imageView.trailingAnchor.constraint(equalTo: surface.trailingAnchor, constant: -6)
                : imageView.leadingAnchor.constraint(equalTo: surface.leadingAnchor, constant: 6),
            imageView.widthAnchor.constraint(equalTo: surface.widthAnchor, multiplier: CGFloat(configuration.size.widthFraction)),
            imageView.heightAnchor.constraint(equalTo: imageView.widthAnchor,
                multiplier: CGFloat(lineCount == 1 ? 72 : 122) / 640),
            configuration.position.isAtTop
                ? imageView.topAnchor.constraint(equalTo: surface.topAnchor, constant: 6)
                : imageView.bottomAnchor.constraint(equalTo: surface.bottomAnchor, constant: -6)
        ]
        NSLayoutConstraint.activate(constraints)
    }

    private static func render(_ text: String, alarm: Bool, background: ANTBMSCardConfiguration.Background) -> CGImage? {
        let lineCount = min(2, text.components(separatedBy: "\n").count)
        let size = CGSize(width: 640, height: lineCount == 1 ? 72 : 122)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            UIColor.black.withAlphaComponent(background.opacity).setFill()
            UIBezierPath(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 16).fill()
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineBreakMode = .byTruncatingTail
            let color: UIColor = alarm ? .systemOrange : .white
            for (index, line) in text.components(separatedBy: "\n").prefix(2).enumerated() {
                let baseFont = UIFont.monospacedDigitSystemFont(ofSize: 36, weight: .semibold)
                let width = (line as NSString).size(withAttributes: [.font: baseFont]).width
                let font = UIFont.monospacedDigitSystemFont(ofSize: min(36, max(18, 36 * 604 / max(1, width))), weight: .semibold)
                (line as NSString).draw(in: CGRect(x: 18, y: CGFloat(12 + index * 50), width: 604, height: 48), withAttributes: [
                    .font: font, .foregroundColor: color, .paragraphStyle: paragraph
                ])
            }
        }.cgImage
    }
}

/// A display-only snapshot. Sensor sampling, ride statistics and storage are independent.
struct LargeReadout {
    enum Signature: Equatable {
        case panels(generation: Int, values: String)
        case dashboard(DashboardReadout)
    }

    let readout: TelemetryReadout
    let layout: TelemetryLayout
    let signature: Signature
    let gravity: GravityDialReading?

    var browserMessage: [String: Any] {
        switch signature {
        case .dashboard(let model): return model.browserMessage
        case .panels: return ["type": "readout", "panels": readout.browserPanels(layout: layout, gravity: gravity)]
        }
    }

    var mapDashboard: DashboardReadout? {
        guard case .dashboard(let model) = signature, model.showsMap else { return nil }
        return model
    }

    static let emptyMessage: [String: Any] = ["type": "readout", "panels": []]
}

/// One overlay per receiver attempt, even when it starts with the display turned off.
final class LargeReadoutOverlay: @unchecked Sendable {
    struct Snapshot {
        let epoch: UInt64
        let time: TimeInterval
        let model: LargeReadout?
        let presentation: DashboardPresentation
        let gravityMotion: GravityDialMotion?
    }

    struct Scene {
        let image: CIImage
        let hasMapWindow: Bool
        let presentation: DashboardPresentation
        let picture: CGRect?
    }
    private struct BitmapKey: Equatable {
        let size: CGSize
        let mapPicture: CGRect?
        let signature: LargeReadout.Signature
    }

    let vehicleID: UUID
    private let sidebarOnRight: Bool
    private let lock = NSLock()
    private var refresh = DashboardRefreshGate()
    private var latest: Snapshot?
    private var bitmap: (key: BitmapKey, image: CIImage)?
    // Accessed only while taking a snapshot on the main queue. No weather task is started.
    private var weatherCache = DashboardWeatherCacheReader()
    private var clock = DashboardClock()

    init(vehicleID: UUID, presentation: DashboardPresentation, sidebarOnRight: Bool) {
        self.vehicleID = vehicleID
        self.sidebarOnRight = sidebarOnRight
        refresh.select(presentation)
    }

    var isEnabled: Bool { lock.withLock { refresh.active } }

    // Called from the main queue; no telemetry work until an output requests its next frame.
    @discardableResult
    func select(_ presentation: DashboardPresentation) -> Bool {
        lock.withLock {
            guard refresh.select(presentation) else { return false }
            // A skin-to-skin switch may show the last valid frame until the first new sample.
            // Turning everything off releases the sample and bitmap immediately.
            if !presentation.isEnabled {
                latest = nil
                bitmap = nil
            }
            return true
        }
    }

    func browserMessage() -> [String: Any]? {
        guard let sample = snapshot() else { return nil }
        return sample.model?.browserMessage ?? LargeReadout.emptyMessage
    }

    func snapshot() -> Snapshot? {
        let now = ProcessInfo.processInfo.systemUptime
        let result = lock.withLock {
            (latest.flatMap { now - $0.time < 0.75 ? $0 : nil }, refresh.request(at: now))
        }
        if let epoch = result.1 {
            DispatchQueue.main.async { [weak self] in
                guard let self, let presentation = self.lock.withLock({
                    self.refresh.active && self.refresh.epoch == epoch ? self.refresh.presentation : nil
                }) else { return }
                let model = self.collect(presentation)
                self.lock.withLock {
                    guard self.refresh.complete(epoch) else { return }
                    let time = ProcessInfo.processInfo.systemUptime
                    var motion: GravityDialMotion?
                    if let target = model?.gravity?.position {
                        let from = self.latest.flatMap { prior in
                            time - prior.time < 0.75 ? prior.gravityMotion?.position(at: time) : nil
                        }
                        motion = GravityDialMotion(from: from ?? target, target: target, start: time)
                    }
                    self.latest = Snapshot(epoch: epoch, time: time, model: model, presentation: presentation,
                                           gravityMotion: motion)
                    if model == nil { self.bitmap = nil }
                }
            }
        }
        return result.0
    }

    private func collect(_ presentation: DashboardPresentation) -> LargeReadout? {
        guard presentation.isEnabled else { return nil }
        let store = TelemetryLayoutStore.shared
        let layout = store.layout(for: vehicleID)
        guard presentation != .panels || layout.hasVisiblePanel else { return nil }
        let readout = Self.liveReadout(layout: layout)
        if presentation == .panels {
            let config = layout.config(.gravity)
            let gravity = config.visible ? readout.gravityDial(config) : nil
            let artwork = readout.panelsBitmapKey(layout: layout, gravity: gravity)
            return LargeReadout(readout: readout, layout: layout,
                                signature: .panels(generation: store.generation, values: artwork), gravity: gravity)
        }
        guard case .skin(let configuration) = presentation else { return nil }
        let now = Date()
        var altitude: Double?
        if configuration.displays(.altitude), let fix = LocationService.shared.lastLocation,
           !LocationService.shared.isDenied, (-1...12).contains(now.timeIntervalSince(fix.timestamp)),
           fix.horizontalAccuracy >= 0, fix.verticalAccuracy >= 0, fix.altitude.isFinite {
            altitude = fix.altitude
        }
        let weather = configuration.displays(.weather) && SettingsStore.shared.homeWeatherEnabled
            ? weatherCache.read(near: LocationService.shared.weatherLocation, now: now) : nil
        let timeText = configuration.displays(.time) ? clock.text(at: now) : nil
        let model = DashboardReadout(configuration: configuration, telemetry: readout, altitude: altitude,
                                     weather: weather, timeText: timeText, sidebarOnRight: sidebarOnRight)
        return LargeReadout(readout: readout, layout: layout, signature: .dashboard(model), gravity: nil)
    }

    /// The panel editor can also read today's live snapshot while no output session is running.
    static func liveReadout(layout: TelemetryLayout) -> TelemetryReadout {
        let snapshot = RideRecorder.shared.displaySnapshot
        let reading = CarPlayService.shared.bms.freshReading
        var thresholds = TelemetryThresholds.standard
        thresholds.leanScale = layout.leanScale
        thresholds.speedFullScale = layout.speedFullScaleKPH
        return TelemetryReadout(
            speed: max(0, snapshot.speed), peakSpeed: max(0, snapshot.maxSpeed), lean: snapshot.lean,
            signedLean: snapshot.hasSignedLean ? snapshot.signedLean : nil, gForce: max(0, snapshot.gForce),
            lateralG: snapshot.hasDirectionalG ? snapshot.lateralG : nil,
            longitudinalG: snapshot.hasDirectionalG ? snapshot.longitudinalG : nil,
            soc: reading?.stateOfCharge, voltage: reading?.voltage, current: reading?.current,
            units: SettingsStore.shared.unitSystem, thresholds: thresholds)
    }

    /// Layout only the existing video. The output pixel size, frame rate and encoder stay unchanged.
    static func compose(_ source: CIImage, in bounds: CGRect, videoBounds: CGRect? = nil,
                        overlay: LargeReadoutOverlay?, sample: Snapshot?) -> Scene {
        let clip = (videoBounds ?? bounds).intersection(bounds)
        let model = bounds.width > 8 && bounds.height > 8 ? sample?.model : nil
        let map = model.flatMap { $0.mapDashboard }.flatMap { dashboard in
            let aperture = DashboardMapLayout.coreImageViewport(in: bounds, skin: dashboard.skin).intersection(clip)
            return DashboardMapLayout.place(source: source.extent, in: aperture, framing: dashboard.mapFraming,
                                            sidebarOnRight: dashboard.sidebarOnRight)
        }
        let graphic = model.flatMap { overlay?.graphic(for: $0, bounds: bounds, mapPicture: map?.picture, epoch: sample?.epoch ?? 0) }
        let visibleMap = graphic == nil ? nil : map
        let region = visibleMap?.source ?? source.extent
        let fit = visibleMap?.picture ?? DashboardMapLayout.aspectFit(region.size, in: clip)
        var canvas = CIImage(color: .black).cropped(to: bounds)
        if !fit.isEmpty {
            let scale = fit.width / region.width
            let picture = region == source.extent ? source : source.cropped(to: region)
            let positioned = picture.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
                .transformed(by: CGAffineTransform(translationX: fit.minX - region.minX * scale,
                                                   y: fit.minY - region.minY * scale))
            canvas = positioned.composited(over: canvas)
        }
        if let graphic {
            canvas = graphic.composited(over: canvas)
            if let model, let motion = sample?.gravityMotion, let dot = gravityMarker {
                let panel = TelemetryPanel.gravity.rect(for: model.layout.config(.gravity).frame, in: bounds.size)
                if panel.width > 6 {
                    let point = motion.position(at: ProcessInfo.processInfo.systemUptime)
                    let rect = GravityDialReading.markerRect(at: point, in: panel)
                    let marker = dot.transformed(by: CGAffineTransform(scaleX: rect.width / dot.extent.width,
                                                                      y: rect.height / dot.extent.height))
                        .transformed(by: CGAffineTransform(translationX: bounds.minX + rect.minX, y: bounds.maxY - rect.maxY))
                    canvas = marker.composited(over: canvas)
                }
            }
        }
        let presentation: DashboardPresentation = graphic == nil ? .off : (sample?.presentation ?? .off)
        let picture: CGRect? = graphic == nil || presentation == .panels ? fit : visibleMap?.picture
        return Scene(image: canvas.cropped(to: bounds), hasMapWindow: visibleMap != nil,
                     presentation: presentation, picture: picture)
    }

    private static let gravityMarker = TelemetryPanelRenderer.gravityMarkerImage.map { CIImage(cgImage: $0) }

    private func graphic(for model: LargeReadout, bounds: CGRect, mapPicture: CGRect?, epoch: UInt64) -> CIImage? {
        // One bitmap, capped at 2M pixels. Draw into a private graphics context on the output queue.
        let scale = min(1, sqrt(2_000_000 / (bounds.width * bounds.height)))
        let size = CGSize(width: max(8, (bounds.width * scale).rounded(.down)),
                          height: max(8, (bounds.height * scale).rounded(.down)))
        // Align the feather to the actual fitted image, not to the nominal viewport/letterbox.
        let mapInBitmap = mapPicture.map { picture -> CGRect in
            let x = size.width / bounds.width, y = size.height / bounds.height
            return CGRect(x: (picture.minX - bounds.minX) * x, y: (bounds.maxY - picture.maxY) * y,
                          width: picture.width * x, height: picture.height * y)
        }
        let key = BitmapKey(size: size, mapPicture: mapInBitmap, signature: model.signature)
        let image: CIImage
        if let cached = lock.withLock({ bitmap?.key == key ? bitmap?.image : nil }) {
            image = cached
        } else {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.preferredRange = .standard
            if case .dashboard = model.signature { format.opaque = mapInBitmap == nil }
            else { format.opaque = false }
            let rendered = UIGraphicsImageRenderer(size: size, format: format).image { output in
                let canvas = CGRect(origin: .zero, size: size)
                switch model.signature {
                case .dashboard(let readout):
                    DashboardSkinRenderer.draw(readout, in: canvas, context: output.cgContext, mapPicture: mapInBitmap)
                case .panels:
                    // Match both the dial and separate dot to the final pixel canvas, even if the bitmap is capped.
                    output.cgContext.scaleBy(x: size.width / bounds.width, y: size.height / bounds.height)
                    for panel in TelemetryPanel.renderingOrder {
                        let config = model.layout.config(panel)
                        guard config.visible else { continue }
                        TelemetryPanelRenderer.draw(panel: panel, config: config, readout: model.readout,
                                                    in: panel.rect(for: config.frame, in: bounds.size),
                                                    context: output.cgContext, gravity: model.gravity)
                    }
                }
            }
            guard let cgImage = rendered.cgImage else { return nil }
            image = CIImage(cgImage: cgImage)
            lock.withLock {
                if refresh.active, refresh.epoch == epoch, latest?.model?.signature == key.signature { bitmap = (key, image) }
            }
        }
        return image.transformed(by: CGAffineTransform(scaleX: bounds.width / size.width, y: bounds.height / size.height))
            .transformed(by: CGAffineTransform(translationX: bounds.minX, y: bounds.minY))
    }
}
