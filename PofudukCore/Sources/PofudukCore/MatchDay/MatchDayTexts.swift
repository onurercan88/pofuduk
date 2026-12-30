import Foundation

/// Fixed words of the "Maç günü" card, screen and club picker (the Android app shows the same ones).
public enum MatchDayTexts {
    public static let title = "Maç Günü"
    public static let chooseClub = "Takımını seç, maçının havasını söyleyeyim."
    public static let loading = "Maça ve havasına bakıyorum…"
    public static let failureTitle = "Maç bilgisi alınamadı"

    /// Above the sources of the card's weather, when they are not the ones of the home forecast.
    public static let cardSource = "Maç Günü kartının kaynağı:"

    // Club picker and settings
    public static let clubSetting = "Takımın"
    public static let noClub = "Seçilmedi"
    public static let pickerTitle = "Takımını seç"
    public static let searchPrompt = "Takım ara"
    public static let nothingFound = "Bu adla bir takım bulamadım."
    public static let changeClub = "Takımı değiştir"
    public static let removeClub = "Takımı kaldır"
    public static let settingsNote = "Pofuduk, takımının sıradaki maçında stadın havasını söyler. Takım seçimin bu cihazda saklanır."

    // Screen
    public static let tell = "Pofuduk anlatsın"
    public static let forecastTitle = "Stadın havası"
    public static let commentTitle = "Pofuduk'un yorumu"
    public static let comingTitle = "Stadın çevresinde önümüzdeki günler"
    public static let comingNote = "İleriki günlerin tahmini değişebilir."
    public static let disclaimer = "Maçların günü ve saati değişebilir, bazı lig ve kupa maçları listede olmayabilir. Pofuduk'un kulüplerle bir bağlantısı yoktur."

    /// What a screen reader says for Pofuduk at the top of the screen.
    public static func scarfLabel(club: String) -> String { "Pofuduk, \(club) renklerinde bir atkı takmış" }

    /// "Maç bilgisi güncellemesi: 22 Aralık 09.00"
    public static func fixturesUpdated(_ date: Date, timeZone: TimeZone) -> String {
        "Maç bilgisi güncellemesi: \(TurkishFormatting.dayMonth(date, timeZone: timeZone)) \(TurkishFormatting.clockTime(date, timeZone: timeZone))"
    }
}
