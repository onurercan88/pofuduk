import Foundation
import PofudukCore

// Run by .github/workflows/long-range-data.yml: downloads the newest complete GEFS run for Turkey and writes
// one file per grid cell. Writes nothing when the published run is already the newest one.
// Usage: PofudukForecastJob --out <dir> [--published <base URL>] [--hours 384] [--rpm 60]

func status(_ message: String) {
    // stderr isn't buffered, so progress shows up in the Actions log while the job runs.
    FileHandle.standardError.write(Data((message + "\n").utf8))
}

var arguments = Array(CommandLine.arguments.dropFirst())
var output: String?
var published: URL?
var hours = GEFS.maxHorizonHours
var requestsPerMinute = 60

while !arguments.isEmpty {
    let name = arguments.removeFirst()
    guard !arguments.isEmpty else { status("missing value for \(name)"); exit(64) }
    let value = arguments.removeFirst()
    switch name {
    case "--out": output = value
    case "--published": published = URL(string: value)
    case "--hours": hours = min(GEFS.maxHorizonHours, max(GEFS.stepHours, Int(value) ?? hours))
    // The upper bound keeps a typo from hammering NOAA.
    case "--rpm": requestsPerMinute = min(100, max(1, Int(value) ?? requestsPerMinute))
    default: status("unknown option \(name)"); exit(64)
    }
}
guard let output else { status("usage: PofudukForecastJob --out <dir> [--published <url>] [--hours 384] [--rpm 60]"); exit(64) }

let http = URLSessionHTTPClient(timeout: 30)
let provider = GFSEnsembleProvider(http: http, requestsPerMinute: requestsPerMinute, progress: { done, total in
    if done % 200 == 0 || done == total { status("downloaded \(done)/\(total)") }
})

do {
    let selection = try await provider.latestRun(horizonHours: hours, now: Date())
    status("newest complete run: \(selection.run.identifier)")
    if let published {
        let current = try? await PublishedEnsembleProvider(http: http, baseURL: published).manifest()
        guard PublishedForecast.isNewer(selection, horizonHours: hours, than: current) else {
            status("run \(current?.run ?? "-") is already published; nothing to do")
            exit(0)
        }
    }
    let forecasts = try await provider.forecasts(for: .turkey, selection: selection, horizonHours: hours, now: Date())
    let failed = forecasts.first?.failedRequests ?? 0
    guard PublishedForecast.isPublishable(failedRequests: failed, horizonHours: hours) else {
        status("\(failed) downloads failed; not publishing")
        exit(4)
    }
    if forecasts.contains(where: { $0.modelElevation == nil }) {
        status("::warning::model surface height unavailable; temperatures of this run cannot be corrected")
    }
    let manifest = try PublishedForecast.write(forecasts, region: .turkey, publishedAt: Date(),
                                               to: URL(fileURLWithPath: output, isDirectory: true))
    status("wrote \(manifest.cells) cells for run \(manifest.run), \(failed) failed downloads")
    exit(0)
} catch {
    status("failed: \(error)")
    exit(1)
}
