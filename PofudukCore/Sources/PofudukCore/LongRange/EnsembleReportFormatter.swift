import Foundation

/// Plain Turkish technical text of an `EnsembleReport`, used to check the pipeline (console and tests).
/// The friendly narrative for users is a later stage. Nothing here adds facts to the report.
public struct EnsembleReportFormatter: Sendable {
    public init() {}

    public func text(_ report: EnsembleReport, placeName: String) -> [String] {
        let zone = report.timeZone
        var lines = ["\(placeName) — GFS Ensemble (NOAA GEFS) analizi"]

        let local = TurkishFormatting.clockTime(report.run.referenceTime, timeZone: zone)
        let utc = TurkishFormatting.clockTime(report.run.referenceTime, timeZone: TimeZone(secondsFromGMT: 0)!)
        lines.append("Model çalıştırması: \(date(report.run.referenceTime, TimeZone(secondsFromGMT: 0)!)) \(utc) UTC (yerel \(local)), tam. "
            + "Üye: \(report.availableMembers)/\(report.expectedMembers).")
        for newer in report.newerIncomplete {
            let hour = "\(newer.run.hourStamp)Z"
            lines.append(newer.availableFiles == 0
                ? "Daha yeni \(hour) çalıştırması henüz yayımlanmadı."
                : "Daha yeni \(hour) çalıştırması henüz tamamlanmadı (\(newer.availableFiles)/\(newer.expectedFiles) dosya); kullanılmadı.")
        }
        lines.append(String(format: "Izgara noktası: %.2f, %.2f (konuma ~%d km). Çözünürlük ~%d km; mahalle hassasiyeti değildir.",
                            report.gridPoint.latitude, report.gridPoint.longitude,
                            Int(distanceKm(report.requested, report.gridPoint).rounded()),
                            Int((report.gridSpacingDegrees * 111).rounded())))
        if let correction = report.elevationCorrection {
            let offset = correction.temperatureOffset
            lines.append("Yükseklik düzeltmesi: model \(Int(correction.modelElevation.rounded())) m, "
                + "konum \(Int(correction.place.metres.rounded())) m; "
                + "2 m sıcaklıklara \(offset < 0 ? "-" : "+")\(decimal(abs(offset))) °C (6,5 °C/km).")
        } else {
            lines.append("⚠ Yükseklik düzeltmesi yapılamadı; 2 m sıcaklıklar model yüksekliğine göredir.")
        }
        if report.isCachedFallback { lines.append("⚠ Yeni veri alınamadı; son başarılı veri gösteriliyor.") }
        if report.isStale { lines.append("⚠ Veri eski: bu çalıştırma güncel olmayabilir.") }
        if report.failedRequests > 0 { lines.append("⚠ \(report.failedRequests) dosya indirilemedi.") }
        if !report.missingMembers.isEmpty { lines.append("⚠ Hiç verisi olmayan üyeler: \(list(report.missingMembers))") }
        if !report.incompleteMembers.isEmpty { lines.append("⚠ Eksik verili üyeler: \(list(report.incompleteMembers))") }

        for period in [ForecastPeriod.detailed, .midRange] {
            lines.append("")
            lines.append("== \(period.title) ==")
            let days = report.days(in: period)
            if days.isEmpty { lines.append("Bu dönem için veri yok.") }
            lines += days.map { line($0, zone) }
        }
        lines.append("")
        lines.append("== \(ForecastPeriod.longRange.title) ==")
        lines += longRange(report.days(in: .longRange).filter { !$0.isPartial }, zone)

        lines.append("")
        lines.append("Sıcaklık: 2 m (yerden). 850 hPa yalnızca hava kütlesini anlatır, hissedilen sıcaklık değildir.")
        lines.append("Yağış olasılığı: eşiği geçen üye / geçerli üye. Aralıklar üyelerin %80'ini kapsar (P10–P90); bir doğruluk yüzdesi değildir.")
        lines.append("Bu bir model tahminidir; resmî meteorolojik uyarı değildir.")
        lines.append(report.attribution)
        if let correction = report.elevationCorrection { lines.append(correction.place.attribution) }
        return lines
    }

