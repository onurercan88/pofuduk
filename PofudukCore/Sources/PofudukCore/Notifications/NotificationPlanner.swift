import Foundation

/// What to schedule after each forecast or change of the settings. Pure: the caller replaces the pending notifications
/// with the result. Mirrors NotificationPlanner.kt.
public struct NotificationPlanner: Sendable {
    private let rain: RainNotificationEngine
    private let morning: MorningBriefingEngine

    public init(rain: RainNotificationEngine = RainNotificationEngine(), morning: MorningBriefingEngine = MorningBriefingEngine()) {
        self.rain = rain
        self.morning = morning
    }

    /// Without a forecast (`snapshot` nil), or with `morningsOnly`, only the mornings are planned: they do not need one.
    public func plan(snapshot: WeatherSnapshot?, warnings: [OfficialWarning], preferences: NotificationPreferences,
                     morning settings: MorningBriefingSettings, morningsOnly: Bool = false, permissionGranted: Bool,
                     log: NotificationDeliveryLog, now: Date, timeZone: TimeZone) -> [PlannedNotification] {
        // Never from demo data, never without the user's opt-in and the system permission.
        guard preferences.isEnabled, permissionGranted, snapshot?.source != .demo else { return [] }
        log.prune(before: now.addingTimeInterval(-2 * 86_400))
        let planned = morningsOnly ? [] : snapshot.map {
            rain.plan(snapshot: $0, warnings: warnings, preferences: preferences, log: log, now: now)
        } ?? []
        planned.forEach { log.record($0.id, fireDate: $0.fireDate) }
        // Morning briefing: user-chosen time, so quiet hours don't apply. The log knows moments, not the phone's clock: after a
        // flight to the west it would call a morning delivered that is still to come. Day and minute in the id are enough.
        return planned + morning.notifications(snapshot: snapshot, settings: settings, now: now, timeZone: timeZone)
    }

    /// For the list on the settings screen: of the mornings only the next one.
    public static func listed(_ planned: [PlannedNotification]) -> [PlannedNotification] {
        let next = planned.first { $0.category == .morningBriefing }?.id
        return planned.filter { $0.category != .morningBriefing || $0.id == next }
    }
}
