import PofudukCore

/// The forecast stack of the iPhone app and the watch app, so both say the same thing for the same place:
/// Apple Weather (WeatherKit) first; WeatherAPI when a key is configured; Open-Meteo as last fallback.
/// A fallback forecast's "now" is cross-checked against Apple Weather so a missed shower doesn't show as cloudy.
enum LiveWeatherRepository {
    static func make(http: HTTPClient, cache: WeatherCacheStore, weatherAPI: WeatherProvider?) -> WeatherRepository {
        var providers: [WeatherProvider] = [AppleWeatherProvider()]
        if let weatherAPI { providers.append(weatherAPI) }
        providers.append(OpenMeteoProvider(http: http))
        let forecast = CachedWeatherRepository(engine: WeatherProviderFallbackEngine(providers: providers), cache: cache)
        let checked = CrossCheckedWeatherRepository(base: forecast, checker: AppleWeatherConditionsProvider())
        // An Apple forecast is checked the other way round: rain Open-Meteo sees but Apple misses is added.
        return PrecipitationSecondOpinionRepository(base: checked, second: OpenMeteoProvider(http: http))
    }
}
