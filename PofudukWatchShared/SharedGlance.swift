import Foundation
import PofudukCore

/// The complication (WidgetKit extension)'s name for WidgetCenter: the watch app asks for a refresh by it.
enum PofudukComplication {
    static let kind = "PofudukGlance"
}

/// Where the watch app and the complication keep the last `WatchGlance`: the App Group shared by the two, on the
/// watch itself. Nothing leaves the watch.
enum SharedGlance {
    static let storageKey = "pofuduk.watch.glance"

    /// "group.<APP_BUNDLE_ID>": the build setting is written into both Info.plists (project.yml) and into the entitlements.
    static var groupID: String? {
        Bundle.main.object(forInfoDictionaryKey: "PofudukAppGroup") as? String
    }

    /// The group's defaults; the app's own defaults when there is no group (the simulator without signing, previews).
    static var defaults: UserDefaults {
        groupID.flatMap { UserDefaults(suiteName: $0) } ?? .standard
    }

    static func read(from defaults: UserDefaults = SharedGlance.defaults) -> WatchGlance? {
        defaults.data(forKey: storageKey).flatMap { try? WatchGlance.decode($0) }
    }
}
