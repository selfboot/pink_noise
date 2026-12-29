import XCTest

final class PlaybackReleaseRegressionUITests: XCTestCase {
    private func launch(_ arguments: [String]) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [
            "-driftSkipOnboarding", "-driftDisableAutoPlay", "-driftDisableReviewPrompts",
            "-driftProUnlocked", "-driftLanguage", "en",
            "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
            "-drift.timer.targetWallDate", "0"
        ] + arguments
        app.launch()
        return app
    }

    func testReopeningAfterDeletingLastLayerRestoresTheActualSavedMix() {
        let app = launch(["-driftResetMix", "-driftSeedSavedScenes", "-driftScreen", "saved"])
        let rain = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "UI Test Rain")).firstMatch
        XCTAssertTrue(rain.waitForExistence(timeout: 6))
        rain.tap()
        XCTAssertTrue(app.buttons["listen.studio"].waitForExistence(timeout: 5))
        app.buttons["listen.studio"].tap()
        let remove = app.buttons["Remove Soft Rain"]
        XCTAssertTrue(remove.waitForExistence(timeout: 5))
        for _ in 0..<4 where !remove.isHittable { app.swipeUp() }
        remove.tap()
        XCTAssertFalse(app.buttons["Save"].isEnabled)
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5) || app.state == .runningBackgroundSuspended)
        app.terminate()

        let reopened = launch([])
        XCTAssertTrue(reopened.buttons["listen.studio"].waitForExistence(timeout: 5))
        XCTAssertEqual(reopened.buttons["listen.artwork"].value as? String, "UI Test Rain")
        reopened.buttons["listen.studio"].tap()
        XCTAssertTrue(reopened.buttons["Remove Soft Rain"].waitForExistence(timeout: 5))
        let count = reopened.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Remove ")).count
        XCTAssertEqual(count, 1)
    }

    func testMutedSceneCannotStartFromHomeOrTimerUntilUnmuted() {
        let app = launch(["-driftResetMix", "-driftSheet", "studio"])
        let first = app.buttons["studio.layer.1.mute"]
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        first.tap()
        let second = app.buttons["studio.layer.2.mute"]
        for _ in 0..<5 where !second.isHittable { app.swipeUp() }
        second.tap()
        XCTAssertFalse(app.descendants(matching: .any)["studio.screen"].buttons["playback.toggle"].firstMatch.isEnabled)
        app.buttons["Save"].tap()
        let save = app.buttons["Save as New"]
        XCTAssertTrue(save.waitForExistence(timeout: 4))
        save.tap()

        let timer = app.buttons["listen.timer"]
        XCTAssertTrue(timer.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["listen.artwork"].isEnabled)
        XCTAssertFalse(app.buttons["playback.toggle"].isEnabled)
        XCTAssertFalse(app.buttons["listen.playLast"].isEnabled)
        timer.tap()
        let start = app.buttons["timer.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        XCTAssertFalse(start.isEnabled)
        XCTAssertFalse(app.buttons["timer.playback"].isEnabled)
        XCTAssertFalse(app.descendants(matching: .any)["timer.active"].exists)
        app.buttons["Done"].tap()

        let studio = app.buttons["listen.studio"]
        XCTAssertTrue(studio.waitForExistence(timeout: 4))
        studio.tap()
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        first.tap()
        app.buttons["Save"].tap()
        let update = app.buttons["Update"]
        XCTAssertTrue(update.waitForExistence(timeout: 4))
        update.tap()
        XCTAssertTrue(timer.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["playback.toggle"].isEnabled)
        XCTAssertTrue(app.buttons["listen.playLast"].isEnabled)
        timer.tap()
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        XCTAssertTrue(start.isEnabled)
    }
}
