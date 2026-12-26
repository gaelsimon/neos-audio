import Foundation

/// When to ask for an App Store review: once music has been started on several days, and only once.
struct ReviewPrompt {
    static let daysOfUse = 5
    private static let daysKey = "review.daysOfUse"
    private static let lastDayKey = "review.lastDayOfUse"
    private static let askedKey = "review.asked"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = AppDefaults.store) {
        self.defaults = defaults
    }

    /// Counts the day as one of use; true when it is time to ask.
    func noteMusicStarted(on date: Date = .now, calendar: Calendar = .current) -> Bool {
        let day = calendar.startOfDay(for: date).timeIntervalSinceReferenceDate
        if defaults.object(forKey: Self.lastDayKey) as? Double != day {
            defaults.set(day, forKey: Self.lastDayKey)
            defaults.set(defaults.integer(forKey: Self.daysKey) + 1, forKey: Self.daysKey)
        }
        return isDue
    }

    var isDue: Bool {
        defaults.integer(forKey: Self.daysKey) >= Self.daysOfUse && !defaults.bool(forKey: Self.askedKey)
    }

    func markAsked() {
        defaults.set(true, forKey: Self.askedKey)
    }
}
