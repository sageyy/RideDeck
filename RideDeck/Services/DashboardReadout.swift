import CoreGraphics
import Foundation

struct DashboardMetric: Equatable {
    let label: String
    let value: String
    let level: Double?

    var browserValue: [String: String] { ["label": label, "value": value] }
}

/// Fully formatted once per display snapshot and shared by the bitmap and browser renderers.
struct DashboardReadout: Equatable {
    let skin: DashboardSkin
    let mapFraming: DashboardMapFraming
    let sidebarOnRight: Bool
    let speedText: String
    let speedUnit: String
    let speedRatio: Double
    let speedBarDanger: Bool
    let speedTicks: [String]
    let secondary: DashboardMetric?
    let footer: [DashboardMetric?]

    init(configuration: DashboardSkinConfiguration, telemetry: TelemetryReadout,
         altitude: Double?, weather: CurrentRideWeather?, timeText: String?, sidebarOnRight: Bool = false) {
        func level(_ value: Double, scale: Double) -> Double? {
            guard value.isFinite, scale.isFinite, scale > 0 else { return nil }
            return (min(1, abs(value / scale)) * 1000).rounded() / 1000
        }
        func metric(_ field: DashboardField) -> DashboardMetric? {
            let text: String
            let progress: Double?
            switch field {
            case .lean:
                text = telemetry.signedLeanText; progress = level(telemetry.lean, scale: telemetry.thresholds.leanScale)
            case .altitude:
                if let altitude, altitude.isFinite {
                    text = telemetry.units == .metric ? String(format: "%.0f m", altitude)
                                                     : String(format: "%.0f ft", altitude / 0.3048)
                } else { text = "—" }
                progress = nil
            case .gForce:
                text = telemetry.gForce.isFinite ? String(format: "%.2f g", telemetry.gForce) : "—"
                progress = level(telemetry.gForce, scale: telemetry.thresholds.gFullScale)
            case .lateralG:
                text = telemetry.lateralText
                progress = telemetry.lateralG.flatMap { level($0, scale: telemetry.thresholds.gFullScale) }
            case .longitudinalG:
                text = telemetry.longitudinalText
                progress = telemetry.longitudinalG.flatMap { level($0, scale: telemetry.thresholds.gFullScale) }
            case .weather:
                if let weather, weather.temperature.isFinite {
                    let temperature = telemetry.units == .metric ? String(format: "%.0f°C", weather.temperature)
                        : String(format: "%.0f°F", weather.temperature * 9 / 5 + 32)
                    text = "\(CWL(weather.presentation.text)) \(temperature)"
                } else { text = "—" }
                progress = nil
            case .battery:
                text = telemetry.soc.map { "\($0)%" } ?? "—"
                progress = telemetry.soc.map { _ in telemetry.socRatio }
            case .peakSpeed:
                text = "\(telemetry.peakText) \(telemetry.speedUnit)"
                progress = level(telemetry.peakSpeed, scale: telemetry.thresholds.speedFullScale)
            case .time:
                text = timeText ?? "—"
                progress = nil
            case .hidden:
                return nil
            }
            return DashboardMetric(label: field.title, value: text, level: progress)
        }

        skin = configuration.skin
        mapFraming = configuration.mapFraming
        self.sidebarOnRight = sidebarOnRight
        speedText = telemetry.speedText
        speedUnit = telemetry.speedUnit
        speedRatio = level(telemetry.speed, scale: telemetry.thresholds.speedFullScale) ?? 0
        speedBarDanger = telemetry.speedBarDanger
        speedTicks = configuration.skin == .navigation ? (0...4).map {
            telemetry.units.formattedSpeed(telemetry.thresholds.speedFullScale * Double($0) / 4, digits: 0)
        } : []
        secondary = metric(configuration[.secondary])
        footer = DashboardSlot.footer.map { metric(configuration[$0]) }
    }

    var browserMessage: [String: Any] {
        var message: [String: Any] = [
            "type": "dashboard", "skin": skin.rawValue,
            "speed": speedText, "unit": speedUnit, "ratio": speedRatio, "danger": speedBarDanger,
            "stats": footer.map { metric -> Any in
                if let metric { return metric.browserValue }
                return NSNull()
            },
        ]
        message["secondary"] = secondary?.browserValue
        if skin == .navigation {
            func coordinates(_ rect: CGRect) -> [Double] { [rect.minX, rect.minY, rect.width, rect.height].map { Double($0) } }
            message["map"] = ["wide": coordinates(DashboardMapLayout.wide),
                              "compact": coordinates(DashboardMapLayout.compact),
                              "wideWing": coordinates(DashboardMapLayout.wideWing),
                              "compactWing": coordinates(DashboardMapLayout.compactWing),
                              "railReach": Double(DashboardMapLayout.railReach),
                              "minAspect": DashboardMapLayout.minimumWideAspect,
                              "sidebarPercent": mapFraming.sidebarPercent, "sidebarOnRight": sidebarOnRight,
                              "sideCover": Double(DashboardMapLayout.sideCover),
                              "sideFeather": Double(DashboardMapLayout.sideFeather),
                              "verticalFeather": Double(DashboardMapLayout.verticalFeather)] as [String: Any]
            message["ticks"] = speedTicks
            message["secondaryLevel"] = secondary?.level
        }
        return message
    }
}
