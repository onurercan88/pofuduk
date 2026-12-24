import Foundation

/// Whether Pofuduk has been heard saying who he is. "Ben Pofuduk" belongs to the first thing he tells on this phone;
/// afterwards he is known and goes straight to the weather.
public final class IntroductionStore: @unchecked Sendable {
    private let defaults: UserDefaults
    private let key = "pofuduk.introduced"

    /// `knowsUser`: a place is already kept, so an older version, which said it every time, has introduced him.
    /// Settled once, before the first forecast: a new user's place is kept before he has said a word.
    public init(defaults: UserDefaults = .standard, knowsUser: Bool) {
        self.defaults = defaults
        if defaults.object(forKey: key) == nil { defaults.set(knowsUser, forKey: key) }
    }

    public var isDone: Bool { defaults.bool(forKey: key) }

    public func markDone() { defaults.set(true, forKey: key) }

    /// "Verilerimi sil": a fresh start, he introduces himself again.
    public func reset() { defaults.set(false, forKey: key) }
}
