import RevenueCat
import XCTest
@testable import DriftNoise

final class PendingStoreRegressionTests: XCTestCase {
    func testStoreErrorsUseActionableReasonsAndIgnoreUnrecognizedDescriptions() {
        let network = RevenueCat.ErrorCode.networkError as NSError
        let sdkError = NSError(
            domain: network.domain,
            code: network.code,
            userInfo: [NSLocalizedDescriptionKey: "Internal diagnostic"]
        )
        XCTAssertEqual(PurchaseIssue.from(sdkError, fallback: .restoreFailed), .connection)
        XCTAssertEqual(PurchaseIssue.from(URLError(.notConnectedToInternet), fallback: .optionsUnavailable), .connection)
        XCTAssertEqual(PurchaseIssue.from(RevenueCat.ErrorCode.purchaseNotAllowedError, fallback: .purchaseFailed), .restricted)
        XCTAssertEqual(PurchaseIssue.from(RevenueCat.ErrorCode.productAlreadyPurchasedError, fallback: .purchaseFailed), .restoreNeeded)

        let other = NSError(domain: "Other", code: network.code, userInfo: sdkError.userInfo)
        for fallback in [PurchaseIssue.purchaseFailed, .restoreFailed, .statusUnavailable, .optionsUnavailable] {
            let issue = PurchaseIssue.from(other, fallback: fallback)
            XCTAssertEqual(issue, fallback)
            XCTAssertFalse(issue.message.contains("Internal diagnostic"))
        }
    }

    @MainActor
    func testExistingStoreErrorsFollowLanguageChanges() async {
        let defaults = UserDefaults.standard
        let key = "drift.language"
        let previous = defaults.object(forKey: key)
        defer { defaults.set(previous, forKey: key) }

        defaults.set(AppLanguage.english.rawValue, forKey: key)
        let purchases = PurchaseManager()
        purchases.configure(apiKey: "", entitlementID: "drift_pro")
        let result = await purchases.restore()
        XCTAssertEqual(result, .failed(.optionsUnavailable))
        XCTAssertEqual(result.message, "Purchase options are unavailable. Please try again later.")
        XCTAssertEqual(purchases.errorMessage, result.message)

        defaults.set(AppLanguage.simplifiedChinese.rawValue, forKey: key)
        XCTAssertEqual(result.message, "暂时无法加载购买选项，请稍后再试。")
        XCTAssertEqual(purchases.errorMessage, result.message)
    }
}
