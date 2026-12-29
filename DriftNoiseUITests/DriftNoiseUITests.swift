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
        XCTAssertGreaterThan(playback.frame.minY, app.windows.firstMatch.frame.height * 0.82)
        XCTAssertEqual(app.buttons.matching(identifier: "playback.toggle").count, 1)
        XCTAssertEqual(playback.staticTexts.count, 0)
        let navigationAttachment = XCTAttachment(screenshot: app.screenshot())
        navigationAttachment.name = "home-centered-playback-navigation"
        navigationAttachment.lifetime = .keepAlways
        add(navigationAttachment)

        let listenHeader = element("pageHeader.listen", in: app)
        XCTAssertTrue(listenHeader.waitForExistence(timeout: 2))
        let headerBaseline = listenHeader.frame.minY
        XCTAssertGreaterThan(headerBaseline, 55)

        soundsTab.tap()
        XCTAssertTrue(element("sounds.screen", in: app).waitForExistence(timeout: 2))
        let soundsHeader = element("pageHeader.sounds", in: app)
        XCTAssertTrue(soundsHeader.waitForExistence(timeout: 2))
        XCTAssertEqual(soundsHeader.frame.minY, headerBaseline, accuracy: 4)

        savedTab.tap()
        XCTAssertTrue(element("saved.screen", in: app).waitForExistence(timeout: 2))
        let savedHeader = element("pageHeader.saved", in: app)
        XCTAssertTrue(savedHeader.waitForExistence(timeout: 2))
        XCTAssertEqual(savedHeader.frame.minY, headerBaseline, accuracy: 4)

        settingsTab.tap()
        XCTAssertTrue(element("settings.screen", in: app).waitForExistence(timeout: 2))
        let settingsHeader = element("pageHeader.settings", in: app)
        XCTAssertTrue(settingsHeader.waitForExistence(timeout: 2))
        XCTAssertEqual(settingsHeader.frame.minY, headerBaseline, accuracy: 4)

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

    func testListenQuickActionsAreAlignedAndMiniPlayerIsGone() {
        let app = launch(arguments: ["-driftSkipOnboarding"])
        XCTAssertTrue(element("listen.screen", in: app).waitForExistence(timeout: 4))

        let timer = element("listen.timer", in: app)
        let studio = element("listen.studio", in: app)
        let airPlay = element("listen.airplay", in: app)
        XCTAssertTrue(timer.exists)
        XCTAssertTrue(studio.exists)
        XCTAssertTrue(airPlay.exists)
        XCTAssertEqual(timer.frame.minY, studio.frame.minY, accuracy: 1)
        XCTAssertEqual(studio.frame.minY, airPlay.frame.minY, accuracy: 1)
        XCTAssertEqual(timer.frame.height, studio.frame.height, accuracy: 1)
        XCTAssertEqual(studio.frame.height, airPlay.frame.height, accuracy: 1)

        XCTAssertTrue(element("listen.character.deep", in: app).exists)
        XCTAssertTrue(element("listen.character.natural", in: app).exists)
        XCTAssertTrue(element("listen.character.clear", in: app).exists)
        XCTAssertTrue(element("listen.playLast", in: app).exists)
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
            "UICTContentSizeCategoryAccessibilityExtraExtraExtraLarge"
        ])
        XCTAssertTrue(element("listen.screen", in: app).waitForExistence(timeout: 4))

        let controls = [
            element("listen.character.deep", in: app),
            element("listen.character.natural", in: app),
            element("listen.character.clear", in: app),
            element("listen.playLast", in: app)
        ]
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
        relaunched.buttons["Cancel"].tap()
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
            ("fr", "Sons", "Bruit rose"),
            ("de", "Klänge", "Rosa Rauschen"),
            ("es", "Sonidos", "Ruido rosa"),
            ("ja", "サウンド", "ピンクノイズ"),
            ("ko", "소리", "핑크 노이즈"),
            ("zh-Hant", "聲音", "粉紅噪音")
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

        element("sounds.jump.nature", in: app).tap()
        XCTAssertTrue(rain.waitForExistence(timeout: 3))
        XCTAssertTrue(rain.isHittable)
        XCTAssertTrue(element("sounds.jump.noise", in: app).exists)

        element("sounds.jump.places", in: app).tap()
        XCTAssertTrue(airConditioner.waitForExistence(timeout: 3))
        XCTAssertTrue(airConditioner.isHittable)
        XCTAssertTrue(element("sounds.jump.nature", in: app).exists)
        let placesAttachment = XCTAttachment(screenshot: app.screenshot())
        placesAttachment.name = "sounds-unified-library-places-jump"
        placesAttachment.lifetime = .keepAlways
        add(placesAttachment)

        element("sounds.jump.all", in: app).tap()
        XCTAssertTrue(pink.waitForExistence(timeout: 3))
        XCTAssertTrue(pink.isHittable)
    }

    func testSwitchingFromChineseToEnglishLocalizesPrimaryScreens() {
        let app = launch(arguments: [
            "-driftSkipOnboarding",
            "-driftLanguage", "zh-Hans",
            "-driftSheet", "settings"
        ])
        XCTAssertTrue(app.staticTexts["语言"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["播放"].exists)

        element("settings.language", in: app).tap()
        XCTAssertTrue(app.buttons["英语"].waitForExistence(timeout: 2))
        app.buttons["英语"].tap()

        XCTAssertTrue(app.staticTexts["Language"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Experience"].exists)
        for _ in 0..<3 where !app.staticTexts["Audio & Privacy"].exists {
            app.swipeUp()
        }
        XCTAssertTrue(app.staticTexts["Audio & Privacy"].exists)
        XCTAssertTrue(app.buttons["Restore Purchases"].exists)
        for _ in 0..<3 where !app.staticTexts["Playback"].exists {
            app.swipeDown()
        }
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

    func testAmbientSceneCardsAndSettingsRowsAreAligned() {
        let sounds = launch(arguments: [
            "-driftSkipOnboarding",
            "-driftProUnlocked",
            "-driftScreen", "sounds",
            "-driftSoundsNature"
        ])
        let rain = sounds.buttons["sound.ambient.rain"]
        let ocean = sounds.buttons["sound.ambient.ocean"]
        XCTAssertTrue(rain.waitForExistence(timeout: 4))
        XCTAssertTrue(ocean.exists)
        XCTAssertEqual(rain.frame.minX, ocean.frame.minX, accuracy: 1)
        XCTAssertEqual(rain.frame.width, ocean.frame.width, accuracy: 1)
        XCTAssertEqual(rain.frame.height, ocean.frame.height, accuracy: 2)
        XCTAssertLessThan(rain.frame.maxY, ocean.frame.minY)
        XCTAssertGreaterThan(rain.frame.height, 140)
        XCTAssertLessThan(rain.frame.height, 210)
        ocean.tap()
        XCTAssertEqual(ocean.value as? String, "Playing")
        XCTAssertEqual(rain.value as? String, "Not selected")
        sounds.terminate()

        let settings = launch(arguments: ["-driftSkipOnboarding", "-driftSheet", "settings"])
        XCTAssertTrue(element("settings.screen", in: settings).waitForExistence(timeout: 4))
        let privacyTitle = settings.staticTexts["Privacy"]
        let privacyDetail = settings.staticTexts.matching(
            NSPredicate(format: "label BEGINSWITH %@", "No account, ads, tracking")
        ).firstMatch
        let safetyTitle = settings.staticTexts["Listening Safety"]
        let safetyDetail = settings.staticTexts["Drift is not a medical product. Keep the volume comfortable and pause if you feel discomfort."]
        for _ in 0..<4 where !privacyTitle.exists {
            settings.swipeUp()
        }
        XCTAssertTrue(privacyTitle.exists)
        XCTAssertTrue(privacyDetail.exists)
        XCTAssertTrue(safetyTitle.exists)
        XCTAssertTrue(safetyDetail.exists)
        XCTAssertEqual(privacyTitle.frame.minX, privacyDetail.frame.minX, accuracy: 1)
        XCTAssertEqual(safetyTitle.frame.minX, safetyDetail.frame.minX, accuracy: 1)
        let restoreText = settings.staticTexts["Restore Purchases"]
        XCTAssertTrue(restoreText.exists)
        XCTAssertGreaterThan(restoreText.frame.midX, settings.windows.firstMatch.frame.midX)
    }

    func testSettingsExposeFeedbackAndDetailedDiagnostics() {
        let app = launch(arguments: ["-driftSkipOnboarding", "-driftSheet", "settings"])
        XCTAssertTrue(element("settings.screen", in: app).waitForExistence(timeout: 4))

        let feedback = element("settings.feedback", in: app)
        for _ in 0..<6 where !feedback.exists {
            app.swipeUp()
        }
        XCTAssertTrue(feedback.exists)

        let export = element("settings.exportDiagnostics", in: app)
        for _ in 0..<4 where !export.exists {
            app.swipeUp()
        }
        XCTAssertTrue(export.exists)
        XCTAssertTrue(element("settings.diagnosticsDetail", in: app).exists)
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

        let identifiers = [
            "sound.ambient.campfire",
            "sound.ambient.forest_stream",
            "sound.ambient.summer_night",
            "sound.ambient.forest_morning"
        ]
        for identifier in identifiers {
            let card = app.buttons[identifier]
            for _ in 0..<9 where !card.isHittable {
                app.swipeUp()
            }
            XCTAssertTrue(card.isHittable, "Expanded Nature card is not reachable: \(identifier)")
        }

        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "expanded-nature-library"
        attachment.lifetime = .keepAlways
        add(attachment)

        let campfire = app.buttons["sound.ambient.campfire"]
        for _ in 0..<9 where !campfire.isHittable { app.swipeDown() }
        XCTAssertTrue(campfire.isHittable)
        campfire.tap()
        XCTAssertEqual(campfire.value as? String, "Playing")
        XCTAssertEqual(app.buttons["sound.ambient.forest_morning"].value as? String, "Not selected")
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
        app.buttons["Cancel"].tap()
        XCTAssertTrue(playback.waitForExistence(timeout: 2))
        playback.tap()
    }

    func testLockedNoiseStartsAndStopsPreviewWithoutShowingPaywall() {
        let app = launch(arguments: ["-driftSkipOnboarding", "-driftScreen", "sounds"])
        XCTAssertTrue(element("sounds.screen", in: app).waitForExistence(timeout: 4))
        let green = app.buttons["sound.noise.green"]
        green.tap()
        XCTAssertEqual(green.value as? String, "Previewing")
        XCTAssertFalse(element("paywall.screen", in: app).exists)
        green.tap()
        XCTAssertEqual(green.value as? String, "Not selected")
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

    private func attachScreenshot(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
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
