import Foundation
import PofudukCore

// GFS Ensemble analysis. Without `published` it reads NOAA directly: the first run for a cycle downloads one
// small file per member and 6-hour step (31 × 64 for 16 days) at 60 requests/minute. With `published` it reads
// the precomputed files (two requests). Both are cached.

func runLongRange(_ place: Place, options: Options) async -> Int32 {
    let days = options.longRangeDays
    let published = options.longRangeSource
    let cache = FileManager.default.temporaryDirectory
        .appendingPathComponent(published == nil ? "pofuduk-longrange" : "pofuduk-longrange-published", isDirectory: true)
    let provider: EnsembleForecastProvider
    if let published {
        provider = PublishedEnsembleProvider(http: URLSessionHTTPClient(timeout: 30), baseURL: published)
        print("Yayınlanmış veri okunuyor…")
    } else {
        provider = GFSEnsembleProvider(http: URLSessionHTTPClient(timeout: 30), progress: { done, total in
            if done % 100 == 0 || done == total { print("  indirildi \(done)/\(total)") }
        })
        print("NOAA GEFS çalıştırması aranıyor ve indiriliyor (\(days) gün)…  Önbellek: \(cache.path)")
    }
    let repository = CachedEnsembleForecastRepository(provider: provider, directory: cache)
    let now = Date()
    do {
        let forecast = try await repository.ensembleForecast(for: place.coordinate, horizonHours: days * 24, now: now)
        let elevations = CachedElevationProvider(
            base: OpenMeteoElevationProvider(http: URLSessionHTTPClient(timeout: 10)), directory: cache)
        let elevation = try? await elevations.elevation(at: place.coordinate)
        let report = EnsembleAnalysisEngine().analyze(forecast, timeZone: place.timeZone, now: Date(),
                                                      placeElevation: elevation)
        for part in LongRangeWeatherSummaryEngine().summarize(report, placeName: place.name).sections {
            section(part.title)
            say(part.sentences, enabled: options.speak)
        }
        if options.technical {
            section("Teknik rapor")
            EnsembleReportFormatter().text(report, placeName: place.name).forEach { print($0) }
        }
        return 0
    } catch LongRangeError.noCompleteRun(let checked) {
        print("Tam bir model çalıştırması bulunamadı:")
        checked.forEach { print("  \($0.run.identifier): \($0.availableFiles)/\($0.expectedFiles) dosya") }
    } catch LongRangeError.outOfCoverage {
        print("Bu konum için yayınlanmış veri yok.")
    } catch LongRangeError.rateLimited {
        print("NOAA istek sınırı uygulandı; bir süre sonra tekrar deneyin.")
    } catch {
        print("Analiz üretilemedi: \(error)")
    }
    return 3
}
