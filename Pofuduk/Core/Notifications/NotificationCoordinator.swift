import Foundation
import UserNotifications
import PofudukCore

enum NotificationPermission: Equatable {
    case notDetermined, authorized, denied
}

/// Thin abstraction over UNUserNotificationCenter so planning logic is testable.
@MainActor
protocol NotificationScheduling: AnyObject {
    func permission() async -> NotificationPermission
    func requestAuthorization() async -> Bool
    /// Replaces all pending Pofuduk notifications with `planned`; with `morningsOnly` the others stay as they are.
    func replacePending(with planned: [PlannedNotification], morningsOnly: Bool, now: Date) async
}

@MainActor
final class UserNotificationService: NotificationScheduling {
    private let center = UNUserNotificationCenter.current()
    private let presenter = ForegroundPresenter()
    static let prefix = "pofuduk."

    init() {
        center.delegate = presenter
    }

    func permission() async -> NotificationPermission {
        switch await center.notificationSettings().authorizationStatus {
        case .authorized, .provisional, .ephemeral: return .authorized
        case .denied: return .denied
        default: return .notDetermined
        }
    }

    func requestAuthorization() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    func replacePending(with planned: [PlannedNotification], morningsOnly: Bool, now: Date) async {
        let prefix = Self.prefix + (morningsOnly ? NotificationCategory.morningBriefing.rawValue : "")
        let pending = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
        center.removePendingNotificationRequests(withIdentifiers: pending)
        for n in planned {
            let content = UNMutableNotificationContent()
            content.title = n.title
            content.body = n.body
            content.sound = .default
            content.threadIdentifier = n.category.rawValue
            // Time-sensitive needs the entitlement; without it iOS delivers as .active.
            content.interruptionLevel = n.isTimeSensitive ? .timeSensitive : .active
            try? await center.add(UNNotificationRequest(identifier: Self.prefix + n.id, content: content, trigger: Self.trigger(for: n, now: now)))
        }
    }

    /// The morning comes at a time of the phone's clock, whatever happens to that clock until then; rain comes when it comes.
    static func trigger(for n: PlannedNotification, now: Date) -> UNNotificationTrigger {
        let wait = n.fireDate.timeIntervalSince(now)
        // A calendar trigger whose minute has just begun would never fire.
        guard n.category == .morningBriefing, wait > 5 else {
            return UNTimeIntervalNotificationTrigger(timeInterval: max(1, wait), repeats: false)
        }
        let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: n.fireDate)
        return UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
    }
}

/// Without a delegate iOS shows nothing while the app is open: who sets a time and waits for it would see no notification.
/// Silent, so it does not talk over Pofuduk.
private final class ForegroundPresenter: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list])
    }
}

/// Glue between preferences, the planner and the system scheduler.
@MainActor
@Observable
final class NotificationCoordinator {
    private(set) var preferences: NotificationPreferences
    private(set) var morning: MorningBriefingSettings
    private(set) var permission: NotificationPermission = .notDetermined
    /// For the settings screen: of the mornings only the next one.
    private(set) var lastPlanned: [PlannedNotification] = []

    @ObservationIgnored private let scheduler: NotificationScheduling
    @ObservationIgnored private let store: NotificationPreferenceStore
    @ObservationIgnored private let morningStore: MorningBriefingStore
    @ObservationIgnored private let log: NotificationDeliveryLog
    @ObservationIgnored private let planner = NotificationPlanner()
    @ObservationIgnored private let morningEngine = MorningBriefingEngine()
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let timeZone: () -> TimeZone
    @ObservationIgnored private var planning: Task<Void, Never>?
    @ObservationIgnored private var lastSnapshot: WeatherSnapshot?
    @ObservationIgnored private var lastWarnings: [OfficialWarning] = []

