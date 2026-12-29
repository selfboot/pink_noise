import XCTest

final class UIStateReviewRegressionUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testEndTimeFadeDescriptionIgnoresPreviousCustomDuration() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-driftSkipOnboarding", "-driftProUnlocked", "-driftDisableAutoPlay",
            "-driftResetMix", "-driftSheet", "timer",
            "-driftLanguage", "en", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"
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
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "20 min")).firstMatch.tap()

        let description = app.staticTexts["timer.description"]
        XCTAssertTrue(description.waitForExistence(timeout: 2))
        XCTAssertTrue(description.label.contains("fades for 20 min"), description.label)
    }
}