    private func line(_ day: EnsembleDay, _ zone: TimeZone) -> String {
        var parts: [String] = []
        if let high = day.maximumTemperature { parts.append("en yüksek \(temperature(high))") }
        if let low = day.minimumTemperature { parts.append("en düşük \(temperature(low))") }
        if let rain = day.precipitation {
            var text = "yağış olasılığı %\(rain.wetProbability) (≥1 mm: %\(rain.significantProbability)), ortanca \(millimetres(rain.amount.median))"
            if let p90 = rain.amount.p90 { text += ", P90 \(millimetres(p90))" }
            parts.append(text)
        } else {
            parts.append("yağış verisi yetersiz")
        }
        if let upper = day.temperature850 { parts.append("850 hPa \(degrees(upper.median))") }
        if day.scenariosDiverge { parts.append("senaryolar ayrışıyor") }
        if day.maximumTemperature == nil && day.precipitation == nil { parts = ["yetersiz veri"] }
        let partial = day.isPartial ? " (kısmi gün)" : ""
        return "\(date(day.date, zone))\(partial): " + parts.joined(separator: " · ")
    }

    /// Days 8–16 are summarised as signals, never as a day-by-day forecast.
    private func longRange(_ days: [EnsembleDay], _ zone: TimeZone) -> [String] {
        guard let first = days.first, let last = days.last else { return ["Bu dönem için yeterli veri yok."] }
        var lines = ["Kesin günlük tahmin değildir. Kapsam: \(date(first.date, zone)) – \(date(last.date, zone))."]
        let highs = days.compactMap(\.maximumTemperature)
        if !highs.isEmpty {
            let medians = highs.map(\.median)
            let spread = highs.map(\.standardDeviation).reduce(0, +) / Double(highs.count)
            lines.append("Gündüz sıcaklığı (ortanca): \(degrees(medians.min()!)) ile \(degrees(medians.max()!)) arası; "
                + "üyeler arası ortalama fark ±\(decimal(spread))°.")
        }
        // Days without precipitation data are never counted as dry.
        let known = days.filter { $0.precipitation != nil }
        let wet = known.filter { ($0.precipitation?.significantProbability ?? 0) >= 50 }
        if known.isEmpty {
            lines.append("Yağış sinyali: yağış verisi yetersiz.")
        } else {
            lines.append(wet.isEmpty
                ? "Hiçbir günde üyelerin yarısı 1 mm veya üzeri yağış göstermiyor."
                : "Üyelerin en az yarısının ≥1 mm yağış gösterdiği günler: \(wet.map { date($0.date, zone) }.joined(separator: ", ")).")
            if known.count < days.count { lines.append("\(days.count - known.count) günün yağış verisi yetersiz.") }
        }
        let upper = days.compactMap(\.temperature850?.median)
        if let start = upper.first, let end = upper.last {
            lines.append("850 hPa (hava kütlesi) ortancası: dönem başında \(degrees(start)), sonunda \(degrees(end)).")
        }
        return lines
    }

    private func date(_ value: Date, _ zone: TimeZone) -> String { TurkishFormatting.longDate(value, timeZone: zone) }
    private func degrees(_ value: Double) -> String { TurkishFormatting.shortTemperature(value) }

    private func temperature(_ statistics: EnsembleStatistics) -> String {
        guard let low = statistics.p10, let high = statistics.p90 else { return degrees(statistics.median) }
        return "\(degrees(statistics.median)) (\(Int(low.rounded()))…\(Int(high.rounded())))"
    }

    private func millimetres(_ value: Double) -> String { decimal(value) + " mm" }

    private func decimal(_ value: Double) -> String {
        String(format: "%.1f", value).replacingOccurrences(of: ".", with: ",")
    }

    private func list(_ members: [Int]) -> String { members.map(String.init).joined(separator: ", ") }

    private func distanceKm(_ a: Coordinate, _ b: Coordinate) -> Double {
        let dLat = (b.latitude - a.latitude) * .pi / 180, dLon = (b.longitude - a.longitude) * .pi / 180
        let h = pow(sin(dLat / 2), 2)
            + cos(a.latitude * .pi / 180) * cos(b.latitude * .pi / 180) * pow(sin(dLon / 2), 2)
        return 2 * 6371 * asin(min(1, h.squareRoot()))
    }
}
