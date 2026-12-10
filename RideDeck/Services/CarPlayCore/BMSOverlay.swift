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

    var speedGauge: SpeedDisplayGauge? {
        switch signature {
        case .dashboard(let model): return model.speedGauge
        case .panels:
            let config = layout.config(.speed)
            guard config.visible, config.shows(.speedCurrent) else { return nil }
            return SpeedDisplayGauge(units: readout.units, maximumKPH: max(1, readout.thresholds.speedFullScale))
        }
    }

    func browserMessage(speedMode: SpeedDisplayMode, responsive: DashboardSpeedArtwork?, epoch: UInt64) -> [String: Any] {
        var message: [String: Any]
        switch signature {
        case .dashboard(let model): message = model.browserMessage
        case .panels: message = ["type": "readout", "panels": readout.browserPanels(layout: layout, gravity: gravity)]
        }
        if let responsive, let speedGauge {
            let fields = speedGauge.displayFields(for: responsive)
            if var panels = message["panels"] as? [[String: Any]],
               let index = panels.firstIndex(where: { $0["kind"] as? String == TelemetryPanel.speed.rawValue }) {
                panels[index]["speed"] = fields.text
                panels[index]["ratio"] = fields.ratio
                message["panels"] = panels
            } else {
                message["speed"] = fields.text
                message["ratio"] = fields.ratio
            }
            message["speedEpoch"] = speedGauge.browserSpeedEpoch(epoch)
            message["speedMotion"] = ["instant": true]
        } else if speedMode != .direct, let speedGauge {
            message["speedMotion"] = speedGauge.browserSpecification(kph: readout.speed, mode: speedMode)
        }
        return message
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
        let speedMotion: SpeedDisplayMotion?
        let speedMode: SpeedDisplayMode
        let usesResponsiveSpeed: Bool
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
    private struct SpeedPatchKey: Equatable {
        let base: BitmapKey
        let speed: DashboardSpeedArtwork
    }

    let vehicleID: UUID
    private let sidebarOnRight: Bool
    private let speedSession: DashboardSessionSpeed // Main-queue use only, survives receiver replacement.
    private let lock = NSLock()
    private var refresh = DashboardRefreshGate()
    private var speedMode: SpeedDisplayMode
    private var highSensitivitySpeed: Bool
    private var latest: Snapshot?
    private var bitmap: (key: BitmapKey, image: CIImage)?
    private var speedPatch: (key: SpeedPatchKey, image: CIImage)?
    private var responsiveReading: DashboardSpeedReading?
    private var browserSpeedObserver: ((UInt64) -> Void)?
    private var pendingBrowserSpeedEpoch: UInt64?
    // The sampler is only created, renewed and stopped on the main queue.
    private var speedSampler: DashboardSpeedSampler?
    // Accessed only while taking a snapshot on the main queue. No weather task is started.
    private var weatherCache = DashboardWeatherCacheReader()
    private var clock = DashboardClock()

    init(vehicleID: UUID, presentation: DashboardPresentation, sidebarOnRight: Bool, speedMode: SpeedDisplayMode,
         highSensitivitySpeed: Bool, speedSession: DashboardSessionSpeed) {
        self.vehicleID = vehicleID
        self.speedSession = speedSession
        self.sidebarOnRight = sidebarOnRight
        self.speedMode = speedMode
        self.highSensitivitySpeed = highSensitivitySpeed
        refresh.select(presentation)
    }

    var browserReadoutInterval: TimeInterval? { lock.withLock { refresh.active ? speedMode.readoutInterval : nil } }
    var isEnabled: Bool { lock.withLock { refresh.active } }

    // Called from the main queue; no telemetry work until an output requests its next frame.
    @discardableResult
    func select(_ presentation: DashboardPresentation, speedMode: SpeedDisplayMode? = nil,
                highSensitivitySpeed: Bool? = nil) -> Bool {
        let change: (changed: Bool, releaseSpeed: Bool) = lock.withLock {
            let mode = speedMode ?? self.speedMode
            let high = highSensitivitySpeed ?? self.highSensitivitySpeed
            let changesSpeed = mode != self.speedMode || high != self.highSensitivitySpeed
            guard refresh.select(presentation, refreshSamePresentation: changesSpeed) else { return (false, false) }
            self.speedMode = mode
            self.highSensitivitySpeed = high
            speedPatch = nil
            pendingBrowserSpeedEpoch = nil
            if !high || !presentation.isEnabled { responsiveReading = nil }
            // A skin-to-skin switch may show the last valid frame until the first new sample.
            // Turning everything off releases the sample and bitmap immediately.
            if !presentation.isEnabled {
                latest = nil
                bitmap = nil
            }
            return (true, !high || !presentation.isEnabled)
        }
        if change.releaseSpeed { releaseSpeedSampler() }
        return change.changed
    }

    func cachedBrowserSnapshot() -> Snapshot? {
        lock.withLock {
            guard let latest, refresh.active, latest.epoch == refresh.epoch,
                  ProcessInfo.processInfo.systemUptime - latest.time < SpeedDisplayMotion.lifetime else { return nil }
            return latest
        }
    }

    func isCurrent(_ sample: Snapshot) -> Bool {
        lock.withLock { refresh.active && refresh.epoch == sample.epoch }
    }

    func browserMessage(for sample: Snapshot) -> [String: Any] {
        let speed = sample.usesResponsiveSpeed ? responsiveArtwork(epoch: sample.epoch) : nil
        return sample.model?.browserMessage(speedMode: sample.speedMode, responsive: speed, epoch: sample.epoch)
            ?? LargeReadout.emptyMessage
    }

    /// Browser output has its own visible-viewer lifecycle. Register on the server queue.
    func setBrowserSpeedObserver(_ observer: ((UInt64) -> Void)?) {
        let release = lock.withLock {
            browserSpeedObserver = observer
            if observer == nil { pendingBrowserSpeedEpoch = nil }
            return observer == nil && highSensitivitySpeed
        }
        if release {
            DispatchQueue.main.async { [weak self] in
                guard let self, self.lock.withLock({ self.browserSpeedObserver == nil }) else { return }
                self.releaseSpeedSampler()
            }
        }
    }

    /// At most one speed-only delivery is queued per overlay epoch; a slow browser never replays old readings.
    func takeBrowserSpeedMessage(epoch: UInt64) -> [String: Any]? {
        let current: (SpeedDisplayGauge, DashboardSpeedArtwork)? = lock.withLock {
            guard pendingBrowserSpeedEpoch == epoch else { return nil }
            pendingBrowserSpeedEpoch = nil
            guard refresh.active, refresh.epoch == epoch, highSensitivitySpeed,
                  browserSpeedObserver != nil, let latest, latest.epoch == epoch, latest.usesResponsiveSpeed,
                  let gauge = latest.model?.speedGauge else { return nil }
            let artwork = responsiveReading?.artwork(at: ProcessInfo.processInfo.systemUptime) ?? .unavailable
            return (gauge, artwork)
        }
        guard let (gauge, artwork) = current else { return nil }
        let fields = gauge.displayFields(for: artwork)
        return ["type": "readoutSpeed", "speedEpoch": gauge.browserSpeedEpoch(epoch),
                "speed": fields.text, "ratio": fields.ratio]
    }

    private func responsiveArtwork(epoch: UInt64) -> DashboardSpeedArtwork? {
        lock.withLock {
            guard refresh.active, refresh.epoch == epoch, highSensitivitySpeed else { return nil }
            return responsiveReading?.artwork(at: ProcessInfo.processInfo.systemUptime) ?? .unavailable
        }
    }

    /// The diagnostics report the current target, not the animation between display frames.
    func currentSpeedForDiagnostics(fallback: Double, at uptime: TimeInterval) -> Double? {
        lock.withLock {
            guard refresh.active, highSensitivitySpeed, let latest, latest.epoch == refresh.epoch,
                  latest.usesResponsiveSpeed else { return fallback }
            return responsiveReading?.artwork(at: uptime).kph
        }
    }

    private func publishResponsiveSpeed(_ reading: DashboardSpeedReading?) {
        let now = ProcessInfo.processInfo.systemUptime
        let delivery: (((UInt64) -> Void), UInt64)? = lock.withLock {
            guard refresh.active, highSensitivitySpeed else { return nil }
            let previous = responsiveReading?.artwork(at: now) ?? .unavailable
            responsiveReading = reading
            let next = reading?.artwork(at: now) ?? .unavailable
            guard previous != next, pendingBrowserSpeedEpoch == nil, let observer = browserSpeedObserver else { return nil }
            pendingBrowserSpeedEpoch = refresh.epoch
            return (observer, refresh.epoch)
        }
        if let (observer, epoch) = delivery { observer(epoch) }
    }

    private func renewSpeedDemand(for sample: Snapshot, browser: Bool) {
        guard sample.usesResponsiveSpeed, !browser || lock.withLock({ browserSpeedObserver != nil }) else {
            releaseSpeedSampler()
            return
        }
        if speedSampler == nil {
            speedSampler = DashboardSpeedSampler { [weak self] reading, location in
                guard let self else { return }
                self.publishResponsiveSpeed(reading)
                if let reading, let location {
                    self.speedSession.observe(rawSpeed: location.speed * 3.6, currentSpeed: reading.kph,
                                              sampledAt: location.timestamp, receivedAt: Date(),
                                              uptime: ProcessInfo.processInfo.systemUptime, source: reading.source.rawValue)
                }
            }
        }
        speedSampler?.renewDemand()
    }

    private func releaseSpeedSampler() {
        guard let sampler = speedSampler else { return }
        sampler.stop()
        speedSampler = nil
    }

    /// The browser's visible-viewer timer owns the cadence; push the fresh snapshot, not
    /// the previous timer tick's data. The gate still limits requests in flight to one.
    func requestBrowserSnapshot(_ deliver: @escaping (Snapshot) -> Void) {
        _ = poll(onFresh: deliver)
    }

    func snapshot() -> Snapshot? { poll() }

    private func poll(onFresh: ((Snapshot) -> Void)? = nil) -> Snapshot? {
        let now = ProcessInfo.processInfo.systemUptime
        let result = lock.withLock {
            let sample = latest.flatMap { now - $0.time < SpeedDisplayMotion.lifetime ? $0 : nil }
            if sample == nil { speedPatch = nil }
            let interval = onFresh == nil ? speedMode.readoutInterval : 0
            return (sample, refresh.request(at: now, interval: interval))
        }
        if let epoch = result.1 {
            DispatchQueue.main.async { [weak self] in
                guard let self, let presentation = self.lock.withLock({
                    self.refresh.active && self.refresh.epoch == epoch ? self.refresh.presentation : nil
                }) else { return }
                let model = self.collect(presentation)
                let sample: Snapshot? = self.lock.withLock {
                    guard self.refresh.complete(epoch) else { return nil }
                    let time = ProcessInfo.processInfo.systemUptime
                    let prior = self.latest.flatMap { time - $0.time < SpeedDisplayMotion.lifetime ? $0 : nil }
                    let gravity = (model?.gravity?.position).map { target in
                        GravityDialMotion(from: prior?.gravityMotion?.position(at: time) ?? target, target: target, start: time)
                    }
                    let useResponsive = self.highSensitivitySpeed && model?.speedGauge != nil
                    var motion: SpeedDisplayMotion?
                    if !useResponsive, onFresh == nil, let model, let gauge = model.speedGauge, self.speedMode != .direct {
                        let previous = prior?.epoch == epoch && prior?.model?.speedGauge == gauge ? prior?.speedMotion : nil
                        motion = SpeedDisplayMotion(target: model.readout.speed, at: time, mode: self.speedMode, previous: previous)
                    }
                    let sample = Snapshot(epoch: epoch, time: time, model: model, presentation: presentation,
                                          gravityMotion: gravity, speedMotion: motion, speedMode: self.speedMode,
                                          usesResponsiveSpeed: useResponsive)
                    self.latest = sample
                    if model == nil { self.bitmap = nil; self.speedPatch = nil }
                    return sample
                }
                if let sample {
                    self.renewSpeedDemand(for: sample, browser: onFresh != nil)
                    onFresh?(sample)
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
        let readout = Self.liveReadout(layout: layout, sessionMaxSpeed: speedSession.sessionMaxSpeed)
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
    static func liveReadout(layout: TelemetryLayout, sessionMaxSpeed: Double? = nil) -> TelemetryReadout {
        let snapshot = RideRecorder.shared.displaySnapshot
        let reading = CarPlayService.shared.bms.freshReading
        var thresholds = TelemetryThresholds.standard
        thresholds.leanScale = layout.leanScale
        thresholds.speedFullScale = layout.speedFullScaleKPH
        return TelemetryReadout(
            speed: max(0, snapshot.speed), peakSpeed: max(0, sessionMaxSpeed ?? snapshot.maxSpeed), lean: snapshot.lean,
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
        let graphic = model.flatMap { model in
            guard let overlay, let sample else { return nil as CIImage? }
            let speed: DashboardSpeedArtwork?
            if sample.usesResponsiveSpeed {
                speed = overlay.responsiveArtwork(epoch: sample.epoch)
            } else if let kph = sample.speedMotion?.intermediate(at: ProcessInfo.processInfo.systemUptime) {
                speed = .measured(kph)
            } else {
                speed = nil
            }
            return overlay.graphic(for: model, bounds: bounds, mapPicture: map?.picture, epoch: sample.epoch, displaySpeed: speed)
        }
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

    private func graphic(for model: LargeReadout, bounds: CGRect, mapPicture: CGRect?, epoch: UInt64,
                         displaySpeed: DashboardSpeedArtwork?) -> CIImage? {
        // One base bitmap, capped at 2M pixels, and at most one cropped animation frame.
        let scale = min(1, sqrt(2_000_000 / (bounds.width * bounds.height)))
        let size = CGSize(width: max(8, (bounds.width * scale).rounded(.down)),
                          height: max(8, (bounds.height * scale).rounded(.down)))
        let canvas = CGRect(origin: .zero, size: size)
        // Align the feather to the actual fitted image, not to the nominal viewport/letterbox.
        let mapInBitmap = mapPicture.map { picture -> CGRect in
            let x = size.width / bounds.width, y = size.height / bounds.height
            return CGRect(x: (picture.minX - bounds.minX) * x, y: (bounds.maxY - picture.maxY) * y,
                          width: picture.width * x, height: picture.height * y)
        }
        let key = BitmapKey(size: size, mapPicture: mapInBitmap, signature: model.signature)
        func render(_ region: CGRect, speed: DashboardSpeedArtwork?) -> CIImage? {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.preferredRange = .standard
            if case .dashboard = model.signature { format.opaque = mapInBitmap == nil }
            else { format.opaque = false }
            let rendered = UIGraphicsImageRenderer(size: region.size, format: format).image { output in
                let context = output.cgContext
                context.translateBy(x: -region.minX, y: -region.minY)
                switch model.signature {
                case .dashboard(let readout):
                    DashboardSkinRenderer.draw(speed.map(readout.displayingSpeed) ?? readout,
                                               in: canvas, context: context, mapPicture: mapInBitmap)
                case .panels:
                    context.scaleBy(x: size.width / bounds.width, y: size.height / bounds.height)
                    for panel in TelemetryPanel.renderingOrder {
                        let config = model.layout.config(panel)
                        guard config.visible else { continue }
                        TelemetryPanelRenderer.draw(panel: panel, config: config, readout: model.readout,
                                                    in: panel.rect(for: config.frame, in: bounds.size),
                                                    context: context, gravity: model.gravity, displaySpeed: speed)
                    }
                }
            }
            return rendered.cgImage.map { CIImage(cgImage: $0) }
        }

        let base: CIImage
        if let cached = lock.withLock({ bitmap?.key == key ? bitmap?.image : nil }) {
            base = cached
        } else {
            guard let rendered = render(canvas, speed: nil) else { return nil }
            base = rendered
            lock.withLock {
                if refresh.active, refresh.epoch == epoch, latest?.model?.signature == key.signature {
                    bitmap = (key, base); speedPatch = nil
                }
            }
        }

        let image: CIImage
        if let displaySpeed, isEpochActive(epoch) {
            let patchKey = SpeedPatchKey(base: key, speed: displaySpeed)
            if let cached = lock.withLock({ speedPatch?.key == patchKey ? speedPatch?.image : nil }) {
                image = cached
            } else {
                let speedRegion: CGRect
                switch model.signature {
                case .dashboard(let readout): speedRegion = DashboardSkinRenderer.speedRegion(of: readout, in: canvas)
                case .panels: speedRegion = TelemetryPanel.speed.rect(for: model.layout.config(.speed).frame, in: size)
                }
                let patch = speedRegion.integral.intersection(canvas)
                if !patch.isEmpty, let tile = render(patch, speed: displaySpeed) {
                    // Replace, rather than layer over, the old digits and fill; panel backgrounds
                    // and a map feather can be translucent. Rectangles are aligned to bitmap pixels.
                    let placed = tile.transformed(by: CGAffineTransform(translationX: patch.minX, y: canvas.maxY - patch.maxY))
                    let mask = CIImage(color: .white).cropped(to: placed.extent)
                        .composited(over: CIImage(color: .black).cropped(to: canvas))
                    let composed = placed.applyingFilter("CIBlendWithMask", parameters: [
                        kCIInputBackgroundImageKey: base, kCIInputMaskImageKey: mask,
                    ]).cropped(to: canvas)
                    image = composed
                    lock.withLock {
                        if refresh.active, refresh.epoch == epoch, bitmap?.key == key { speedPatch = (patchKey, composed) }
                    }
                } else {
                    image = base
                }
            }
        } else {
            if displaySpeed == nil { lock.withLock { speedPatch = nil } }
            image = base
        }
        return image.transformed(by: CGAffineTransform(scaleX: bounds.width / size.width, y: bounds.height / size.height))
            .transformed(by: CGAffineTransform(translationX: bounds.minX, y: bounds.minY))
    }

    private func isEpochActive(_ epoch: UInt64) -> Bool {
        lock.withLock { refresh.active && refresh.epoch == epoch }
    }

}
