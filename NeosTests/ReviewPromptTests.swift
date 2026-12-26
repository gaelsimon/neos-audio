import XCTest
@testable import Neos

final class ReviewPromptTests: XCTestCase {
    private var suite = ""
    private var defaults: UserDefaults!
    private let calendar = Calendar(identifier: .gregorian)

    override func setUp() {
        suite = "review-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
    }

    private func day(_ offset: Int, hour: Int = 10) -> Date {
        let start = calendar.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: hour)) ?? .now
        return calendar.date(byAdding: .day, value: offset, to: start) ?? start
    }

    /// Music started once a day for `days` days; the answer of the last one.
    private func use(_ prompt: ReviewPrompt, days: Int, from first: Int = 0) -> Bool {
        var answer = false
        for offset in first..<(first + days) {
            answer = prompt.noteMusicStarted(on: day(offset), calendar: calendar)
        }
        return answer
    }

    func testItDoesNotAskBeforeEnoughDaysOfUse() {
        XCTAssertFalse(use(ReviewPrompt(defaults: defaults), days: ReviewPrompt.daysOfUse - 1))
    }

    func testItAsksOnceMusicWasStartedOnEnoughDays() {
        XCTAssertTrue(use(ReviewPrompt(defaults: defaults), days: ReviewPrompt.daysOfUse))
    }

    func testManyStartsInOneDayCountAsOneDay() {
        let prompt = ReviewPrompt(defaults: defaults)

        let answers = (0..<10).map { prompt.noteMusicStarted(on: day(0, hour: 8 + $0), calendar: calendar) }

        XCTAssertFalse(answers.contains(true))
    }

    func testOnceAskedItNeverAsksAgain() {
        let prompt = ReviewPrompt(defaults: defaults)
        _ = use(prompt, days: ReviewPrompt.daysOfUse)

        prompt.markAsked()

        XCTAssertFalse(prompt.noteMusicStarted(on: day(400), calendar: calendar))
        XCTAssertFalse(ReviewPrompt(defaults: defaults).isDue)
    }
}
