import CoreLocation
import UIKit

/// Main-queue confined. No extra manager, observers or timer are created in the default mode.
final class DashboardSpeedSampler: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private let onReading: (DashboardSpeedReading?, CLLocation?) -> Void
    private var filter = DashboardSpeedFilter()
    private var demand = DashboardSpeedDemand()
    private var idleCheck: Timer?
    private var observing = false
    private var running = false
    private var canUseRecordingFix = false
    private var reading: DashboardSpeedReading?
    private var loggedSource: DashboardSpeedSource?
    private var lastSourceLog: TimeInterval = 0

    init(onReading: @escaping (DashboardSpeedReading?, CLLocation?) -> Void) {
        self.onReading = onReading
        super.init()
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.distanceFilter = kCLDistanceFilterNone
        manager.activityType = .automotiveNavigation
        manager.pausesLocationUpdatesAutomatically = false
        manager.delegate = self
    }

    deinit { idleCheck?.invalidate() }

    func renewDemand() {
        demand.renew(at: ProcessInfo.processInfo.systemUptime)
        guard !observing else { return }
        observing = true
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(recordingFixChanged), name: .rideLocationChanged, object: nil)
        for name in [UIApplication.didBecomeActiveNotification, UIApplication.didEnterBackgroundNotification,
                     .rideDeckSettingsChanged] {
            center.addObserver(self, selector: #selector(reconcile), name: name, object: nil)
        }
        reconcile()
        scheduleIdleCheck(after: DashboardSpeedDemand.idleGrace)
    }

    func stop() {
        guard observing else { return }
        demand.release()
        idleCheck?.invalidate(); idleCheck = nil
        NotificationCenter.default.removeObserver(self)
        observing = false
        stopUpdates()
    }

    private func scheduleIdleCheck(after interval: TimeInterval) {
        let timer = Timer(timeInterval: interval, repeats: false) { [weak self] _ in
            guard let self, self.observing else { return }
            self.idleCheck = nil
            let remaining = self.demand.remaining(at: ProcessInfo.processInfo.systemUptime)
            if remaining > 0 { self.scheduleIdleCheck(after: remaining) }
            else { self.stop() }
        }
        timer.tolerance = 0.15
        idleCheck = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    @objc private func reconcile() {
        guard observing else { return }
        let authorization: DashboardSpeedSamplingAccess.Authorization
        switch manager.authorizationStatus {
        case .authorizedAlways: authorization = .always
        case .authorizedWhenInUse: authorization = .whenInUse
        default: authorization = .none
        }
        let allowsBackground = SettingsStore.shared.backgroundRecording
        let access = DashboardSpeedSamplingAccess.resolve(
            hasDemand: demand.remaining(at: ProcessInfo.processInfo.systemUptime) > 0,
            authorization: authorization, isBackground: UIApplication.shared.applicationState == .background,
            allowsBackground: allowsBackground, isRunning: running)
        switch access {
        case .stopped:
            stopUpdates()
        case .recordingOnly:
            // A background reconnect can read existing fixes, but not start a new When In Use session.
            guard !canUseRecordingFix else { return }
            canUseRecordingFix = true
            recordingFixChanged()
        case .dedicated:
            canUseRecordingFix = true
            if manager.allowsBackgroundLocationUpdates != allowsBackground {
                manager.allowsBackgroundLocationUpdates = allowsBackground
            }
            guard !running else { return }
            running = true
            manager.startUpdatingLocation()
            DiagnosticLogStore.shared.append("[车速] 模式=高灵敏；显示专用定位已启动")
            recordingFixChanged()
        }
    }

    private func stopUpdates() {
        guard running || canUseRecordingFix else { return }
        canUseRecordingFix = false
        if running {
            running = false
            manager.stopUpdatingLocation()
            DiagnosticLogStore.shared.append("[车速] 高灵敏显示定位已停止")
        }
        filter = DashboardSpeedFilter()
        reading = nil; loggedSource = nil
        onReading(nil, nil)
    }

    @objc private func recordingFixChanged() {
        if let location = LocationService.shared.lastLocation { accept(location, from: .recordingGPS) }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) { reconcile() }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        if let newest = locations.last { accept(newest, from: .responsiveGPS) }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        guard running else { return }
        if (error as? CLError)?.code == .denied {
            stopUpdates()
        } else {
            // Keep listening through temporary GPS loss; stale fixes will expire instead of showing zero.
            recordingFixChanged()
        }
    }

    private func accept(_ location: CLLocation, from source: DashboardSpeedSource) {
        let uptime = ProcessInfo.processInfo.systemUptime
        guard (source == .responsiveGPS ? running : canUseRecordingFix), demand.remaining(at: uptime) > 0 else { return }
        let fix = DashboardSpeedFix(source: source, timestamp: location.timestamp.timeIntervalSinceReferenceDate,
                                    kph: location.speed * 3.6, speedAccuracyKPH: location.speedAccuracy * 3.6,
                                    horizontalAccuracy: location.horizontalAccuracy,
                                    latitude: location.coordinate.latitude, longitude: location.coordinate.longitude)
        guard let latest = filter.accept(fix, now: Date().timeIntervalSinceReferenceDate, uptime: uptime) else { return }
        if loggedSource == nil || (loggedSource != latest.source && uptime - lastSourceLog >= 5) {
            loggedSource = latest.source; lastSourceLog = uptime
            DiagnosticLogStore.shared.append("[车速] 模式=高灵敏；来源=\(latest.source.rawValue)")
        }
        if latest.parked != (reading?.parked ?? false) {
            DiagnosticLogStore.shared.append(latest.parked ? "[车速] 已确认停车，速度归零" : "[车速] 已退出停车保持")
        }
        reading = latest
        onReading(latest, location)
    }
}
