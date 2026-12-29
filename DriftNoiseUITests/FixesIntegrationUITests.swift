import XCTest

final class FixesIntegrationUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testFreeStudioAddsFreeRainAndUndoCannotCreateAThirdLayer() {
        let app = launch(["-driftSheet", "studio"])
        XCTAssertTrue(app.descendants(matching: .any)["studio.screen"].waitForExistence(timeout: 5))
        let removeRain = app.buttons["Remove Soft Rain"]
        reveal(removeRain, in: app)
        removeRain.tap()

        let add = app.buttons["Add layer"]
        reveal(add, in: app)
        add.tap()

        XCTAssertTrue(app.buttons["Remove Soft Rain"].exists)
        XCTAssertFalse(app.buttons["Remove Ocean Low Tide"].exists)
        let undo = app.buttons["Undo"]
        reveal(undo, in: app)
        XCTAssertFalse(undo.isEnabled)
        XCTAssertEqual(layerRemovalButtons(in: app).count, 2)
        XCTAssertFalse(app.descendants(matching: .any)["paywall.screen"].exists)
        app.buttons["Cancel"].tap()
    }

    func testProStudioUndoCannotCreateAFourthLayer() {
        let app = launch(["-driftProUnlocked", "-driftSheet", "studio"])
        let add = app.buttons["Add layer"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        reveal(add, in: app)
        add.tap()
        XCTAssertEqual(layerRemovalButtons(in: app).count, 3)

        let removeOcean = app.buttons["Remove Ocean Low Tide"].firstMatch
        reveal(removeOcean, in: app)
        removeOcean.tap()
        reveal(add, in: app)
        add.tap()

        let undo = app.buttons["Undo"]
        reveal(undo, in: app)
        XCTAssertFalse(undo.isEnabled)
        XCTAssertEqual(layerRemovalButtons(in: app).count, 3)
        app.buttons["Cancel"].tap()
    }

    func testStudioCancelKeepsAnExplicitPause() {
        let app = launch(["-driftAutoPlay", "-driftSheet", "studio"])
        let studio = app.descendants(matching: .any)["studio.screen"]
        XCTAssertTrue(studio.waitForExistence(timeout: 5))
        let playback = studio.buttons["playback.toggle"].firstMatch
        XCTAssertTrue(playback.waitForExistence(timeout: 5))
        reveal(playback, in: app)
        XCTAssertEqual(playback.label, "Pause")
        playback.tap()
        XCTAssertEqual(playback.label, "Play")
        app.buttons["Cancel"].tap()

        let homePlayback = app.buttons["playback.toggle"].firstMatch
        XCTAssertTrue(homePlayback.waitForExistence(timeout: 3))
        XCTAssertEqual(homePlayback.label, "Play")
    }

    func testStudioShowsSelectedCharacterAndTracksAudibleLayers() {
        let app = launch(["-driftProUnlocked", "-driftSheet", "studio"])
        let studio = app.descendants(matching: .any)["studio.screen"]
        let playback = studio.buttons["playback.toggle"].firstMatch
        let volume = app.sliders["studio.masterVolume"]
        XCTAssertTrue(volume.waitForExistence(timeout: 5))
        XCTAssertTrue(volume.isHittable)
        XCTAssertTrue(playback.isHittable)

        let deep = app.buttons["studio.character.deep"]
        deep.tap()
        XCTAssertTrue(deep.isSelected)
        app.buttons["studio.layer.1.mute"].tap()
        XCTAssertEqual(app.staticTexts["studio.activeLayers"].label, "1 active layer")
        let secondMute = app.buttons["studio.layer.2.mute"]
        reveal(secondMute, in: app)
        secondMute.tap()
        XCTAssertFalse(playback.isEnabled)
        XCTAssertTrue(volume.isHittable)
        secondMute.tap()
        XCTAssertTrue(playback.isEnabled)
        app.buttons["Cancel"].tap()
    }

    func testTimerReflectsLockedFadeAndPlaybackBeforeStarting() {
        let app = launch(["-driftSheet", "timer"])
        let start = app.buttons["timer.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        let paidFade = app.buttons["timer.fade.10"]
        paidFade.tap()
        XCTAssertTrue(paidFade.isSelected)
        XCTAssertEqual(start.label, "Unlock Pro")
        app.buttons["timer.fade.5"].tap()
        XCTAssertEqual(start.label, "Play and start timer")

        let playback = app.buttons["timer.playback"]
        reveal(playback, in: app)
        playback.tap()
        XCTAssertEqual(start.label, "Start timer")
        XCTAssertFalse(app.descendants(matching: .any)["timer.active"].exists)
        playback.tap()
        XCTAssertEqual(start.label, "Play and start timer")
        app.buttons["Done"].tap()
    }

    func testLockedFadePresentsPaywallAfterTimerDismissalWithoutStartingAudio() {
        let app = launch(["-driftSheet", "timer"])
        let start = app.buttons["timer.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        app.buttons["timer.fade.10"].tap()
        XCTAssertEqual(start.label, "Unlock Pro")
        start.tap()
        let close = app.buttons["paywall.close"]
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        close.tap()
        let transport = app.buttons["playback.toggle"]
        XCTAssertTrue(transport.waitForExistence(timeout: 5))
        XCTAssertEqual(transport.label, "Play")
        app.buttons["listen.timer"].tap()
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        XCTAssertFalse(app.descendants(matching: .any)["timer.active"].exists)
    }

    func testAudioCreditsShowTheFieldSourcesAndOfflineMixDescription() {
        let app = launch(["-driftScreen", "settings"])
        let credits = app.descendants(matching: .any)["settings.audioCredits"]
        XCTAssertTrue(app.descendants(matching: .any)["settings.membership"].waitForExistence(timeout: 5))
        reveal(credits, in: app)
        credits.tap()
        let description = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "OpenAI Sound")).firstMatch
        XCTAssertTrue(description.waitForExistence(timeout: 4))
        XCTAssertTrue(app.descendants(matching: .any)["credits.rain"].exists)
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(credits.waitForExistence(timeout: 3))
    }

    private func launch(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-driftSkipOnboarding", "-driftResetMix", "-driftDisableAutoPlay",
            "-driftLanguage", "en", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
            "-drift.timer.targetWallDate", "0"
        ] + arguments
        app.launch()
        return app
    }

    private func layerRemovalButtons(in app: XCUIApplication) -> XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Remove "))
    }

    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<8 where !element.isHittable { app.swipeUp() }
        XCTAssertTrue(element.isHittable)
    }
}
