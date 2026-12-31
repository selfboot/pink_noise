import XCTest

final class UIStateReviewRegressionUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private var launchArguments: [String] {
        [
            "-driftDisableAutoPlay", "-driftDisableReviewPrompts", "-drift.timer.targetWallDate", "0",
            "-driftLanguage", "en", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"
        ]
    }

    func testBackingOutOfTimerReplacementKeepsTheRunningTimerAndPausedPlayback() {
        let app = XCUIApplication()
        app.launchArguments = launchArguments + [
            "-driftSkipOnboarding", "-driftProUnlocked", "-driftResetMix",
            "-driftAppearance", "dark", "-driftSheet", "timer"
        ]
        app.launch()
        defer { app.terminate() }

        // The duration and fade grids both contain a 20-minute option.
        let duration = app.buttons.matching(
            NSPredicate(format: "label == %@ AND identifier != %@", "20 min", "timer.fade.20")
        ).firstMatch
        XCTAssertTrue(duration.waitForExistence(timeout: 5))
        duration.tap()
        app.buttons["timer.start"].tap()

        let player = app.buttons["playback.toggle"]
        let timer = app.buttons["listen.timer"]
        XCTAssertTrue(player.waitForExistence(timeout: 4))
        XCTAssertEqual(player.label, "Pause")
        player.tap()
        XCTAssertEqual(timer.value as? String, "20 min")
        timer.tap()

        let remaining = app.staticTexts["timer.remaining"]
        XCTAssertTrue(remaining.waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["timer.start"].exists)
        XCTAssertEqual(app.buttons["timer.playback"].label, "Play")
        let originalSchedule = app.staticTexts["timer.description"].label
        app.buttons["timer.replace"].tap()
        XCTAssertTrue(duration.waitForExistence(timeout: 3))
        XCTAssertTrue(duration.isSelected)
        let otherDuration = app.buttons["45 min"]
        otherDuration.tap()
        XCTAssertTrue(otherDuration.isSelected)
        XCTAssertNotEqual(app.staticTexts["timer.description"].label, originalSchedule)
        app.buttons["timer.back"].tap()

        XCTAssertTrue(remaining.waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["timer.description"].label, originalSchedule)
        XCTAssertEqual(app.buttons["timer.playback"].label, "Play")
        app.buttons["Done"].tap()
        XCTAssertTrue(timer.waitForExistence(timeout: 3))
        XCTAssertEqual(timer.value as? String, "20 min")
        XCTAssertEqual(player.label, "Play")
        timer.tap()
        let cancel = app.buttons["timer.cancel"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 3))
        cancel.tap()
        XCTAssertTrue(timer.waitForExistence(timeout: 3))
        XCTAssertEqual(timer.value as? String, "Off")
    }

    func testBalancedSleepOnboardingKeepsItsIntentAcrossRelaunch() {
        let app = XCUIApplication()
        app.launchArguments = launchArguments + [
            "-driftForceOnboarding", "-driftResetMix", "-driftAppearance", "light"
        ]
        app.launch()
        defer { app.terminate() }

        let sleep = app.buttons["onboarding.intent.sleep"]
        XCTAssertTrue(sleep.waitForExistence(timeout: 5))
        XCTAssertTrue(sleep.isSelected)
        app.buttons["Continue"].tap()
        let deep = app.buttons["onboarding.noise.brown"]
        let balanced = app.buttons["onboarding.noise.pink"]
        XCTAssertTrue(deep.waitForExistence(timeout: 3))
        XCTAssertTrue(deep.isSelected)
        balanced.tap()
        XCTAssertTrue(balanced.isSelected)
        XCTAssertFalse(deep.isSelected)
        app.buttons["Start listening"].tap()

        let player = app.buttons["playback.toggle"]
        XCTAssertTrue(player.waitForExistence(timeout: 4))
        XCTAssertEqual(player.value as? String, "Sleep · Balanced")
        player.tap()
        app.terminate()

        app.launchArguments = launchArguments + ["-driftAppearance", "dark"]
        app.launch()
        XCTAssertTrue(player.waitForExistence(timeout: 5))
        XCTAssertEqual(player.value as? String, "Sleep · Balanced")
        XCTAssertEqual(player.label, "Play")
    }

    func testEndTimeFadeDescriptionIgnoresPreviousCustomDuration() {
        let app = XCUIApplication()
        app.launchArguments = launchArguments + [
            "-driftSkipOnboarding", "-driftProUnlocked", "-driftResetMix", "-driftSheet", "timer"
        ]
        app.launch()
        defer { app.terminate() }

        XCTAssertTrue(app.buttons["Custom"].waitForExistence(timeout: 4))
        app.buttons["Custom"].tap()
        let customDuration = app.sliders["timer.customMinutes"]
        XCTAssertTrue(customDuration.waitForExistence(timeout: 2))
        customDuration.adjust(toNormalizedSliderPosition: 0)
        XCTAssertTrue((customDuration.value as? String)?.contains("1 min") == true)

        app.buttons["End time"].tap()
        app.buttons["timer.fade.20"].tap()

        let description = app.staticTexts["timer.description"]
        XCTAssertTrue(description.waitForExistence(timeout: 2))
        XCTAssertTrue(description.label.contains("fades for 20 min"), description.label)
    }
}
