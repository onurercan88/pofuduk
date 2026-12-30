import Foundation

/// Where the newest version is asked: the App Store here, Google Play in the Android app.
public protocol StoreVersionSource: Sendable {
    /// The newest version this phone can install; nil when the store has none for it. Throws when the store gave no usable answer.
    func newestVersion() async throws -> AppVersion?
}

/// The words of the card, the same in both apps. It names no version: Google Play tells only a version code.
public enum UpdateTexts {
    public static let sentence = "Pofuduk'un yeni sürümü var."
    public static let update = "Güncelle"
    public static let later = "Sonra"
    /// For VoiceOver.
    public static let updateHint = "Mağaza sayfasını açar."
    public static let laterHint = "Bu kartı bir hafta gizler."
}

/// "Pofuduk'un yeni sürümü var.": when the store is asked, and when the home screen shows the card. What the store said is kept, so
/// the card is there at once the next time, without another question. Kept on this phone only.
public final class UpdateNotice: @unchecked Sendable {
    /// The store is asked at most once in this time.
    public static let askingPause: TimeInterval = 24 * 3600
    /// "Sonra" hides the card for this long, or until a still newer version comes.
    public static let laterPause: TimeInterval = 7 * 24 * 3600

    private enum Key {
        static let askedAt = "pofuduk.update.askedAt"
        static let newest = "pofuduk.update.newest"
        static let laterVersion = "pofuduk.update.laterVersion"
        static let laterAt = "pofuduk.update.laterAt"
    }

    private let installed: AppVersion?
    private let defaults: UserDefaults

    /// `installed`: nil when the app cannot tell its own version; then nothing is asked or shown.
    public init(installed: AppVersion?, defaults: UserDefaults = .standard) {
        self.installed = installed
        self.defaults = defaults
    }

    public func isShown(at now: Date) -> Bool {
        guard let installed, let newest = version(Key.newest), newest > installed else { return false }
        guard let putOff = version(Key.laterVersion), newest <= putOff else { return true }
        return !isRunning(Self.laterPause, since: Key.laterAt, at: now)
    }

    /// "Sonra"
    public func putOff(at now: Date) {
        guard let newest = version(Key.newest) else { return }
        defaults.set(newest.text, forKey: Key.laterVersion)
        defaults.set(now.timeIntervalSince1970, forKey: Key.laterAt)
    }

    /// Asks the store, unless it was asked in the last day. A question without a usable answer counts, too, and what was known
    /// before stays.
    public func ask(_ source: StoreVersionSource, at now: Date) async {
        guard installed != nil, !isRunning(Self.askingPause, since: Key.askedAt, at: now) else { return }
        defaults.set(now.timeIntervalSince1970, forKey: Key.askedAt)
        do {
            if let newest = try await source.newestVersion() {
                defaults.set(newest.text, forKey: Key.newest)
            } else {
                defaults.removeObject(forKey: Key.newest)
            }
        } catch {}
    }

    /// "Verilerimi sil"
    public func erase() {
        for key in [Key.askedAt, Key.newest, Key.laterVersion, Key.laterAt] { defaults.removeObject(forKey: key) }
    }

    private func version(_ key: String) -> AppVersion? { defaults.string(forKey: key).flatMap { AppVersion($0) } }

    /// Not before its start either: a phone whose clock was once far ahead must not wait for that day.
    private func isRunning(_ pause: TimeInterval, since key: String, at now: Date) -> Bool {
        guard defaults.object(forKey: key) != nil else { return false }
        return (0..<pause).contains(now.timeIntervalSince1970 - defaults.double(forKey: key))
    }
}
