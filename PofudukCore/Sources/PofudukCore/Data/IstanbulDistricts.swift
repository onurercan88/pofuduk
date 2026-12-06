import Foundation

/// The 39 districts of İstanbul with an approximate centre each (prototype of the traffic times; the
/// coordinates are rounded by hand, good to a few hundred metres, which is enough to ask for a drive time).
/// A catalogue of all Turkish districts is not part of the prototype.
public enum IstanbulDistricts {
    public static let all: [DestinationPoint] = raw.map {
        // Adalar (the Princes' Islands) has no road: a drive time cannot be asked for.
        DestinationPoint(name: $0.0, coordinate: Coordinate(latitude: $0.1, longitude: $0.2),
                         isReachableByRoad: $0.0 != "Adalar")
    }

    private static let raw: [(String, Double, Double)] = [
        ("Adalar", 40.876, 29.091), ("Arnavutköy", 41.185, 28.739), ("Ataşehir", 40.983, 29.127),
        ("Avcılar", 40.979, 28.721), ("Bağcılar", 41.039, 28.856), ("Bahçelievler", 40.998, 28.860),
        ("Bakırköy", 40.980, 28.872), ("Başakşehir", 41.093, 28.802), ("Bayrampaşa", 41.035, 28.912),
        ("Beşiktaş", 41.042, 29.007), ("Beykoz", 41.123, 29.102), ("Beylikdüzü", 41.001, 28.641),
        ("Beyoğlu", 41.037, 28.977), ("Büyükçekmece", 41.021, 28.585), ("Çatalca", 41.143, 28.461),
        ("Çekmeköy", 41.033, 29.178), ("Esenler", 41.043, 28.876), ("Esenyurt", 41.034, 28.680),
        ("Eyüpsultan", 41.048, 28.933), ("Fatih", 41.019, 28.940), ("Gaziosmanpaşa", 41.066, 28.910),
        ("Güngören", 41.022, 28.878), ("Kadıköy", 40.991, 29.027), ("Kağıthane", 41.086, 28.978),
        ("Kartal", 40.907, 29.188), ("Küçükçekmece", 41.002, 28.780), ("Maltepe", 40.936, 29.132),
        ("Pendik", 40.876, 29.234), ("Sancaktepe", 41.002, 29.230), ("Sarıyer", 41.167, 29.057),
        ("Silivri", 41.074, 28.246), ("Sultanbeyli", 40.965, 29.268), ("Sultangazi", 41.108, 28.867),
        ("Şile", 41.175, 29.613), ("Şişli", 41.060, 28.988), ("Tuzla", 40.816, 29.301),
        ("Ümraniye", 41.025, 29.117), ("Üsküdar", 41.023, 29.015), ("Zeytinburnu", 40.992, 28.904)
    ]
}
