import Foundation
import MapKit
import Observation
import PofudukCore

/// Prototype: asks Apple Maps for the drive time to a few nearby and farther places three ways (no departure
/// date, departure at 03:00 the next night, and now with toll roads avoided) so a phone test shows whether
/// the times carry live traffic, whether the night-time one can stand in for "no traffic", and how much the
/// fastest route depends on toll roads.
/// Not annotated `@MainActor` as a whole so a view can create it as `@State`; `run` hops to the main actor.
@Observable
final class TrafficPrototypeViewModel {
    struct Row: Identifiable {
        let destination: NearbyDestination
        var now: TrafficETAService.Estimate?
        var night: TrafficETAService.Estimate?
        /// Now, with toll roads avoided.
        var nowNoToll: TrafficETAService.Estimate?
        var error: String?

        var id: String { destination.id }

        /// The drive without a departure date, compared with the night-time one.
        var reading: TrafficReading? {
            guard let now else { return nil }
            return TrafficReading(nowSeconds: now.seconds, baselineSeconds: night?.seconds,
                                  distanceKm: now.distanceMeters / 1000)
        }
    }

    private(set) var rows: [Row] = []
    private(set) var isRunning = false
    private(set) var origin: Place?
    private(set) var measuredAt: Date?
    private(set) var nightDeparture: Date?
    private(set) var note: String?

    private let service = TrafficETAService()

    @MainActor
    func run(from place: Place) async {
        guard !isRunning else { return }
        isRunning = true
        defer { isRunning = false }

        let start = Date()
        let night = TrafficTiming.nextNight(after: start, timeZone: place.timeZone)
        origin = place
        measuredAt = start
        nightDeparture = night
        note = nil
        // The GPS point can be several km from the district's centre, so the own district is left out by name.
        let ownNames = [place.district, place.name, place.province].compactMap { $0 }
        rows = NearbyDestinations.pick(from: place.coordinate, excluding: ownNames).map { Row(destination: $0) }

        for index in rows.indices {
            let target = rows[index].destination.coordinate
            do {
                rows[index].now = try await service.estimate(from: place.coordinate, to: target, departure: nil)
                rows[index].night = try await service.estimate(from: place.coordinate, to: target, departure: night)
                rows[index].nowNoToll = try await service.estimate(from: place.coordinate, to: target, departure: nil,
                                                                   avoidingTolls: true)
            } catch {
                rows[index].error = Self.describe(error)
                if (error as? MKError)?.code == .loadingThrottled {
                    note = "Apple Haritalar istekleri sınırladı; birkaç dakika sonra tekrar dene."
                    break
                }
            }
            try? await Task.sleep(nanoseconds: 300_000_000)
        }
        if rows.isEmpty { note = "Bu konumun çevresinde gösterilecek yer bulunamadı." }
    }

    /// Plain text of the whole measurement, to paste into a message.
    func reportText() -> String {
        var lines = ["Pofuduk trafik denemesi"]
        if let origin {
            lines.append("Başlangıç: \(origin.displayName) (\(String(format: "%.3f, %.3f", origin.coordinate.latitude, origin.coordinate.longitude)))")
        }
        if let measuredAt { lines.append("Ölçüm: \(measuredAt.formatted(date: .abbreviated, time: .shortened))") }
        if let nightDeparture { lines.append("Gece kalkışı: \(nightDeparture.formatted(date: .abbreviated, time: .shortened))") }
        for row in rows {
            lines.append("")
            lines.append("\(row.destination.name) (\(row.destination.isFar ? "uzak" : "yakın"), düz \(Int(row.destination.straightLineKm.rounded())) km)")
            lines.append("  tarihsiz: \(row.now.durationText) · gece: \(row.night.durationText) · ücretli yol yok: \(row.nowNoToll.durationAndDistanceText)")
            if let reading = row.reading {
                var detail = "  yol \(Int(reading.distanceKm.rounded())) km · ort. \(Int(reading.averageSpeedKmh.rounded())) km/sa"
                if let level = reading.level, let delay = reading.delaySeconds {
                    detail += " · gecesine göre \(level.turkishName) (+\(TrafficDurationFormatter.format(seconds: delay)))"
                }
                lines.append(detail)
            }
            if let error = row.error { lines.append("  hata: \(error)") }
        }
        return lines.joined(separator: "\n")
    }

    private static func describe(_ error: Error) -> String {
        if let mapError = error as? MKError {
            switch mapError.code {
            case .loadingThrottled: return "Apple Haritalar isteği sınırladı"
            case .directionsNotFound: return "Rota bulunamadı"
            case .serverFailure: return "Apple Haritalar sunucusu hata verdi"
            default: break
            }
        }
        return error.localizedDescription
    }
}