    init(scheduler: NotificationScheduling, store: NotificationPreferenceStore, morningStore: MorningBriefingStore,
         log: NotificationDeliveryLog, now: @escaping () -> Date, timeZone: @escaping () -> TimeZone = { .current }) {
        self.scheduler = scheduler
        self.store = store
        self.morningStore = morningStore
        self.log = log
        self.now = now
        self.timeZone = timeZone
        self.preferences = store.load()
        self.morning = morningStore.load()
    }

    /// "Verilerimi sil": back to defaults, delivery log cleared, all pending notifications cancelled.
    func reset() async {
        preferences = NotificationPreferences()
        morning = MorningBriefingSettings()
        store.save(preferences)
        morningStore.save(morning)
        log.prune(before: .distantFuture)
        lastSnapshot = nil
        await replan()
    }

    // MARK: - Morning briefing

    func shouldGreet(timeZone: TimeZone) -> Bool {
        morningEngine.shouldGreet(now: now(), settings: morning, timeZone: timeZone)
    }

    func markGreeted(timeZone: TimeZone) {
        morning.lastGreetedDay = MorningBriefingEngine.dayKey(now(), timeZone: timeZone)
        morningStore.save(morning)
    }

    func updateMorning(_ change: (inout MorningBriefingSettings) -> Void) async {
        change(&morning)
        morningStore.save(morning)
        await replan(morningsOnly: true)
    }

    /// Whether the morning notification really comes: it needs the switch of all notifications and the permission too.
    var sendsMorningNotification: Bool {
        morning.sendsNotification && preferences.isEnabled && permission == .authorized
    }

    /// Turning on the morning text notification also turns on notifications (asking permission then).
    func setMorningNotification(_ on: Bool) async {
        if on && (!preferences.isEnabled || permission == .notDetermined) { await setEnabled(true) }
        await updateMorning { $0.sendsNotification = on && self.preferences.isEnabled }
    }

    /// The permission may have changed in the iOS settings: call whenever the app comes back.
    func refreshPermission() async {
        let before = permission
        permission = await scheduler.permission()
        if before != .notDetermined, permission != before { await replan(morningsOnly: lastSnapshot?.isStale(at: now()) ?? true) }
    }

    /// Turning notifications on asks for permission at that moment (never earlier).
    func setEnabled(_ enabled: Bool) async {
        if enabled {
            if await scheduler.permission() == .notDetermined { _ = await scheduler.requestAuthorization() }
            permission = await scheduler.permission()
            preferences.isEnabled = permission == .authorized
        } else {
            preferences.isEnabled = false
        }
        store.save(preferences)
        await replan()
    }

    func update(_ change: (inout NotificationPreferences) -> Void) async {
        change(&preferences)
        store.save(preferences)
        await replan()
    }

    /// Call after every fresh forecast (foreground load or background refresh).
    func refresh(snapshot: WeatherSnapshot, warnings: [OfficialWarning]) async {
        lastSnapshot = snapshot
        lastWarnings = warnings
        await replan()
    }

    /// One plan after the other: two at once (the wheel of the time picker) would leave the notifications of both.
    /// A change that has nothing to do with the weather is `morningsOnly`: the forecast at hand may be too old to plan the
    /// pending rain again.
    private func replan(morningsOnly: Bool = false) async {
        let previous = planning
        let current = Task {
            await previous?.value
            await planNow(morningsOnly: morningsOnly)
        }
        planning = current
        await current.value
    }

    private func planNow(morningsOnly: Bool) async {
        permission = await scheduler.permission()
        let current = now()
        let isOn = preferences.isEnabled && permission == .authorized
        // Switched off, everything goes.
        let morningsOnly = morningsOnly && isOn
        let planned = planner.plan(snapshot: lastSnapshot, warnings: lastWarnings, preferences: preferences, morning: morning,
                                   morningsOnly: morningsOnly, permissionGranted: isOn, log: log, now: current, timeZone: timeZone())
        await scheduler.replacePending(with: planned, morningsOnly: morningsOnly, now: current)
        lastPlanned = (morningsOnly ? lastPlanned.filter { $0.category != .morningBriefing } : []) + NotificationPlanner.listed(planned)
    }
}
