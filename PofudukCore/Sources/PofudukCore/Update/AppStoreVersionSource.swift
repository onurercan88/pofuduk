import Foundation

/// Pofuduk in the App Store. The number is public: it is in every link to the app.
public enum AppStorePage {
    static let id = "6835186263"
    /// Opens the App Store app on the phone. Built here: a link out of an answer is never opened.
    public static let url = URL(string: "https://apps.apple.com/tr/app/id\(id)")!
    static let lookup = URL(string: "https://itunes.apple.com/lookup?id=\(id)&country=tr")!
}

/// Apple's public answer about the version in the App Store. The question holds the app's number only, nothing about the user.
public struct AppStoreVersionSource: StoreVersionSource {
    /// No usable answer; what was known before stays.
    struct NoAnswer: Error {}

    private struct Answer: Decodable {
        struct App: Decodable {
            /// Not `Int`, which is too small for it on the Apple Watch.
            var trackId: Int64?
            var version: String?
            var minimumOsVersion: String?
        }
        var results: [App]
    }

    private let http: HTTPClient
    private let system: AppVersion?

    /// `system`: the phone's iOS.
    public init(http: HTTPClient, system: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion) {
        self.http = http
        self.system = AppVersion("\(system.majorVersion).\(system.minorVersion).\(system.patchVersion)")
    }

    public func newestVersion() async throws -> AppVersion? {
        let response = try await http.get(AppStorePage.lookup)
        guard response.statusCode == 200, let answer = try? JSONDecoder().decode(Answer.self, from: response.data) else {
            throw NoAnswer()
        }
        // An iPhone with an older iOS would find a page without "Güncelle".
        guard let app = answer.results.first(where: { $0.trackId.map(String.init) == AppStorePage.id }),
              let version = app.version.flatMap({ AppVersion($0) }), let system,
              let minimum = app.minimumOsVersion.flatMap({ AppVersion($0) }), system >= minimum else { return nil }
        return version
    }
}
