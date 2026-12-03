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

        let service = HomeWeatherService()
        service.update(location: nil, denied: true)
        precondition(service.state == .denied)
        service.update(location: nil, denied: false)
        precondition(service.state == .locating)
        print("首页天气测试通过")
    }
}
