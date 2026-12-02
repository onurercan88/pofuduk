import Foundation

/// Parses the JSON list that MGM's own warning map (mgm.gov.tr/meteouyari) is drawn from, the `meteoalarm/today`
/// and `meteoalarm/tomorrow` lists (format seen 2026-12-02). It only reads data that was fetched from a feed URL we are
/// allowed to use; nothing here fetches anything, and the app has no such URL until MGM permits it.
///
/// One alert can hold several levels, provinces and hazards. It becomes one `OfficialWarning` per level and province,
/// so `WeatherAlertMatcher` keeps working with a single province plus its districts.
/// Town codes are `900 + plate` followed by two digits (93401 = plate 34 = İstanbul). The feed has no district names:
/// pass `townNames` once a table is known. Without one a warning is province-level, which is also how MGM's own
/// province map reads it (a province is coloured as soon as one of its towns is warned).
public enum MGMMeteoAlarmParser {
    /// - Returns: `nil` when the data is not a JSON list (never "no warnings"); `[]` for an empty list.
    public static func parse(_ data: Data, townNames: [Int: String] = [:]) -> [OfficialWarning]? {
        guard let items = try? JSONDecoder().decode([Lossy<Alert>].self, from: data) else { return nil }
        var warnings: [OfficialWarning] = []
        for alert in items.compactMap(\.value) {
            guard let from = date(alert.begin), let until = date(alert.end), until > from,
                  let reference = alert.alertNo.map({ String($0.value) }) ?? alert.id, !reference.isEmpty else { continue }
            for (key, level) in levels {
                let codes = (alert.towns?[key] ?? []).compactMap { $0.value?.value }
                guard !codes.isEmpty else { continue }
                let description = (alert.text?[key] ?? alert.text?.values.first ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let hazard = hazardText(alert.weather?[key] ?? [])
                let byProvince = Dictionary(grouping: codes) { $0 / 100 }
                for prefix in byProvince.keys.sorted() {
                    guard let province = provinceNames[prefix - 900] else { continue }
                    let towns = byProvince[prefix] ?? []
                    // District names only when the table knows every warned town; otherwise stay province-level.
                    let names = towns.compactMap { townNames[$0] }
                    warnings.append(OfficialWarning(
                        id: "\(reference)-\(key)-\(prefix - 900)", level: level, hazard: hazard,
                        description: description.isEmpty ? "Ayrıntılar MGM'nin resmi sayfasında." : description,
                        provinces: [province], districts: names.count == towns.count ? names : [],
                        validFrom: from, validUntil: until,
                        sourceURL: URL(string: "https://mgm.gov.tr/Meteouyari/il.aspx?id=\(prefix)01") ?? MGMOfficialPage.warnings))
                }
            }
        }
        return warnings
    }

    private static let levels: [(String, WarningLevel)] = [("yellow", .yellow), ("orange", .orange), ("red", .red)]

    private static let provinceNames: [Int: String] = Dictionary(
        uniqueKeysWithValues: TurkishProvinces.all.map { ($0.plate, $0.name) })

    /// Hazard keys seen in the feed. Unknown ones are left out rather than guessed.
    private static let hazardNames = ["rain": "kuvvetli yağış", "snow": "kar yağışı",
                                      "thunderstorm": "gök gürültülü sağanak", "wind": "kuvvetli rüzgâr"]

    static func hazardText(_ types: [String]) -> String {
        var names: [String] = []
        for type in types {
            if let name = hazardNames[type.lowercased()], !names.contains(name) { names.append(name) }
        }
        let joined: String
        switch names.count {
        case 0: return "Olumsuz hava koşulları"
        case 1: joined = names[0]
        default: joined = names.dropLast().joined(separator: ", ") + " ve " + names[names.count - 1]
        }
        let turkish = Locale(identifier: "tr_TR")
        return joined.prefix(1).uppercased(with: turkish) + joined.dropFirst()
    }

    /// The feed writes times like `2026-12-01T21:00:00.000Z`; plain `...Z` is accepted too.
    static func date(_ s: String?) -> Date? {
        guard let s = s?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: s) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: s)
    }

    /// Decodes each element on its own, so one odd alert doesn't drop the whole list.
    struct Lossy<T: Decodable>: Decodable {
        let value: T?
        init(from decoder: Decoder) throws { value = try? T(from: decoder) }
    }

    /// Town codes and alert numbers are numbers today; a string with digits is accepted too.
    struct FlexibleInt: Decodable {
        let value: Int
        init(from decoder: Decoder) throws {
            let c = try decoder.singleValueContainer()
            if let i = try? c.decode(Int.self) { value = i; return }
            if let s = try? c.decode(String.self), let i = Int(s.trimmingCharacters(in: .whitespaces)) { value = i; return }
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Not an integer")
        }
    }

    struct Alert: Decodable {
        var id: String?
        var alertNo: FlexibleInt?
        var text: [String: String]?
        var weather: [String: [String]]?
        var towns: [String: [Lossy<FlexibleInt>]]?
        var begin: String?
        var end: String?

        enum CodingKeys: String, CodingKey { case id = "_id", alertNo, text, weather, towns, begin, end }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try? c.decode(String.self, forKey: .id)
            alertNo = try? c.decode(FlexibleInt.self, forKey: .alertNo)
            text = try? c.decode([String: String].self, forKey: .text)
            weather = try? c.decode([String: [String]].self, forKey: .weather)
            towns = try? c.decode([String: [Lossy<FlexibleInt>]].self, forKey: .towns)
            begin = try? c.decode(String.self, forKey: .begin)
            end = try? c.decode(String.self, forKey: .end)
        }
    }
}

/// Picks the parser for what a configured feed URL returns: MGM's JSON list or CAP XML.
public enum MGMWarningFeedParser {
    public static func parse(_ data: Data) -> [OfficialWarning]? {
        // Skip a byte order mark and whitespace to see the first real character.
        let body = Data(data.drop { [0x20, 0x09, 0x0A, 0x0D, 0xEF, 0xBB, 0xBF].contains($0) })
        if body.first == UInt8(ascii: "[") || body.first == UInt8(ascii: "{") {
            return MGMMeteoAlarmParser.parse(body)
        }
        return CAPWarningParser.parse(data)
    }
}
