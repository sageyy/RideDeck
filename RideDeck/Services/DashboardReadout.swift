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
    let showsMap: Bool
    let sidebarOnRight: Bool
    let speedText: String
    let speedUnit: String
    let speedRatio: Double
    let speedBarDanger: Bool
    let speedTicks: [String]
    let secondary: DashboardMetric?
    let secondaryTicks: [String]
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
        showsMap = configuration.showsMap
        self.sidebarOnRight = sidebarOnRight
        speedText = telemetry.speedText
        speedUnit = telemetry.speedUnit
        speedRatio = level(telemetry.speed, scale: telemetry.thresholds.speedFullScale) ?? 0
        speedBarDanger = telemetry.speedBarDanger
        let divisions = configuration.skin == .sport ? DashboardSportLayout.divisions : 4
        speedTicks = configuration.skin.supportsMapWindow ? (0...divisions).map {
            telemetry.units.formattedSpeed(telemetry.thresholds.speedFullScale * Double($0) / Double(divisions), digits: 0)
        } : []
        let secondaryField = configuration[.secondary]
        secondary = metric(secondaryField)
        secondaryTicks = configuration.skin == .sport ? Self.ticks(for: secondaryField, telemetry: telemetry) : []
        footer = DashboardSlot.footer.map { metric(configuration[$0]) }
    }

    private static func ticks(for field: DashboardField, telemetry: TelemetryReadout) -> [String] {
        let format: (Double) -> String
        switch field {
        case .lean:
            format = { String(format: "%.0f", telemetry.thresholds.leanScale * $0) }
        case .gForce, .lateralG, .longitudinalG:
            format = { String(format: "%.1f", telemetry.thresholds.gFullScale * $0) }
        case .battery:
            format = { String(format: "%.0f", 100 * $0) }
        case .peakSpeed:
            format = { telemetry.units.formattedSpeed(telemetry.thresholds.speedFullScale * $0, digits: 0) }
        case .altitude, .weather, .time, .hidden:
            return []
        }
        // Only the three major ticks on the secondary gauge carry numbers.
        let divisions = DashboardSportLayout.divisions
        return (0...divisions).map { $0.isMultiple(of: divisions / 2) ? format(Double($0) / Double(divisions)) : "" }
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
        if showsMap {
            let coordinates = DashboardSportLayout.coordinates
            let sport = skin == .sport
            message["map"] = ["wide": coordinates(sport ? DashboardSportLayout.wideCenter : DashboardMapLayout.wide),
                              "compact": coordinates(sport ? DashboardSportLayout.compactCenter : DashboardMapLayout.compact),
                              "wideWing": coordinates(DashboardMapLayout.wideWing),
                              "compactWing": coordinates(DashboardMapLayout.compactWing),
                              "railReach": Double(DashboardMapLayout.railReach),
                              "minAspect": DashboardMapLayout.minimumWideAspect,
                              "sidebarPercent": mapFraming.sidebarPercent, "sidebarOnRight": sidebarOnRight,
                              "sideCover": Double(DashboardMapLayout.sideCover),
                              "sideFeather": Double(DashboardMapLayout.sideFeather),
                              "verticalFeather": Double(DashboardMapLayout.verticalFeather)] as [String: Any]
        }
        if skin.supportsMapWindow {
            message["ticks"] = speedTicks
            message["secondaryLevel"] = secondary?.level
        }
        if skin == .sport {
            message["sport"] = DashboardSportLayout.browserSpec
            message["secondaryTicks"] = secondaryTicks
        }
        return message
    }
}
