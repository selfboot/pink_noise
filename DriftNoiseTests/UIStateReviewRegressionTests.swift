import XCTest
@testable import DriftNoise

final class UIStateReviewRegressionTests: XCTestCase {
    func testClosingPresentedPaywallDiscardsAnUnpurchasedAction() {
        XCTAssertTrue(PaywallDismissalPolicy.shouldCancelPendingAction(
            wasPresented: true, isPresented: false, isPro: false, hasPendingStoreResult: false
        ))
    }

    func testSheetHandoffBeforePaywallAppearsKeepsItsAction() {
        XCTAssertFalse(PaywallDismissalPolicy.shouldCancelPendingAction(
            wasPresented: false, isPresented: false, isPro: false, hasPendingStoreResult: false
        ))
        XCTAssertFalse(PaywallDismissalPolicy.shouldCancelPendingAction(
            wasPresented: true, isPresented: true, isPro: false, hasPendingStoreResult: false
        ))
    }

    func testPendingApprovalAndSuccessfulPurchaseSurviveDismissal() {
        XCTAssertFalse(PaywallDismissalPolicy.shouldCancelPendingAction(
            wasPresented: true, isPresented: false, isPro: false, hasPendingStoreResult: true
        ))
        XCTAssertFalse(PaywallDismissalPolicy.shouldCancelPendingAction(
            wasPresented: true, isPresented: false, isPro: true, hasPendingStoreResult: false
        ))
    }

    func testCancelledOldMessageTaskCannotDismissItsReplacement() async {
        let previousLifetime = Task {
            await TransientMessageLifetime.waitForDismissal(after: .seconds(60))
        }
        previousLifetime.cancel()
        let shouldDismissReplacement = await previousLifetime.value
        XCTAssertFalse(shouldDismissReplacement)
    }

    func testCurrentMessageCanExpireNormally() async {
        let shouldDismiss = await TransientMessageLifetime.waitForDismissal(after: .milliseconds(1))
        XCTAssertTrue(shouldDismiss)
    }

    func testEndTimeFadeUsesActualRemainingTime() {
        XCTAssertEqual(TimerSchedule.effectiveFadeMinutes(20, durationSeconds: 3_600), 20)
        XCTAssertEqual(TimerSchedule.effectiveFadeMinutes(20, durationSeconds: 110), 2)
        XCTAssertEqual(TimerSchedule.effectiveFadeMinutes(5, durationSeconds: 30), 1)
    }
}
