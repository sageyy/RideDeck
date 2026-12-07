import CoreLocation
import Foundation

@main
struct HomeWeatherSmoke {
    @MainActor
    static func main() throws {
        let decoder = JSONDecoder()
        let daytime = try decoder.decode(CurrentRideWeather.self, from: Data(
            #"{"temperature_2m":26.4,"weather_code":0,"is_day":1}"#.utf8
        ))
        precondition(daytime.temperature == 26.4 && daytime.presentation.symbol == "sun.max.fill")
        let nighttime = try decoder.decode(CurrentRideWeather.self, from: Data(
            #"{"temperature_2m":-2.1,"weather_code":0,"is_day":0}"#.utf8
        ))
        precondition(nighttime.temperature < 0 && nighttime.presentation.symbol == "moon.stars.fill")
        let rain = try decoder.decode(CurrentRideWeather.self, from: Data(
            #"{"temperature_2m":18,"weather_code":63,"is_day":1}"#.utf8
        ))
        precondition(rain.presentation.text == "下雨")

        let suite = "ridedeck-weather-smoke-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let now = Date()
        let position = CLLocation(latitude: 30.2, longitude: 120.1)
        let away = CLLocation(latitude: 31.2, longitude: 121.1)
        let fix = CLLocation(coordinate: position.coordinate, altitude: 0, horizontalAccuracy: 500,
                             verticalAccuracy: -1, timestamp: now)
        let cache = HomeWeatherCache(weather: rain, obtained: now.addingTimeInterval(-60),
                                     latitude: position.coordinate.latitude, longitude: position.coordinate.longitude)
        precondition(cache.age(near: fix, now: now) == 60)
        precondition(cache.age(near: away, now: now) == nil, "换城市不能显示旧天气")
        precondition(cache.age(near: position, now: now.addingTimeInterval(3600)) == nil)
        defaults.set(try JSONEncoder().encode(cache), forKey: HomeWeatherCache.key)
        var dashboard = DashboardWeatherCacheReader()
        precondition(dashboard.read(near: nil, now: now, defaults: defaults) == nil)
        precondition(dashboard.read(near: fix, now: now, defaults: defaults) == rain)
        precondition(dashboard.read(near: away, now: now, defaults: defaults) == nil)
        precondition(dashboard.read(near: fix, now: now.addingTimeInterval(3600), defaults: defaults) == nil)
        let service = HomeWeatherService(defaults: defaults)
        service.update(location: nil, denied: false, now: now)
        precondition(service.state == .locating, "还未确认地区时不展示缓存")
        service.update(location: fix, denied: false, now: now)
        precondition(service.state == .current(rain, cached: false), "重启后应立即显示同地区的近期天气")
        service.update(location: fix, denied: false, now: now.addingTimeInterval(900))
        precondition(service.state == .current(rain, cached: true), "后台刷新时仍可显示缓存")
        service.suspend()
        precondition(defaults.data(forKey: HomeWeatherCache.key) != nil, "隐藏天气时保留缓存")
        let awayFix = CLLocation(coordinate: away.coordinate, altitude: 0, horizontalAccuracy: 500,
                                 verticalAccuracy: -1, timestamp: now)
        service.update(location: awayFix, denied: false, now: now)
        precondition(service.state == .loading)
        service.suspend()
        precondition(service.state == .locating, "关闭时取消进行中的请求，不保留加载状态")
        service.update(location: fix, denied: false, now: now)
        precondition(service.state == .current(rain, cached: false), "重新开启后仍能读取此前的缓存")
        service.update(location: fix, denied: true, now: now)
        precondition(service.state == .denied && defaults.data(forKey: HomeWeatherCache.key) == nil)
        precondition(dashboard.read(near: fix, now: now, defaults: defaults) == nil, "清除缓存后仪表不能继续显示")
        print("首页天气解析、区域缓存、关闭天气与定位权限测试通过")
    }
}
