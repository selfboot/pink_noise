import XCTest
import UIKit

final class DriftNoiseUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testOnboardingCanLaunchFromACompletedInstallation() {
        let app = launch(arguments: ["-driftForceOnboarding"])
        XCTAssertTrue(element("onboarding.screen", in: app).waitForExistence(timeout: 4))
    }

    func testFrenchOnboardingStacksChoicesAndSelectsOneAtLargeTextSizes() {
        let app = launch(arguments: [
            "-driftForceOnboarding", "-driftLanguage", "fr",
            "-UIPreferredContentSizeCategoryName", UIContentSizeCategory.accessibilityExtraExtraExtraLarge.rawValue
        ])
        let sleep = app.buttons["onboarding.intent.sleep"]
        let focus = app.buttons["onboarding.intent.focus"]
        let travel = app.buttons["onboarding.intent.travel"]
        XCTAssertTrue(sleep.waitForExistence(timeout: 4))
        XCTAssertTrue(sleep.isSelected)
        XCTAssertFalse(focus.isSelected)
        XCTAssertEqual(focus.label, "Concentration")
        XCTAssertLessThan(sleep.frame.maxY, focus.frame.minY)
        XCTAssertLessThan(focus.frame.maxY, travel.frame.minY)

        for _ in 0..<4 where !focus.isHittable { app.swipeUp() }
        XCTAssertTrue(focus.isHittable)
        focus.tap()
        XCTAssertTrue(focus.isSelected)
        XCTAssertFalse(sleep.isSelected)
        XCTAssertFalse(travel.isSelected)
        attachScreenshot(app, name: "onboarding-fr-large-text")

        let next = app.buttons["Continuer"]
        for _ in 0..<4 where !next.isHittable { app.swipeUp() }
        XCTAssertTrue(next.isHittable)
        next.tap()
        XCTAssertTrue(app.buttons["Commencer l’écoute"].waitForExistence(timeout: 3))
    }

    func testOnboardingPreviewStartsWithoutAudioError() {
        let app = launch(arguments: ["-driftForceOnboarding"])
        XCTAssertTrue(app.buttons["Continue"].waitForExistence(timeout: 4))

        app.buttons["Continue"].tap()

        XCTAssertTrue(app.buttons["Start listening"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["Retry"].waitForExistence(timeout: 2))

        app.buttons["Start listening"].tap()
        XCTAssertTrue(element("listen.screen", in: app).waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["Retry"].exists)
    }

    func testMainTabsRemainReachable() {
        let app = launch(arguments: ["-driftSkipOnboarding", "-driftAppearance", "light"])
        XCTAssertTrue(element("listen.screen", in: app).waitForExistence(timeout: 4))

        let listenTab = app.buttons["tab.listen"]
        let soundsTab = app.buttons["tab.sounds"]
        let playback = element("playback.toggle", in: app)
        let savedTab = app.buttons["tab.saved"]
        let settingsTab = app.buttons["tab.settings"]
        XCTAssertTrue(settingsTab.exists)
        XCTAssertLessThan(listenTab.frame.midX, soundsTab.frame.midX)
        XCTAssertLessThan(soundsTab.frame.midX, playback.frame.midX)
        XCTAssertLessThan(playback.frame.midX, savedTab.frame.midX)
        XCTAssertLessThan(savedTab.frame.midX, settingsTab.frame.midX)
        XCTAssertEqual(listenTab.frame.midY, soundsTab.frame.midY, accuracy: 1)
        XCTAssertEqual(soundsTab.frame.midY, savedTab.frame.midY, accuracy: 1)
        XCTAssertEqual(savedTab.frame.midY, settingsTab.frame.midY, accuracy: 1)
        XCTAssertEqual(playback.frame.midX, app.windows.firstMatch.frame.midX, accuracy: 2)
        XCTAssertLessThan(playback.frame.maxY, listenTab.frame.minY)
        XCTAssertGreaterThanOrEqual(playback.frame.width, 64)
        XCTAssertTrue(playback.isHittable)
        XCTAssertFalse(app.buttons["miniPlayer.listen"].exists)
        XCTAssertEqual(app.buttons.matching(identifier: "playback.toggle").count, 1)
        XCTAssertEqual(playback.staticTexts.count, 0)
        let navigationAttachment = XCTAttachment(screenshot: app.screenshot())
        navigationAttachment.name = "listen-transport-above-four-tabs"
        navigationAttachment.lifetime = .keepAlways
        add(navigationAttachment)

        XCTAssertFalse(app.navigationBars.firstMatch.exists)
        attachScreenshot(app, name: "tabs-listen")

        soundsTab.tap()
        XCTAssertTrue(element("sounds.screen", in: app).waitForExistence(timeout: 2))
        let miniPlayer = app.buttons["miniPlayer.listen"]
        XCTAssertTrue(miniPlayer.isHittable)
        XCTAssertTrue(app.buttons["sounds.studio"].isHittable)
        XCTAssertFalse(app.buttons["miniPlayer.studio"].exists)
        XCTAssertTrue(playback.isHittable)
        XCTAssertLessThan(playback.frame.maxY, soundsTab.frame.minY)
        XCTAssertEqual(app.buttons.matching(identifier: "playback.toggle").count, 1)
        XCTAssertFalse(app.navigationBars.firstMatch.exists)
        attachScreenshot(app, name: "tabs-sounds")
        app.swipeUp()
        XCTAssertTrue(element("sounds.jump.all", in: app).isHittable)

        savedTab.tap()
        XCTAssertTrue(element("saved.screen", in: app).waitForExistence(timeout: 2))
        XCTAssertTrue(app.buttons["miniPlayer.studio"].isHittable)
        XCTAssertFalse(app.navigationBars.firstMatch.exists)
        attachScreenshot(app, name: "tabs-saved")

        settingsTab.tap()
        XCTAssertTrue(element("settings.screen", in: app).waitForExistence(timeout: 2))
        XCTAssertFalse(app.navigationBars.firstMatch.exists)
        attachScreenshot(app, name: "tabs-settings")

        listenTab.tap()
        XCTAssertTrue(element("playback.toggle", in: app).exists)
    }

    func testSavedScenesSupportSwipeAndLongPressDeletion() {
        let app = launch(arguments: [
            "-driftSkipOnboarding",
            "-driftSeedSavedScenes",
            "-driftScreen", "saved"
        ])
        XCTAssertTrue(element("saved.screen", in: app).waitForExistence(timeout: 4))

        let rows = app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH %@", "saved.scene.")
        )
        XCTAssertEqual(rows.count, 2)

        let pinkTitle = app.staticTexts["UI Test Pink"]
        let rainTitle = app.staticTexts["UI Test Rain"]
        XCTAssertTrue(pinkTitle.exists)
        XCTAssertTrue(rainTitle.exists)
        let firstTitle = pinkTitle.frame.minY < rainTitle.frame.minY ? pinkTitle : rainTitle
        let titleMinXBeforeSwipe = firstTitle.frame.minX

        rows.firstMatch.swipeLeft()
        XCTAssertLessThan(firstTitle.frame.minX, titleMinXBeforeSwipe - 20)
        let swipeAttachment = XCTAttachment(screenshot: app.screenshot())
        swipeAttachment.name = "saved-scene-swiped-left"
        swipeAttachment.lifetime = .keepAlways
        add(swipeAttachment)
        let deleteButtons = app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH %@", "saved.delete.")
        )
        let revealedDelete = deleteButtons.allElementsBoundByIndex.first(where: \.isHittable)
        XCTAssertNotNil(revealedDelete)
        revealedDelete?.tap()
        let deleteAlert = app.alerts["Delete this scene?"]
        XCTAssertTrue(deleteAlert.waitForExistence(timeout: 2))
        let alertAttachment = XCTAttachment(screenshot: app.screenshot())
        alertAttachment.name = "saved-scene-delete-alert"
        alertAttachment.lifetime = .keepAlways
        add(alertAttachment)
        let confirmDelete = deleteAlert.buttons["Delete scene"]
        XCTAssertTrue(confirmDelete.waitForExistence(timeout: 2))
        confirmDelete.tap()
        XCTAssertTrue(waitForCount(rows, toEqual: 1, timeout: 3))

        rows.firstMatch.press(forDuration: 1.0)
        guard let menuDelete = app.buttons.matching(identifier: "Delete").allElementsBoundByIndex.last else {
            return XCTFail("Long-press menu did not expose Delete")
        }
        XCTAssertTrue(menuDelete.waitForExistence(timeout: 2))
        menuDelete.tap()
        XCTAssertTrue(deleteAlert.waitForExistence(timeout: 2))
        XCTAssertTrue(confirmDelete.waitForExistence(timeout: 2))
        confirmDelete.tap()
        let emptyTitle = app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS[c] %@", "save your first scene")
        ).firstMatch
        XCTAssertTrue(emptyTitle.waitForExistence(timeout: 3))
    }

    func testSavedScenesKeepAnAddSceneEntryWhenScenesAlreadyExist() {
        let app = launch(arguments: [
            "-driftSkipOnboarding",
            "-driftProUnlocked",
            "-driftSeedSavedScenes",
            "-driftScreen", "saved"
        ])

        XCTAssertTrue(element("saved.screen", in: app).waitForExistence(timeout: 4))
        let addScene = app.buttons["saved.addScene"]
        XCTAssertTrue(addScene.waitForExistence(timeout: 2))
        addScene.tap()
        XCTAssertTrue(element("studio.screen", in: app).waitForExistence(timeout: 3))
    }

    private func waitForCount(
        _ query: XCUIElementQuery,
        toEqual expectedCount: Int,
        timeout: TimeInterval
    ) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if query.count == expectedCount { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        } while Date() < deadline
        return query.count == expectedCount
    }

    func testDuplicateAmbientSavedSceneCanPlayAndSurviveRelaunch() {
        let app = launch(arguments: [
            "-driftSkipOnboarding",
            "-driftResetMix",
            "-driftSeedDuplicateAmbientScene",
            "-driftScreen", "saved"
        ])
        let duplicateScene = app.buttons.matching(
            NSPredicate(format: "label CONTAINS %@", "UI Test Duplicate Rain")
        ).firstMatch
        XCTAssertTrue(duplicateScene.waitForExistence(timeout: 4))
        duplicateScene.tap()
        XCTAssertTrue(element("listen.screen", in: app).waitForExistence(timeout: 4))
        app.terminate()

        let relaunched = launch(arguments: [
            "-driftSkipOnboarding",
            "-driftScreen", "saved"
        ])
        XCTAssertTrue(element("saved.screen", in: relaunched).waitForExistence(timeout: 4))
        relaunched.terminate()

        let cleanup = launch(arguments: ["-driftSkipOnboarding", "-driftResetMix"])
        XCTAssertTrue(element("listen.screen", in: cleanup).waitForExistence(timeout: 4))
    }

    func testArtworkTogglesPlaybackAndResumesAfterChangingTabs() {
        let app = launch(arguments: ["-driftSkipOnboarding", "-driftDisableAutoPlay", "-driftResetMix"])
        let artwork = app.buttons["listen.artwork"]
        XCTAssertTrue(artwork.waitForExistence(timeout: 4))
        XCTAssertEqual(artwork.label, "Play")
        artwork.tap()
        XCTAssertEqual(app.buttons["playback.toggle"].label, "Pause")
        app.buttons["tab.sounds"].tap()
        app.buttons["tab.listen"].tap()
        XCTAssertTrue(artwork.waitForExistence(timeout: 3))
        XCTAssertEqual(artwork.label, "Pause")
        artwork.tap()
        XCTAssertEqual(app.buttons["playback.toggle"].label, "Play")
    }

    func testListenTransportAndSecondaryActions() {
        let app = launch(arguments: ["-driftSkipOnboarding"])
        XCTAssertTrue(element("listen.screen", in: app).waitForExistence(timeout: 4))

        let timer = element("listen.timer", in: app)
        let studio = element("listen.studio", in: app)
        let airPlay = element("listen.airplay", in: app)
        XCTAssertTrue(timer.exists)
        XCTAssertTrue(studio.exists)
        XCTAssertTrue(airPlay.exists)
        XCTAssertEqual(timer.frame.minY, studio.frame.minY, accuracy: 1)
        XCTAssertEqual(timer.frame.height, studio.frame.height, accuracy: 1)
        let play = app.buttons["playback.toggle"]
        XCTAssertEqual(timer.frame.midY, play.frame.midY, accuracy: 1)
        XCTAssertLessThan(timer.frame.maxX, play.frame.minX)
        XCTAssertLessThan(play.frame.maxX, studio.frame.minX)
        XCTAssertLessThan(airPlay.frame.maxY, play.frame.minY)
        XCTAssertTrue(app.buttons["listen.save"].isHittable)

        XCTAssertTrue(element("listen.character.deep", in: app).exists)
        XCTAssertTrue(element("listen.character.natural", in: app).exists)
        XCTAssertTrue(element("listen.character.clear", in: app).exists)
        XCTAssertTrue(element("listen.playLast", in: app).exists)
        XCTAssertTrue(app.sliders["listen.masterVolume"].isHittable)
        let more = app.buttons["listen.more"]
        more.tap()
        let library = app.buttons["Open sound library"]
        XCTAssertTrue(library.isHittable)
        XCTAssertTrue(app.buttons["recommendation.deepRest"].isHittable)
        XCTAssertEqual(more.label, "Back to player")
        more.tap()
        XCTAssertTrue(app.buttons["listen.save"].isHittable)
        XCTAssertEqual(more.label, "Tone and recommendations")
        more.tap()
        // Wait for the second animated scroll to finish before tapping its destination.
        let expanded = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label == %@", "Back to player"), object: more
        )
        wait(for: [expanded], timeout: 3)
        XCTAssertTrue(library.isHittable)
        library.tap()
        XCTAssertTrue(element("sounds.screen", in: app).waitForExistence(timeout: 3))
    }

    func testListenHeartOpensSaveDialogWithoutLeavingPlayer() {
        let app = launch(arguments: ["-driftSkipOnboarding", "-driftResetMix", "-driftProUnlocked"])
        let heart = app.buttons["listen.save"]
        XCTAssertTrue(heart.waitForExistence(timeout: 5))
        heart.tap()
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.buttons["Save as New"].waitForExistence(timeout: 3))
        alert.buttons["Cancel"].tap()
        XCTAssertTrue(heart.waitForExistence(timeout: 3))
        XCTAssertFalse(element("studio.screen", in: app).exists)
    }

    func testListenHeartSavesTheMixAndMiniPlayerReturnsToIt() {
        let app = launch(arguments: [
            "-driftSkipOnboarding", "-driftResetMix", "-driftProUnlocked", "-driftDisableAutoPlay"
        ])
        let heart = app.buttons["listen.save"]
        XCTAssertTrue(heart.waitForExistence(timeout: 5))
        heart.tap()
        let alert = app.alerts.firstMatch
        let name = alert.textFields.firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 3))
        name.tap()
        name.typeText("Rain at dusk")
        alert.buttons["Save as New"].tap()
        let savedArtwork = app.buttons.matching(
            NSPredicate(format: "identifier == %@ AND value == %@", "listen.artwork", "Rain at dusk")
        ).firstMatch
        XCTAssertTrue(savedArtwork.waitForExistence(timeout: 3))
        app.buttons["tab.saved"].tap()
        let scene = element("saved.screen", in: app).buttons.matching(
            NSPredicate(format: "label CONTAINS %@", "Rain at dusk")
        ).firstMatch
        XCTAssertTrue(scene.waitForExistence(timeout: 3))
        XCTAssertTrue(scene.isSelected)
        XCTAssertEqual(scene.value as? String, "Paused")
        app.buttons["playback.toggle"].tap()
        XCTAssertEqual(scene.value as? String, "Playing")
        app.buttons["playback.toggle"].tap()
        app.buttons["miniPlayer.listen"].tap()
        XCTAssertTrue(heart.waitForExistence(timeout: 3))
        heart.tap()
        XCTAssertTrue(alert.buttons["Update"].waitForExistence(timeout: 3))
        alert.buttons["Cancel"].tap()
    }

    func testLibraryReplayPreservesSavedSceneAndArtworkPlaybackState() {
        let app = launch(arguments: [
            "-driftSkipOnboarding", "-driftResetMix", "-driftDisableAutoPlay",
            "-driftSeedSavedScenes", "-driftScreen", "saved"
        ])
        let scene = app.buttons.matching(
            NSPredicate(format: "label CONTAINS %@", "UI Test Pink")
        ).firstMatch
        XCTAssertTrue(scene.waitForExistence(timeout: 4))
        scene.tap()
        let artwork = app.buttons["listen.artwork"]
        XCTAssertTrue(artwork.waitForExistence(timeout: 3))
        XCTAssertEqual(artwork.label, "Pause")
        artwork.tap()
        XCTAssertEqual(app.buttons["playback.toggle"].label, "Play")

        app.buttons["tab.sounds"].tap()
        let pink = app.buttons["sound.noise.pink"]
        XCTAssertTrue(pink.waitForExistence(timeout: 3))
        XCTAssertEqual(pink.value as? String, "Selected")
        pink.tap()
        XCTAssertEqual(pink.value as? String, "Playing")
        app.buttons["sound.noise.green"].tap()
        XCTAssertEqual(pink.value as? String, "Not selected")
        pink.tap()
        XCTAssertEqual(pink.value as? String, "Playing")
        app.buttons["tab.listen"].tap()
        XCTAssertTrue(artwork.waitForExistence(timeout: 3))
        XCTAssertEqual(artwork.value as? String, "UI Test Pink")
        artwork.tap()
    }

    func testPlayLastStartsPlaybackAndDefaultTimer() {
        let app = launch(arguments: [
            "-driftSkipOnboarding",
            "-driftProUnlocked",
            "-driftResetMix",
            "-driftResetTimerRoutine"
        ])
        let playLast = element("listen.playLast", in: app)
        XCTAssertTrue(playLast.waitForExistence(timeout: 4))
        playLast.tap()

        let playback = element("playback.toggle", in: app)
        XCTAssertTrue(playback.waitForExistence(timeout: 2))
        XCTAssertEqual(playback.label, "Pause")

        let timer = element("listen.timer", in: app)
        XCTAssertTrue(timer.exists)
        timer.tap()
        XCTAssertTrue(element("timer.screen", in: app).waitForExistence(timeout: 2))
        XCTAssertTrue(element("timer.active", in: app).exists)
    }

    func testListenQuickControlsRemainReachableAtAccessibilityXXXL() {
        let app = launch(arguments: [
            "-driftSkipOnboarding",
            "-driftProUnlocked",
            "-UIPreferredContentSizeCategoryName",
            UIContentSizeCategory.accessibilityExtraExtraExtraLarge.rawValue
        ])
        XCTAssertTrue(element("listen.screen", in: app).waitForExistence(timeout: 4))

        let controls = [
            element("listen.character.deep", in: app),
            element("listen.character.natural", in: app),
            element("listen.character.clear", in: app),
            element("listen.playLast", in: app)
        ]
        XCTAssertGreaterThan(controls[1].frame.minY, controls[0].frame.maxY,
                             "Accessibility text size must activate the vertical control layout")
        for control in controls {
            for _ in 0..<5 where !control.isHittable {
                app.swipeUp()
            }
            XCTAssertTrue(control.isHittable, "\(control.identifier) is not reachable at Accessibility XXXL")
            XCTAssertGreaterThanOrEqual(control.frame.minX, app.windows.firstMatch.frame.minX)
            XCTAssertLessThanOrEqual(control.frame.maxX, app.windows.firstMatch.frame.maxX)
        }

        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "listen-accessibility-xxxl-quick-controls"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testPlaybackStateSurvivesBackgroundAndForeground() {
        let app = launch(arguments: [
            "-driftSkipOnboarding",
            "-driftResetMix"
        ])
        let playback = element("playback.toggle", in: app)
        XCTAssertTrue(playback.waitForExistence(timeout: 4))
        playback.tap()
        XCTAssertEqual(playback.label, "Pause")
        XCTAssertFalse(app.buttons["Retry"].exists)

        XCUIDevice.shared.press(.home)
        sleep(2)
        app.activate()

        XCTAssertTrue(element("listen.screen", in: app).waitForExistence(timeout: 4))
        XCTAssertEqual(playback.label, "Pause")
        XCTAssertFalse(app.buttons["Retry"].exists)
    }

    func testActiveTimerRestoresAfterAppRelaunch() {
        let firstLaunch = launch(arguments: [
            "-driftSkipOnboarding",
            "-driftProUnlocked",
            "-driftResetMix",
            "-driftResetTimerRoutine"
        ])
        let playLast = element("listen.playLast", in: firstLaunch)
        XCTAssertTrue(playLast.waitForExistence(timeout: 4))
        playLast.tap()
        XCTAssertEqual(element("playback.toggle", in: firstLaunch).label, "Pause")
        firstLaunch.terminate()

        let relaunched = launch(arguments: [
            "-driftSkipOnboarding",
            "-driftProUnlocked"
        ])
        XCTAssertTrue(element("listen.screen", in: relaunched).waitForExistence(timeout: 4))
        element("listen.timer", in: relaunched).tap()
        XCTAssertTrue(element("timer.screen", in: relaunched).waitForExistence(timeout: 2))
        XCTAssertTrue(element("timer.active", in: relaunched).exists)
        relaunched.buttons["timer.cancel"].tap()
    }

    func testProSoundCharacterControlsAreReachableAndKeepStudioStable() {
        let app = launch(arguments: [
            "-driftSkipOnboarding",
            "-driftProUnlocked",
            "-driftSheet", "studio"
        ])

        let deep = app.buttons["studio.character.deep"]
        let natural = app.buttons["studio.character.natural"]
        let clear = app.buttons["studio.character.clear"]
        XCTAssertTrue(deep.waitForExistence(timeout: 4))
        XCTAssertTrue(natural.exists)
        XCTAssertTrue(clear.exists)

        deep.tap()
        clear.tap()
        natural.tap()

        XCTAssertTrue(deep.exists)
        XCTAssertTrue(app.buttons["Save"].exists)
        XCTAssertTrue(app.buttons["Cancel"].exists)
    }

    func testSoundCardsAndLanguageSettingAreReachable() {
        let sounds = launch(arguments: ["-driftSkipOnboarding", "-driftScreen", "sounds"])
        XCTAssertTrue(element("sound.noise.pink", in: sounds).waitForExistence(timeout: 4))
        XCTAssertTrue(element("sound.noise.green", in: sounds).exists)
        sounds.terminate()

        let settings = launch(arguments: ["-driftSkipOnboarding", "-driftSheet", "settings"])
        let language = element("settings.language", in: settings)
        for _ in 0..<5 where !language.isHittable { settings.swipeUp() }
        XCTAssertTrue(language.waitForExistence(timeout: 4))
        language.tap()
        XCTAssertTrue(settings.buttons["Simplified Chinese"].waitForExistence(timeout: 2))
        for languageName in ["French", "German", "Spanish", "Japanese", "Korean", "Traditional Chinese"] {
            XCTAssertTrue(settings.buttons[languageName].exists, languageName)
        }
        settings.buttons["Simplified Chinese"].tap()
        XCTAssertTrue(settings.staticTexts["语言"].waitForExistence(timeout: 8))
    }

    func testSoundLibraryUsesSelectedLanguageOnAnEnglishDevice() {
        let examples = [
            ("fr", "Bibliothèque de sons", "Bruit rose"),
            ("de", "Klangbibliothek", "Rosa Rauschen"),
            ("es", "Biblioteca de sonidos", "Ruido rosa"),
            ("ja", "サウンドライブラリ", "ピンクノイズ"),
            ("ko", "사운드 라이브러리", "핑크 노이즈"),
            ("zh-Hant", "聲音庫", "粉紅噪音")
        ]
        for (language, heading, sound) in examples {
            let app = launch(arguments: [
                "-driftSkipOnboarding", "-driftDisableAutoPlay",
                "-driftScreen", "sounds", "-driftLanguage", language
            ])
            XCTAssertTrue(app.staticTexts[heading].waitForExistence(timeout: 4), language)
            let pink = app.buttons["sound.noise.pink"]
            XCTAssertTrue(pink.label.contains(sound), "\(language): \(pink.label)")
            attachScreenshot(app, name: "sounds-\(language)")
            app.terminate()
        }
    }

    func testUnifiedSoundLibraryUsesQuickJumpsWithoutHidingCategories() {
        let app = launch(arguments: [
            "-driftSkipOnboarding",
            "-driftResetMix",
            "-driftScreen", "sounds"
        ])
        let pink = app.buttons["sound.noise.pink"]
        let rain = app.buttons["sound.ambient.rain"]
        let airConditioner = app.buttons["sound.ambient.air_conditioner"]
        XCTAssertTrue(pink.waitForExistence(timeout: 4))
        XCTAssertTrue(element("sounds.jump.all", in: app).isSelected)

        func assertVisibleHeading(_ section: String, above card: XCUIElement) {
            let heading = element("sounds.section.\(section)", in: app)
            XCTAssertTrue(heading.exists)
            XCTAssertTrue(element("sounds.jump.\(section)", in: app).isSelected)
            XCTAssertGreaterThanOrEqual(heading.frame.minY, element("sounds.screen", in: app).frame.minY - 1)
            XCTAssertLessThanOrEqual(heading.frame.maxY, card.frame.minY + 1)
        }

        element("sounds.jump.nature", in: app).tap()
        XCTAssertTrue(rain.waitForExistence(timeout: 3))
        XCTAssertTrue(rain.isHittable)
        assertVisibleHeading("nature", above: rain)
        XCTAssertTrue(element("sounds.jump.noise", in: app).exists)

        element("sounds.jump.places", in: app).tap()
        XCTAssertTrue(airConditioner.waitForExistence(timeout: 3))
        XCTAssertTrue(airConditioner.isHittable)
        assertVisibleHeading("places", above: airConditioner)
        XCTAssertTrue(element("sounds.jump.nature", in: app).exists)
        let placesAttachment = XCTAttachment(screenshot: app.screenshot())
        placesAttachment.name = "sounds-unified-library-places-jump"
        placesAttachment.lifetime = .keepAlways
        add(placesAttachment)

        element("sounds.jump.all", in: app).tap()
        XCTAssertTrue(pink.waitForExistence(timeout: 3))
        XCTAssertTrue(pink.isHittable)
        XCTAssertTrue(element("sounds.jump.all", in: app).isSelected)
    }

    func testSwitchingFromChineseToEnglishLocalizesPrimaryScreens() {
        let app = launch(arguments: [
            "-driftSkipOnboarding",
            "-driftLanguage", "zh-Hans",
            "-driftSheet", "settings"
        ])
        XCTAssertTrue(app.staticTexts["播放"].waitForExistence(timeout: 4))
        let language = element("settings.language", in: app)
        for _ in 0..<5 where !language.isHittable { app.swipeUp() }
        XCTAssertTrue(app.staticTexts["语言"].exists)
        language.tap()
        XCTAssertTrue(app.buttons["英语"].waitForExistence(timeout: 2))
        app.buttons["英语"].tap()

        for _ in 0..<5 where !language.isHittable { app.swipeUp() }
        XCTAssertTrue(app.staticTexts["Language"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Experience"].exists)
        let feedback = element("settings.feedback", in: app)
        for _ in 0..<5 where !feedback.isHittable { app.swipeUp() }
        XCTAssertTrue(element("settings.rateApp", in: app).exists)
        XCTAssertFalse(app.staticTexts["Audio & Privacy"].exists)
        XCTAssertFalse(app.staticTexts["Diagnostics"].exists)
        for _ in 0..<5 where !element("settings.membership", in: app).isHittable { app.swipeDown() }
        XCTAssertTrue(element("settings.restore", in: app).exists)
        XCTAssertTrue(app.staticTexts["Playback"].waitForExistence(timeout: 3))

        app.buttons["Done"].tap()
        XCTAssertTrue(element("listen.screen", in: app).waitForExistence(timeout: 3))
        app.buttons["tab.sounds"].tap()
        XCTAssertTrue(app.staticTexts["Sounds"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Noise Colors"].exists)
        XCTAssertTrue(app.buttons["Nature"].exists)
        XCTAssertTrue(app.buttons["Places"].exists)
        let pink = app.buttons["sound.noise.pink"]
        XCTAssertTrue(pink.waitForExistence(timeout: 3))
        XCTAssertTrue(pink.label.contains("Pink Noise"), pink.label)
        XCTAssertTrue(pink.label.contains("Soft & balanced"), pink.label)
    }

    func testNoiseCardsAdaptToDarkAppearanceAndLargeText() {
        for size in [UIContentSizeCategory.large, .accessibilityLarge] {
            let app = launch(arguments: [
                "-driftSkipOnboarding", "-driftDisableAutoPlay", "-driftProUnlocked",
                "-driftScreen", "sounds", "-driftLanguage", "zh-Hans",
                "-driftAppearance", "dark",
                "-UIPreferredContentSizeCategoryName", size.rawValue
            ])
            let white = app.buttons["sound.noise.white"]
            let pink = app.buttons["sound.noise.pink"]
            XCTAssertTrue(white.waitForExistence(timeout: 4))
            XCTAssertTrue(pink.waitForExistence(timeout: 3))
            XCTAssertTrue(pink.label.contains("粉红噪音"), pink.label)
            XCTAssertTrue(pink.label.contains("柔和均衡"), pink.label)
            if size == .large {
                XCTAssertEqual(white.frame.minY, pink.frame.minY, accuracy: 1)
                XCTAssertLessThan(white.frame.maxX, pink.frame.minX)
                XCTAssertEqual(white.frame.height, pink.frame.height, accuracy: 2)
                XCTAssertGreaterThanOrEqual(pink.frame.height, 88)
                XCTAssertLessThan(pink.frame.height, 130)
            } else {
                XCTAssertLessThan(white.frame.maxY, pink.frame.minY)
                XCTAssertEqual(white.frame.minX, pink.frame.minX, accuracy: 1)
            }
            attachScreenshot(app, name: size == .large ? "noise-dark" : "noise-dark-large-text")
            app.terminate()
        }
    }

    func testAmbientSceneCardsAndSettingsRowsAreAligned() {
        let sounds = launch(arguments: [
            "-driftSkipOnboarding",
            "-driftProUnlocked",
            "-driftScreen", "sounds",
            "-driftSoundsNature",
            "-UIPreferredContentSizeCategoryName", UIContentSizeCategory.large.rawValue
        ])
        let rain = sounds.buttons["sound.ambient.rain"]
        let ocean = sounds.buttons["sound.ambient.ocean"]
        XCTAssertTrue(rain.waitForExistence(timeout: 4))
        XCTAssertTrue(ocean.exists)
        XCTAssertEqual(rain.frame.minY, ocean.frame.minY, accuracy: 1)
        XCTAssertEqual(rain.frame.width, ocean.frame.width, accuracy: 1)
        XCTAssertEqual(rain.frame.height, ocean.frame.height, accuracy: 2)
        XCTAssertLessThan(rain.frame.maxX, ocean.frame.minX)
        XCTAssertGreaterThanOrEqual(rain.frame.height, 100)
        XCTAssertLessThan(rain.frame.height, 140)
        XCTAssertTrue(rain.label.contains("Fine, steady rainfall"), rain.label)
        ocean.tap()
        XCTAssertEqual(ocean.value as? String, "Playing")
        XCTAssertEqual(rain.value as? String, "Not selected")
        sounds.terminate()

        let settings = launch(arguments: ["-driftSkipOnboarding", "-driftSheet", "settings"])
        XCTAssertTrue(element("settings.screen", in: settings).waitForExistence(timeout: 4))
        let membership = element("settings.membership", in: settings)
        let restore = element("settings.restore", in: settings)
        XCTAssertTrue(membership.isHittable)
        XCTAssertTrue(restore.isHittable)
        XCTAssertLessThanOrEqual(membership.frame.maxY, restore.frame.minY)
        XCTAssertLessThan(restore.frame.maxY, settings.staticTexts["Playback"].frame.minY)
        XCTAssertEqual(settings.staticTexts["Pink Noise Pro"].frame.minX,
                       settings.staticTexts["Restore Purchases"].frame.minX, accuracy: 1)
    }

    func testSettingsAboutOpensFeedbackAndKeepsDraftWhenEmailIsCancelled() {
        let app = launch(arguments: ["-driftSkipOnboarding", "-driftScreen", "settings"])
        XCTAssertTrue(element("settings.membership", in: app).waitForExistence(timeout: 4))
        let feedback = element("settings.feedback", in: app)
        for _ in 0..<5 where !feedback.isHittable { app.swipeUp() }
        XCTAssertTrue(feedback.isHittable)
        XCTAssertTrue(element("settings.rateApp", in: app).isHittable)
        XCTAssertFalse(element("settings.exportDiagnostics", in: app).exists)
        XCTAssertFalse(element("settings.privacy", in: app).exists)
        let aboutAttachment = XCTAttachment(screenshot: app.screenshot())
        aboutAttachment.name = "settings-about"
        aboutAttachment.lifetime = .keepAlways
        add(aboutAttachment)

        feedback.tap()
        XCTAssertTrue(element("feedback.screen", in: app).waitForExistence(timeout: 3))
        let emptyAttachment = XCTAttachment(screenshot: app.screenshot())
        emptyAttachment.name = "feedback-empty-form"
        emptyAttachment.lifetime = .keepAlways
        add(emptyAttachment)
        let send = element("feedback.send", in: app)
        let summary = element("feedback.summary", in: app)
        XCTAssertTrue(summary.isHittable)
        summary.tap()
        summary.typeText("A quieter start & fade")
        app.buttons["feedback.keyboardDone"].tap()
        let type = element("feedback.type", in: app)
        for _ in 0..<4 where !type.isHittable || type.frame.minY < app.navigationBars["Feedback"].frame.maxY {
            app.swipeDown()
        }
        type.tap()
        app.buttons["Feature request"].tap()
        for _ in 0..<4 where !send.isHittable { app.swipeUp() }
        XCTAssertTrue(send.isEnabled)
        send.tap()
        XCTAssertTrue(app.buttons["Copy feedback"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Open in email app"].exists)
        let fallbackAttachment = XCTAttachment(screenshot: app.screenshot())
        fallbackAttachment.name = "feedback-mail-fallback"
        fallbackAttachment.lifetime = .keepAlways
        add(fallbackAttachment)
        let cancelFallback = app.buttons.matching(NSPredicate(format: "label == %@", "Cancel"))
            .allElementsBoundByIndex.first { $0.isHittable && $0.identifier != "feedback.close" }
        if let cancelFallback {
            cancelFallback.tap()
        } else {
            // iOS 26 presents this as a popover with outside-tap dismissal.
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.9)).tap()
        }
        for _ in 0..<4 where !summary.isHittable { app.swipeDown() }
        XCTAssertEqual(summary.value as? String, "A quieter start & fade")
        for _ in 0..<4 where !send.isHittable { app.swipeUp() }
        send.tap()
        app.buttons["Copy feedback"].tap()
        XCTAssertTrue(app.alerts["Feedback copied"].waitForExistence(timeout: 3))
        app.alerts["Feedback copied"].buttons["OK"].tap()
        for _ in 0..<4 where !summary.isHittable { app.swipeDown() }
        XCTAssertEqual(summary.value as? String, "A quieter start & fade")
        app.buttons["feedback.close"].tap()
        XCTAssertTrue(feedback.waitForExistence(timeout: 3))
    }

    func testFeedbackRequiresSummaryAndKeepsDetailsAcrossTabs() {
        let app = launch(arguments: [
            "-driftSkipOnboarding", "-driftScreen", "settings", "-driftAppearance", "dark"
        ])
        let feedback = element("settings.feedback", in: app)
        func openFeedback() {
            XCTAssertTrue(element("settings.membership", in: app).waitForExistence(timeout: 4))
            for _ in 0..<5 where !feedback.isHittable { app.swipeUp() }
            feedback.tap()
            XCTAssertTrue(element("feedback.screen", in: app).waitForExistence(timeout: 3))
        }
        openFeedback()
        let details = element("feedback.details", in: app)
        details.tap()
        details.typeText("Please keep my draft")
        app.buttons["feedback.keyboardDone"].tap()
        let send = app.buttons["feedback.send"]
        XCTAssertFalse(send.isEnabled)
        XCTAssertTrue(app.staticTexts["Add a summary to send your feedback."].exists)
        app.buttons["feedback.close"].tap()
        app.buttons["tab.listen"].tap()
        app.buttons["tab.settings"].tap()
        openFeedback()
        XCTAssertEqual(details.value as? String, "Please keep my draft")
        let summary = element("feedback.summary", in: app)
        summary.tap()
        summary.typeText("Playback")
        app.buttons["feedback.keyboardDone"].tap()
        XCTAssertTrue(send.isEnabled)
        XCTAssertLessThan(send.frame.maxY, app.windows.firstMatch.frame.maxY)
        app.buttons["feedback.discard"].tap()
        let discard = app.buttons.matching(
            NSPredicate(format: "label == %@ AND identifier != %@", "Discard draft", "feedback.discard")
        ).firstMatch
        XCTAssertTrue(discard.waitForExistence(timeout: 2))
        discard.tap()
        XCTAssertFalse(send.isEnabled)
    }

    func testSettingsAndFeedbackSupportAppearanceLanguageAndLargeText() {
        let variants: [(String, String, Bool)] = [
            ("zh-Hans", "light", false), ("en", "dark", false), ("en", "light", true)
        ]
        for (language, appearance, largeText) in variants {
            var arguments = ["-driftSkipOnboarding", "-driftScreen", "settings",
                             "-driftLanguage", language, "-driftAppearance", appearance]
            if largeText {
                arguments += ["-UIPreferredContentSizeCategoryName",
                              UIContentSizeCategory.accessibilityExtraExtraExtraLarge.rawValue]
            }
            if appearance == "dark" { arguments += ["-driftProUnlocked"] }
            let app = launch(arguments: arguments)
            let prefix = "settings-\(language)-\(appearance)\(largeText ? "-xxxl" : "")"
            XCTAssertTrue(element("settings.membership", in: app).waitForExistence(timeout: 4))
            attachScreenshot(app, name: prefix + "-top")
            let languagePicker = element("settings.language", in: app)
            for _ in 0..<7 where !languagePicker.isHittable { app.swipeUp() }
            XCTAssertTrue(languagePicker.isHittable)
            attachScreenshot(app, name: prefix + "-experience")
            let feedback = element("settings.feedback", in: app)
            for _ in 0..<9 where !feedback.isHittable { app.swipeUp() }
            XCTAssertTrue(feedback.isHittable)
            let review = element("settings.rateApp", in: app)
            for _ in 0..<3 where !review.isHittable { app.swipeUp() }
            XCTAssertTrue(review.isHittable)
            attachScreenshot(app, name: prefix + "-about")
            feedback.tap()
            XCTAssertTrue(element("feedback.screen", in: app).waitForExistence(timeout: 3))
            attachScreenshot(app, name: prefix + "-feedback")
            let systemInfo = app.buttons["feedback.systemInfo"]
            for _ in 0..<7 where !systemInfo.isHittable { app.swipeUp() }
            XCTAssertTrue(systemInfo.isHittable)
            systemInfo.tap()
            let send = element("feedback.send", in: app)
            for _ in 0..<6 where !send.isHittable { app.swipeUp() }
            XCTAssertTrue(send.isHittable)
            XCTAssertFalse(send.isEnabled)
            attachScreenshot(app, name: prefix + "-feedback-info")
            app.buttons["feedback.close"].tap()
            app.terminate()
        }
    }

    private func attachScreenshot(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testSettingsMembershipOpensPaywallFromTabAndSheet() {
        for arguments in [["-driftScreen", "settings"], ["-driftSheet", "settings"]] {
            let app = launch(arguments: ["-driftSkipOnboarding"] + arguments)
            let membership = element("settings.membership", in: app)
            XCTAssertTrue(membership.waitForExistence(timeout: 4))
            membership.tap()
            XCTAssertTrue(element("paywall.screen", in: app).waitForExistence(timeout: 4))
            element("paywall.close", in: app).tap()
            app.terminate()
        }
    }

    func testExpandedNatureLibraryIsReachableAndSelectable() {
        let app = launch(arguments: [
            "-driftSkipOnboarding",
            "-driftProUnlocked",
            "-driftResetMix",
            "-driftScreen", "sounds",
            "-driftSoundsNature"
        ])
        XCTAssertTrue(app.buttons["sound.ambient.rain"].waitForExistence(timeout: 4))

        let library = element("sounds.screen", in: app)
        let viewport = library.frame.insetBy(dx: 0, dy: 12)
        // isHittable accepts even a sliver of a card. A tap on a clipped card
        // can trigger a second, automatic scroll just as the event is sent.
        func reveal(_ card: XCUIElement, towardEnd: Bool = true) {
            for _ in 0..<9 {
                // Background snapshots still report hittable elements.
                if app.state == .runningBackground || app.state == .runningBackgroundSuspended {
                    app.activate()
                }
                XCTAssertTrue(app.wait(for: .runningForeground, timeout: 2))
                // LazyVGrid can remove a row entirely once it has scrolled out of view.
                var scrollForward = towardEnd
                if card.exists {
                    let frame = card.frame
                    if viewport.contains(frame) && card.isHittable { return }
                    scrollForward = frame.midY > viewport.midY
                }
                let startY: CGFloat = scrollForward ? 0.72 : 0.28
                let start = library.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: startY))
                let end = library.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 1 - startY))
                start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .default, thenHoldForDuration: 0.2)
            }
            XCTFail("Could not fully reveal \(card) in \(viewport)")
        }

        let identifiers = [
            "sound.ambient.campfire",
            "sound.ambient.forest_stream",
            "sound.ambient.summer_night",
            "sound.ambient.forest_morning"
        ]
        for identifier in identifiers {
            let card = app.buttons[identifier]
            reveal(card)
            XCTAssertTrue(card.isHittable, "Expanded Nature card is not reachable: \(identifier)")
        }

        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "expanded-nature-library"
        attachment.lifetime = .keepAlways
        add(attachment)

        let campfire = app.buttons["sound.ambient.campfire"]
        reveal(campfire, towardEnd: false)
        XCTAssertTrue(campfire.isHittable)
        campfire.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertEqual(campfire.value as? String, "Playing")
        let birds = app.buttons["sound.ambient.forest_morning"]
        reveal(birds)
        XCTAssertEqual(birds.value as? String, "Not selected")
    }

    func testPhotographicAmbientCardsRenderInLightAndDarkAppearance() {
        let light = launch(arguments: [
            "-driftSkipOnboarding",
            "-driftProUnlocked",
            "-driftScreen", "sounds",
            "-driftSoundsNature",
            "-driftAppearance", "light",
            "-AppleInterfaceStyle", "Light"
        ])
        XCTAssertTrue(light.buttons["sound.ambient.rain"].waitForExistence(timeout: 4))
        let lightAttachment = XCTAttachment(screenshot: light.screenshot())
        lightAttachment.name = "ambient-nature-light"
        lightAttachment.lifetime = .keepAlways
        add(lightAttachment)
        light.terminate()

        let dark = launch(arguments: [
            "-driftSkipOnboarding",
            "-driftProUnlocked",
            "-driftScreen", "sounds",
            "-driftSoundsPlaces",
            "-driftAppearance", "dark",
            "-AppleInterfaceStyle", "Dark"
        ])
        XCTAssertTrue(dark.buttons["sound.ambient.fan"].waitForExistence(timeout: 4))
        let darkAttachment = XCTAttachment(screenshot: dark.screenshot())
        darkAttachment.name = "ambient-places-dark"
        darkAttachment.lifetime = .keepAlways
        add(darkAttachment)
    }

    func testEverySheetLaunches() {
        for sheet in ["studio", "timer", "paywall", "settings"] {
            let app = launch(arguments: [
                "-driftSkipOnboarding",
                "-driftProUnlocked",
                "-driftSheet", sheet
            ])
            XCTAssertTrue(
                element("\(sheet).screen", in: app).waitForExistence(timeout: 4),
                "\(sheet) did not appear"
            )
            app.terminate()
        }
    }

    func testTimerOpensAtFullHeightWithPrimaryActionReachable() {
        let app = launch(arguments: [
            "-driftSkipOnboarding",
            "-driftProUnlocked",
            "-driftDisableAutoPlay",
            "-drift.timer.targetWallDate", "0",
            "-driftSheet", "timer"
        ])
        let timer = element("timer.screen", in: app)
        XCTAssertTrue(timer.waitForExistence(timeout: 4))
        XCTAssertLessThan(timer.frame.minY, app.windows.firstMatch.frame.height * 0.25)

        let start = app.buttons["timer.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 2))
        XCTAssertTrue(start.isHittable)
        XCTAssertEqual(start.label, "Play and start timer")
        XCTAssertTrue(element("timer.currentSound", in: app).exists)

        app.buttons["End time"].tap()
        let endTime = element("timer.endTime", in: app)
        XCTAssertTrue(endTime.waitForExistence(timeout: 2))
        let endTimeAttachment = XCTAttachment(screenshot: app.screenshot())
        endTimeAttachment.name = "timer-end-time"
        endTimeAttachment.lifetime = .keepAlways
        add(endTimeAttachment)

        app.buttons["Duration"].tap()
        app.buttons["Custom"].tap()
        let customMinutes = app.sliders["timer.customMinutes"]
        XCTAssertTrue(customMinutes.waitForExistence(timeout: 2))
        customMinutes.adjust(toNormalizedSliderPosition: 0)
        XCTAssertTrue((customMinutes.value as? String)?.contains("1 min") == true)
        let customDurationAttachment = XCTAttachment(screenshot: app.screenshot())
        customDurationAttachment.name = "timer-custom-one-minute"
        customDurationAttachment.lifetime = .keepAlways
        add(customDurationAttachment)
    }

    func testIdleTimerStartsPlaybackAndCreatesAnActiveTimer() {
        let app = launch(arguments: [
            "-driftSkipOnboarding",
            "-driftProUnlocked",
            "-driftDisableAutoPlay",
            "-drift.timer.targetWallDate", "0",
            "-driftResetMix",
            "-driftSheet", "timer"
        ])

        let start = app.buttons["timer.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 4))
        XCTAssertEqual(start.label, "Play and start timer")
        start.tap()

        let playback = element("playback.toggle", in: app)
        XCTAssertTrue(playback.waitForExistence(timeout: 3))
        XCTAssertEqual(playback.label, "Pause")

        element("listen.timer", in: app).tap()
        XCTAssertTrue(element("timer.active", in: app).waitForExistence(timeout: 2))
        app.buttons["timer.cancel"].tap()
        XCTAssertTrue(playback.waitForExistence(timeout: 2))
        playback.tap()
    }

    func testThunderPreviewCarriesTheRequestedSoundToPro() {
        let app = launch(arguments: [
            "-driftSkipOnboarding", "-driftScreen", "sounds", "-driftSoundsNature",
            "-driftDisableAutoPlay", "-driftAppearance", "dark"
        ])
        let thunder = app.buttons["sound.ambient.thunder"]
        XCTAssertTrue(thunder.waitForExistence(timeout: 5))
        thunder.tap()
        app.buttons["sounds.preview.unlock"].tap()
        let headline = app.staticTexts["paywall.headline"]
        XCTAssertTrue(headline.waitForExistence(timeout: 4))
        XCTAssertEqual(headline.label, "Unlock Distant Thunder")
        XCTAssertTrue(app.staticTexts["13 more sounds, including thunder and ocean waves"].exists)
        XCTAssertFalse(app.buttons["paywall.retryOfferings"].exists && app.buttons["paywall.purchase"].exists)
        app.buttons["paywall.close"].tap()
        XCTAssertTrue(thunder.waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["sounds.preview.unlock"].exists)
    }

    func testLockedNoiseStartsAndStopsPreviewWithoutShowingPaywall() {
        let app = launch(arguments: ["-driftSkipOnboarding", "-driftScreen", "sounds"])
        XCTAssertTrue(element("sounds.screen", in: app).waitForExistence(timeout: 4))
        let green = app.buttons["sound.noise.green"]
        green.tap()
        XCTAssertEqual(green.value as? String, "Previewing")
        XCTAssertTrue(element("sounds.preview.remaining", in: app).exists)
        XCTAssertEqual(app.buttons["playback.toggle"].label, "Stop preview")
        XCTAssertFalse(element("paywall.screen", in: app).exists)
        green.tap()
        XCTAssertEqual(green.value as? String, "Not selected")
        XCTAssertFalse(element("sounds.preview.remaining", in: app).exists)
    }

    func testPreviewAcrossCategoriesRestoresPlayingSoundFromTransport() {
        let app = launch(arguments: [
            "-driftSkipOnboarding", "-driftResetMix", "-driftDisableAutoPlay",
            "-driftScreen", "sounds"
        ])
        let pink = app.buttons["sound.noise.pink"]
        XCTAssertTrue(pink.waitForExistence(timeout: 4))
        pink.tap()
        app.buttons["sound.noise.green"].tap()
        app.buttons["sounds.jump.nature"].tap()
        XCTAssertTrue(app.buttons["sounds.preview.unlock"].isHittable)
        attachScreenshot(app, name: "preview-countdown-after-category-jump")
        let playback = app.buttons["playback.toggle"]
        XCTAssertEqual(playback.label, "Stop preview")
        playback.tap()
        XCTAssertEqual(playback.label, "Pause")
        XCTAssertFalse(element("sounds.preview.remaining", in: app).exists)
        app.buttons["sounds.jump.all"].tap()
        XCTAssertEqual(pink.value as? String, "Playing")
        pink.tap()
        XCTAssertEqual(pink.value as? String, "Selected")
    }

    func testAmbientPreviewDoesNotLeaveRainVisuallySelected() {
        let app = launch(arguments: [
            "-driftSkipOnboarding",
            "-driftResetMix",
            "-driftScreen", "sounds",
            "-driftSoundsNature"
        ])
        XCTAssertTrue(element("sounds.screen", in: app).waitForExistence(timeout: 4))
        let rain = app.buttons["sound.ambient.rain"]
        let thunder = app.buttons["sound.ambient.thunder"]
        XCTAssertTrue(rain.waitForExistence(timeout: 3))
        XCTAssertTrue(thunder.exists)
        // The default preset is a mix. Sounds only marks a card selected when
        // that source is the sole library playback item.
        XCTAssertEqual(rain.value as? String, "Not selected")

        for _ in 0..<3 where !thunder.isHittable { app.swipeUp() }
        XCTAssertTrue(thunder.isHittable)
        thunder.tap()
        XCTAssertEqual(thunder.value as? String, "Previewing")
        XCTAssertEqual(rain.value as? String, "Not selected")
        XCTAssertFalse(element("paywall.screen", in: app).exists)

        thunder.tap()
        XCTAssertEqual(rain.value as? String, "Not selected")
    }

    private func launch(arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = arguments + [
            "-driftLanguage", "en",
            "-AppleLanguages", "(en)",
            "-AppleLocale", "en_US"
        ]
        app.launch()
        return app
    }

    private func element(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)[identifier]
    }
}
