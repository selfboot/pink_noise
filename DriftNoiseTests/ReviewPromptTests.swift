import XCTest
@testable import DriftNoise

@MainActor
final class ReviewPromptTests: XCTestCase {
    private final class Clock {
        var date = Date(timeIntervalSince1970: 1_759_320_000) // 2025-10-01 12:00 UTC
        var uptime: TimeInterval = 1_000

        func advance(_ seconds: TimeInterval) {
            date.addTimeInterval(seconds)
            uptime += seconds
        }
    }

    private func fixture() -> (ReviewPromptController, Clock, UserDefaults) {
        let defaults = UserDefaults(suiteName: "ReviewPromptTests.\(UUID().uuidString)")!
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let clock = Clock()
        let controller = ReviewPromptController(
            defaults: defaults, calendar: calendar,
            now: { clock.date }, uptime: { clock.uptime }
        )
        return (controller, clock, defaults)
    }

    private func listen(_ controller: ReviewPromptController, _ clock: Clock, seconds: TimeInterval = 600) {
        controller.playbackChanged(isPlaying: true)
        clock.advance(seconds)
        controller.playbackChanged(isPlaying: false)
    }

    private func qualify(_ controller: ReviewPromptController, _ clock: Clock) {
        for _ in 0..<3 {
            listen(controller, clock)
            clock.advance(24 * 60 * 60)
        }
    }

    func testNeedsThreeDistinctListeningDaysAndALaterForegroundDay() {
        let (controller, clock, _) = fixture()
        for _ in 0..<2 {
            listen(controller, clock)
            XCTAssertFalse(controller.prepareRequest(version: "1.2", canPresent: true))
            clock.advance(86_400)
        }
        listen(controller, clock)
        XCTAssertFalse(controller.prepareRequest(version: "1.2", canPresent: true))
        clock.advance(86_400)
        XCTAssertTrue(controller.prepareRequest(version: "1.2", canPresent: true))
        XCTAssertFalse(controller.prepareRequest(version: "1.2", canPresent: true))
    }

    func testManyPlaysOnOneDayAndBriefPlaysDoNotQualify() {
        let (controller, clock, _) = fixture()
        for _ in 0..<6 { listen(controller, clock) }
        clock.advance(86_400)
        for _ in 0..<4 {
            listen(controller, clock, seconds: 599)
            clock.advance(86_400)
        }
        XCTAssertFalse(controller.prepareRequest(version: "1.2", canPresent: true))
    }

    func testBlockedPresentationAndPlayingDoNotConsumeEligibility() {
        let (controller, clock, _) = fixture()
        qualify(controller, clock)
        XCTAssertFalse(controller.prepareRequest(version: "1.2", canPresent: false))
        controller.playbackChanged(isPlaying: true)
        XCTAssertFalse(controller.prepareRequest(version: "1.2", canPresent: true))
        controller.playbackChanged(isPlaying: false)
        XCTAssertTrue(controller.prepareRequest(version: "1.2", canPresent: true))
    }

    func testNighttimeDoesNotConsumeEligibility() {
        let (controller, clock, _) = fixture()
        qualify(controller, clock)
        clock.advance(10 * 3_600)
        XCTAssertFalse(controller.prepareRequest(version: "1.2", canPresent: true))
        clock.advance(12 * 3_600)
        XCTAssertTrue(controller.prepareRequest(version: "1.2", canPresent: true))
    }

    func testHistoryAndRequestSuppressionSurviveRelaunch() {
        let (controller, clock, defaults) = fixture()
        qualify(controller, clock)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let reloaded = ReviewPromptController(defaults: defaults, calendar: calendar, now: { clock.date })
        XCTAssertTrue(reloaded.prepareRequest(version: "1.2", canPresent: true))
        let again = ReviewPromptController(defaults: defaults, calendar: calendar, now: { clock.date })
        XCTAssertFalse(again.prepareRequest(version: "1.2", canPresent: true))
    }

    func testNewVersionStillRequiresCooldownAndFreshListeningDays() {
        let (controller, clock, _) = fixture()
        qualify(controller, clock)
        XCTAssertTrue(controller.prepareRequest(version: "1.2", canPresent: true))
        qualify(controller, clock)
        XCTAssertFalse(controller.prepareRequest(version: "1.3", canPresent: true))
        clock.advance(180 * 86_400)
        XCTAssertFalse(controller.prepareRequest(version: "1.2", canPresent: true))
        XCTAssertTrue(controller.prepareRequest(version: "1.3", canPresent: true))
        clock.advance(180 * 86_400)
        XCTAssertFalse(controller.prepareRequest(version: "1.4", canPresent: true))
    }

    func testWallClockChangesDoNotManufactureListeningTime() {
        let (controller, clock, _) = fixture()
        for _ in 0..<3 {
            controller.playbackChanged(isPlaying: true)
            clock.date.addTimeInterval(86_400)
            controller.playbackChanged(isPlaying: false)
        }
        XCTAssertFalse(controller.prepareRequest(version: "1.2", canPresent: true))
    }

    func testRepeatedPlayingCallbacksKeepTheSessionButPausesSplitIt() {
        let (controller, clock, _) = fixture()
        for _ in 0..<3 {
            controller.playbackChanged(isPlaying: true)
            clock.advance(300)
            controller.playbackChanged(isPlaying: true)
            clock.advance(300)
            controller.playbackChanged(isPlaying: false)
            clock.advance(86_400)
        }
        XCTAssertTrue(controller.prepareRequest(version: "1.2", canPresent: true))

        let (short, shortClock, _) = fixture()
        for _ in 0..<3 {
            listen(short, shortClock, seconds: 300)
            shortClock.advance(600) // Excluded preview or paused playback.
            listen(short, shortClock, seconds: 300)
            shortClock.advance(86_400)
        }
        XCTAssertFalse(short.prepareRequest(version: "1.2", canPresent: true))
    }
}
