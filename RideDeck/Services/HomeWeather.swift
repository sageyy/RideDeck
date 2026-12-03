import CoreLocation
import Foundation

struct CurrentRideWeather: Decodable, Equatable {
    let temperature: Double
    let code: Int
    let isDay: Int

    private enum CodingKeys: String, CodingKey {
        case temperature = "temperature_2m", code = "weather_code", isDay = "is_day"
    }

    /// Open-Meteo 使用 WMO 天气编码。
    var presentation: (text: String, symbol: String) {
        switch code {
        case 0: return ("晴", isDay == 1 ? "sun.max.fill" : "moon.stars.fill")
        case 1, 2: return ("多云", isDay == 1 ? "cloud.sun.fill" : "cloud.moon.fill")
        case 3: return ("阴", "cloud.fill")
        case 45, 48: return ("雾", "cloud.fog.fill")
        case 51, 53, 55: return ("毛毛雨", "cloud.drizzle.fill")
        case 56, 57, 66, 67: return ("冻雨", "cloud.sleet.fill")
        case 61, 63, 65: return ("下雨", "cloud.rain.fill")
        case 71, 73, 75, 77, 85, 86: return ("下雪", "cloud.snow.fill")
        case 80, 81, 82: return ("阵雨", "cloud.heavyrain.fill")
        case 95, 96, 99: return ("雷雨", "cloud.bolt.rain.fill")
        default: return ("天气", "cloud.fill")
        }
    }
}

@MainActor
final class HomeWeatherService {
    enum State: Equatable {
        case locating, denied, loading, unavailable, current(CurrentRideWeather)
    }

    static let attributionURL = URL(string: "https://open-meteo.com/")!

    var onChange: ((State) -> Void)?
    private(set) var state: State = .locating {
        didSet { if oldValue != state { onChange?(state) } }
    }
    private var area: CLLocation?
    private var lastAttempt: Date?
    private var cached: (weather: CurrentRideWeather, obtained: Date)?
    private var requestID: UUID?
    private var task: Task<Void, Never>?

    func update(location: CLLocation?, denied: Bool, now: Date = Date()) {
        guard !denied else { clear(); state = .denied; return }
        guard let location, CLLocationCoordinate2DIsValid(location.coordinate),
              (0...10_000).contains(location.horizontalAccuracy),
              abs(now.timeIntervalSince(location.timestamp)) <= 3600 else {
            clear()
            state = .locating
            return
        }
        if area.map({ $0.distance(from: location) >= 15_000 }) ?? true {
            clear()
            // 只请求约 0.1° 精度的天气，不发送街道地址、精准位置或骑行轨迹。
            let point = location.coordinate
            area = CLLocation(latitude: (point.latitude * 10).rounded() / 10,
                              longitude: (point.longitude * 10).rounded() / 10)
        }
        if let cached, abs(now.timeIntervalSince(cached.obtained)) < 3600 { state = .current(cached.weather) }
        else if cached != nil { cached = nil; state = .unavailable }

        let refreshInterval: TimeInterval = (cached == nil || state == .unavailable) ? 60 : 900
        guard task == nil, let area,
              lastAttempt.map({ abs(now.timeIntervalSince($0)) >= refreshInterval }) ?? true else { return }
        lastAttempt = now
        let id = UUID()
        requestID = id
        if cached == nil { state = .loading }
        let coordinate = area.coordinate
        task = Task { [weak self] in
            let weather = try? await Self.fetch(at: coordinate)
            guard let self, self.requestID == id else { return }
            self.task = nil
            self.requestID = nil
            if let weather {
                self.cached = (weather, Date())
                self.state = .current(weather)
            } else if self.cached == nil {
                self.state = .unavailable
            }
        }
    }

    private func clear() {
        task?.cancel()
        task = nil
        requestID = nil
        area = nil
        lastAttempt = nil
        cached = nil
    }

    private static func fetch(at point: CLLocationCoordinate2D) async throws -> CurrentRideWeather {
        struct Response: Decodable { let current: CurrentRideWeather }
        var endpoint = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        endpoint.queryItems = [
            URLQueryItem(name: "latitude", value: String(point.latitude)),
            URLQueryItem(name: "longitude", value: String(point.longitude)),
            URLQueryItem(name: "current", value: "temperature_2m,weather_code,is_day"),
            URLQueryItem(name: "temperature_unit", value: "celsius")
        ]
        guard let url = endpoint.url else { throw URLError(.badURL) }
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode(Response.self, from: data).current
    }
}
