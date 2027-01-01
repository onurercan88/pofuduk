import Foundation
@testable import PofudukCore

/// Forecasts for the widget tests: the sample scenarios as if Apple Weather had sent them for a chosen place.
enum WidgetData {
    static func snapshot(_ scenario: MockWeatherData.Scenario, _ fetched: Date,
                         _ change: (inout WeatherSnapshot) -> Void = { _ in }) -> WeatherSnapshot {
        var s = MockWeatherData.snapshot(scenario, now: fetched)
        s.source = .appleWeather
        s.place.source = .manual
        change(&s)
        return s
    }

    static func forecast(_ scenario: MockWeatherData.Scenario, _ fetched: Date,
                         _ change: (inout WeatherSnapshot) -> Void = { _ in }) -> WidgetForecast {
        WidgetForecast(snapshot(scenario, fetched, change))!
    }

    static func content(_ scenario: MockWeatherData.Scenario, _ fetched: Date, at moment: Date? = nil,
                        _ change: (inout WeatherSnapshot) -> Void = { _ in }) -> WidgetContent {
        WidgetContent(forecast(scenario, fetched, change), at: moment ?? fetched)
    }
}
