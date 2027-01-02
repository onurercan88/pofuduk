import Foundation

/// Where the official warnings for a place are found: at MGM in Turkey, at the country's own weather service elsewhere.
public enum OfficialWarningSource: Sendable, CaseIterable {
    case mgm, abroad

    public init(for place: Place) { self = place.isInTurkey ? .mgm : .abroad }

    /// Title of the card on the home screen.
    public var title: String {
        switch self {
        case .mgm: return "Resmi MGM uyarıları"
        case .abroad: return "Resmi hava uyarıları"
        }
    }

    /// Why Pofuduk shows no warnings itself.
    public var reason: String {
        switch self {
        case .mgm: return ConfiguredMGMWarningProvider.unavailableReason
        case .abroad:
            return "Pofuduk resmi hava uyarılarını gösteremiyor. Buradaki güncel uyarılar için bu ülkenin meteoroloji kurumuna bakabilirsin."
        }
    }

    public var linkTitle: String {
        switch self {
        case .mgm: return "Resmi uyarıları mgm.gov.tr'de kontrol et"
        case .abroad: return "Avrupa'nın resmi uyarıları: meteoalarm.org (İngilizce)"
        }
    }

    /// MeteoAlarm covers Europe only, which its link says. English: its Turkish page is half translated (checked 2027-01-02).
    public var page: URL {
        switch self {
        case .mgm: return MGMOfficialPage.warnings
        case .abroad: return URL(string: "https://meteoalarm.org/en/live/")!
        }
    }
}
