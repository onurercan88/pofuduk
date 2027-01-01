import Foundation
import PofudukCore

/// The home screen widget's name for WidgetCenter: the app asks for a new timeline by it.
enum PofudukHomeWidgetKind {
    static let kind = "PofudukHome"
}

/// Where the app and the widget extension keep the one `WidgetForecast`: the App Group shared by the two, on this phone.
enum SharedForecast {
    static let storageKey = "pofuduk.widget.forecast"

    /// "group.<APP_BUNDLE_ID>": the build setting is written into both Info.plists (project.yml) and into the entitlements.
    static var groupID: String? {
        Bundle.main.object(forInfoDictionaryKey: "PofudukAppGroup") as? String
    }

    /// The group's defaults; the process's own when there is no group (the simulator without signing, previews).
    static var defaults: UserDefaults {
        groupID.flatMap { UserDefaults(suiteName: $0) } ?? .standard
    }

    static func read(from defaults: UserDefaults = SharedForecast.defaults) -> WidgetForecast? {
        defaults.data(forKey: storageKey).flatMap { WidgetForecast.decode($0) }
    }

    /// false when it could not be written.
    @discardableResult
    static func write(_ forecast: WidgetForecast, to defaults: UserDefaults = SharedForecast.defaults) -> Bool {
        guard let data = try? forecast.encoded() else { return false }
        defaults.set(data, forKey: storageKey)
        return true
    }

    static func clear(in defaults: UserDefaults = SharedForecast.defaults) {
        defaults.removeObject(forKey: storageKey)
    }
}
