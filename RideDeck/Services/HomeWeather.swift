import CoreLocation
import Foundation

struct CurrentRideWeather: Codable, Equatable {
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

/// 仅存最近一条天气和请求时的约略坐标，供同一地区下次打开首页直接显示。
struct HomeWeatherCache: Codable {
    static let key = "ridedeck.homeWeather.last.v1"
    static let freshFor: TimeInterval = 15 * 60
    static let expiresAfter: TimeInterval = 60 * 60
    static let areaRadius: CLLocationDistance = 15_000

    let weather: CurrentRideWeather
    let obtained: Date
    let latitude: Double
    let longitude: Double

    func age(near location: CLLocation, now: Date) -> TimeInterval? {
        let age = now.timeIntervalSince(obtained)
        guard (0..<Self.expiresAfter).contains(age),
              CLLocation(latitude: latitude, longitude: longitude).distance(from: location) < Self.areaRadius else { return nil }
        return age
    }
}

/// The instrument may read the existing home cache without enabling a location or HTTP task.
struct DashboardWeatherCacheReader {
    private var data: Data?
    private var entry: HomeWeatherCache?

    mutating func read(near location: CLLocation?, now: Date, defaults: UserDefaults = .standard) -> CurrentRideWeather? {
        guard let location, CLLocationCoordinate2DIsValid(location.coordinate),
              (0...10_000).contains(location.horizontalAccuracy),
              abs(now.timeIntervalSince(location.timestamp)) <= HomeWeatherCache.expiresAfter else { return nil }
        let stored = defaults.data(forKey: HomeWeatherCache.key)
        if stored != data {
            data = stored
            entry = stored.flatMap { try? JSONDecoder().decode(HomeWeatherCache.self, from: $0) }
        }
        guard let entry, entry.age(near: location, now: now) != nil else { return nil }
        return entry.weather
    }
}

@MainActor
final class HomeWeatherService {
    enum State: Equatable {
        case locating, denied, loading, unavailable
        case current(CurrentRideWeather, cached: Bool)
    }

    static let attributionURL = URL(string: "https://open-meteo.com/")!
    static let licenseURL = URL(string: "https://creativecommons.org/licenses/by/4.0/")!

    var onChange: ((State) -> Void)?
    private(set) var state: State = .locating {
        didSet { if oldValue != state { onChange?(state) } }
    }
    private let defaults: UserDefaults
    private var area: CLLocation?
    private var lastAttempt: Date?
    private var cache: HomeWeatherCache?
    private var requestID: UUID?
    private var task: Task<Void, Never>?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: HomeWeatherCache.key) {
            cache = try? JSONDecoder().decode(HomeWeatherCache.self, from: data)
        }
    }

    func update(location: CLLocation?, denied: Bool, now: Date = Date()) {
        if denied {
            resetRequest()
            if cache != nil {
                cache = nil
                defaults.removeObject(forKey: HomeWeatherCache.key)
            }
            state = .denied
            return
        }
        guard let location, CLLocationCoordinate2DIsValid(location.coordinate),
              (0...10_000).contains(location.horizontalAccuracy),
              abs(now.timeIntervalSince(location.timestamp)) <= 3600 else {
            resetRequest()
            state = .locating
            return
        }
        if area.map({ $0.distance(from: location) >= HomeWeatherCache.areaRadius }) ?? true {
            resetRequest()
            // 只请求约 0.1° 精度的天气，不发送街道地址、精准位置或骑行轨迹。
            let point = location.coordinate
            area = CLLocation(latitude: (point.latitude * 10).rounded() / 10,
                              longitude: (point.longitude * 10).rounded() / 10)
        }
        let matchingAge = cache?.age(near: location, now: now)
        if let cache, let matchingAge {
            state = .current(cache.weather, cached: matchingAge >= HomeWeatherCache.freshFor)
            if matchingAge < HomeWeatherCache.freshFor { return }
        } else if task != nil {
            state = .loading
        } else if lastAttempt != nil {
            state = .unavailable
        }
        guard task == nil, let area,
              lastAttempt.map({ abs(now.timeIntervalSince($0)) >= 30 }) ?? true else { return }
        lastAttempt = now
        let id = UUID()
        requestID = id
        if matchingAge == nil { state = .loading }
        let coordinate = area.coordinate
        task = Task { [weak self] in
            guard !Task.isCancelled else { return }
            let weather = try? await Self.fetch(at: coordinate)
            guard let self, self.requestID == id else { return }
            self.task = nil
            self.requestID = nil
            if let weather {
                let entry = HomeWeatherCache(weather: weather, obtained: Date(),
                                             latitude: coordinate.latitude, longitude: coordinate.longitude)
                self.cache = entry
                if let data = try? JSONEncoder().encode(entry) {
                    self.defaults.set(data, forKey: HomeWeatherCache.key)
                }
                self.state = .current(weather, cached: false)
            } else if self.state == .loading {
                self.state = .unavailable
            }
        }
    }

    /// 用户关闭天气时停止正在进行的请求；再次开启仍可使用有效的本地缓存。
    func suspend() {
        resetRequest()
        if state == .loading { state = .locating }
    }

    private func resetRequest() {
        task?.cancel()
        task = nil
        requestID = nil
        area = nil
        lastAttempt = nil
    }

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 5
        configuration.timeoutIntervalForResource = 7
        return URLSession(configuration: configuration)
    }()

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
        let (data, response) = try await session.data(from: url)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode(Response.self, from: data).current
    }
}
