import Metal
import XCTest
@testable import DriftNoise

final class UIStateReviewRegressionTests: XCTestCase {
    func testStarMapShaderAndConstellationsAreValid() async throws {
        guard MTLCreateSystemDefaultDevice() != nil else { throw XCTSkip("Metal unavailable") }
        let pipeline = await StarMapPipeline.shared.value
        XCTAssertNotNil(pipeline)
        XCTAssertTrue(StarMapPipeline.edges.count.isMultiple(of: 2))
        XCTAssertTrue(StarMapPipeline.edges.allSatisfy { Int($0) < StarMapPipeline.anchors.count })
    }

    func testStarMapReactsToIndividualBandsAndStopsInSilence() {
        var frame = StarMapFrame()
        frame.advance(seconds: 1.0 / 30, levels: .zero)
        XCTAssertEqual(frame.bands, .zero)
        frame.advance(seconds: 1.0 / 30, levels: [0.8, 0.3, 0])
        XCTAssertGreaterThan(frame.bands.x, frame.bands.y)
        XCTAssertGreaterThan(frame.bands.y, 0)
        XCTAssertEqual(frame.bands.z, 0)
        XCTAssertGreaterThan(frame.bands.w, 0)
        for _ in 0..<60 { frame.advance(seconds: 1.0 / 30, levels: .zero) }
        let phase = frame.bands.w
        frame.advance(seconds: 1.0 / 30, levels: .zero)
        XCTAssertEqual(frame.bands.w, phase, accuracy: 0.00001)
    }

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
