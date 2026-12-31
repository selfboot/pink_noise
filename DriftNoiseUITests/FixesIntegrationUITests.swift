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

        addAmbient("rain", in: app)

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
        addAmbient("ocean", in: app)
        XCTAssertEqual(layerRemovalButtons(in: app).count, 3)

        let removeOcean = app.buttons["Remove Ocean Low Tide"].firstMatch
        reveal(removeOcean, in: app)
        removeOcean.tap()
        addAmbient("ocean", in: app)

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

    func testStudioSwipeAsksWhetherToKeepOrDiscardLayerEdits() {
        let app = launch(["-driftSheet", "studio"])
        let studio = app.descendants(matching: .any)["studio.screen"]
        let mute = app.buttons["studio.layer.1.mute"]
        for keep in [false, true] {
            XCTAssertTrue(mute.waitForExistence(timeout: 5))
            mute.tap()
            XCTAssertEqual(mute.label, "Unmute layer")
            let start = studio.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.04))
            let end = studio.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.86))
            start.press(forDuration: 0.1, thenDragTo: end)
            let action = app.buttons[keep ? "Keep Changes" : "Discard Changes"]
            XCTAssertTrue(action.waitForExistence(timeout: 4))
            action.tap()
            let open = app.buttons["listen.studio"]
            XCTAssertTrue(open.waitForExistence(timeout: 4))
            open.tap()
            XCTAssertTrue(mute.waitForExistence(timeout: 4))
            XCTAssertEqual(mute.label, keep ? "Unmute layer" : "Mute layer")
        }
    }

    func testStudioAuditionOnlyChangesTheChosenLayerAfterConfirmation() {
        let app = launch(["-driftSheet", "studio"])
        let first = app.buttons["studio.layer.1.source"]
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        first.tap()
        let preview = app.buttons["studio.picker.preview.noise.white"]
        XCTAssertTrue(preview.waitForExistence(timeout: 4))
        preview.tap()
        XCTAssertTrue(app.staticTexts["studio.picker.remaining"].waitForExistence(timeout: 4))
        let picker = app.descendants(matching: .any)["studio.picker"]
        picker.buttons["Cancel"].tap()
        XCTAssertTrue(first.waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["Remove Pink Noise"].exists)
        XCTAssertTrue(app.buttons["Remove Soft Rain"].exists)
        let studio = app.descendants(matching: .any)["studio.screen"]
        XCTAssertEqual(studio.buttons["playback.toggle"].firstMatch.label, "Play")
        first.tap()
        let white = app.buttons["studio.picker.option.noise.white"]
        XCTAssertTrue(white.waitForExistence(timeout: 4))
        white.tap()
        app.buttons["studio.picker.confirm"].tap()
        XCTAssertTrue(app.buttons["Remove White Noise"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["Remove Soft Rain"].exists)
        app.buttons["Cancel"].tap()
        let reopen = app.buttons["listen.studio"]
        XCTAssertTrue(reopen.waitForExistence(timeout: 4))
        reopen.tap()
        XCTAssertTrue(app.buttons["Remove Pink Noise"].waitForExistence(timeout: 4))
    }

    func testFreeStudioOnlyGatesThirdLayerWhenConfirmed() {
        let app = launch(["-driftSheet", "studio"])
        addAmbient("rain", in: app, locked: true)
        let close = app.buttons["paywall.close"]
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        close.tap()
        let studio = app.buttons["listen.studio"]
        XCTAssertTrue(studio.waitForExistence(timeout: 4))
        studio.tap()
        XCTAssertTrue(app.buttons["Remove Soft Rain"].waitForExistence(timeout: 5))
        XCTAssertEqual(layerRemovalButtons(in: app).count, 2)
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

    private func addAmbient(_ kind: String, in app: XCUIApplication, locked: Bool = false) {
        let add = app.buttons["studio.add"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        reveal(add, in: app)
        add.tap()
        let nature = app.buttons["studio.picker.jump.nature"]
        XCTAssertTrue(nature.waitForExistence(timeout: 5))
        nature.tap()
        let option = app.buttons["studio.picker.option.ambient.\(kind)"]
        XCTAssertTrue(option.waitForExistence(timeout: 4))
        option.tap()
        let confirm = app.buttons["studio.picker.confirm"]
        XCTAssertTrue(confirm.isEnabled)
        XCTAssertEqual(confirm.label, locked ? "Unlock Pro" : "Add layer")
        confirm.tap()
        if !locked {
            XCTAssertTrue(app.buttons["Remove " + (kind == "rain" ? "Soft Rain" : "Ocean Low Tide")]
                .waitForExistence(timeout: 4))
        }
    }

    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<8 where !element.isHittable { app.swipeUp() }
        XCTAssertTrue(element.isHittable)
    }
}
