import AVFoundation
import XCTest
@testable import DriftNoise

final class StateReviewRegressionTests: XCTestCase {
    @MainActor
    func testTravelPreviewAndCompletionPlayTheSameDistinctSources() {
        let (model, _) = makeModel()
        for color in [NoiseKind.white, .pink, .brown] {
            model.previewOnboarding(intent: .travel, preferredNoise: color)
            let audition = model.layers
            XCTAssertEqual(audition.first?.source, .noise(color))
            XCTAssertEqual(Set(audition.map(\.source)).count, 2)
            XCTAssertFalse(audition.contains { $0.source.isPro })
            model.completeOnboarding(intent: .travel, preferredNoise: color)
            XCTAssertEqual(model.layers, audition)
        }
    }

    @MainActor
    func testPreviewArtworkAndDeadlineFollowTheAudibleSource() {
        let (model, _) = makeModel()
        model.updateLayers([
            SoundLayer(source: .ambient(.rain), volume: 0),
            SoundLayer(source: .ambient(.cabin)),
            SoundLayer(source: .ambient(.ocean), isMuted: true)
        ])
        XCTAssertEqual(model.visualAmbient, .cabin)
        XCTAssertEqual(model.currentTitle, AmbientKind.cabin.name)
        let original = model.layers
        model.previewLockedSource(.noise(.green))
        XCTAssertNil(model.visualAmbient)
        XCTAssertNotNil(model.previewEndsAt)
        model.stopPreview()
        XCTAssertNil(model.previewEndsAt)
        XCTAssertEqual(model.visualAmbient, .cabin)
        XCTAssertEqual(model.layers, original)
    }

    @MainActor
    func testNaturalPreviewCompletionPreservesANewPause() async throws {
        let (model, _) = makeModel()
        model.audio.play()
        XCTAssertTrue(model.audio.isPlaying)
        model.previewLockedSource(.ambient(.ocean), durationSeconds: 0.15)
        model.audio.pause()
        XCTAssertNil(model.previewingSource)
        XCTAssertNil(model.previewEndsAt)

        try await Task.sleep(for: .milliseconds(350))

        XCTAssertNil(model.previewingSource)
        XCTAssertFalse(model.audio.isPlaying)
    }

    @MainActor
    func testHeadphoneDisconnectImmediatelyEndsPreviewAndKeepsRoutePauseReason() {
        let (model, _) = makeModel(currentPorts: { [.builtInSpeaker] })
        model.audio.pauseWhenHeadphonesDisconnect = true
        let originalLayers = model.layers
        model.previewLockedSource(.noise(.green))
        XCTAssertNotNil(model.previewingSource)
        XCTAssertTrue(model.audio.isPlaying)

        model.audio.handleRouteDisconnect(previousOutputTypes: [.bluetoothA2DP])

        XCTAssertFalse(model.audio.isPlaying)
        XCTAssertNil(model.previewingSource)
        XCTAssertNil(model.previewEndsAt)
        XCTAssertEqual(model.layers, originalLayers)
        XCTAssertEqual(model.audio.playbackHealth.lastEvent, .pausedForRouteChange)
    }

    @MainActor
    func testOpeningStudioDuringPreviewPreservesARemotePause() async throws {
        let (model, _) = makeModel()
        model.audio.play()
        XCTAssertTrue(model.audio.isPlaying)
        let originalLayers = model.layers
        model.previewLockedSource(.ambient(.ocean), durationSeconds: 1)
        model.audio.pauseFromRemoteCommand()
        XCTAssertFalse(model.audio.isPlaying)

        let snapshot = model.studioSnapshot()

        XCTAssertNil(model.previewingSource)
        XCTAssertEqual(snapshot.layers, originalLayers)
        XCTAssertFalse(model.audio.isPlaying)
        try await Task.sleep(for: .milliseconds(350))
        XCTAssertFalse(model.audio.isPlaying)
    }

    @MainActor
    func testFinishingPreviewKeepsAnUninterruptedMixPlaying() {
        let (model, _) = makeModel()
        model.audio.play()
        XCTAssertTrue(model.audio.isPlaying)
        let originalLayers = model.layers
        model.previewLockedSource(.ambient(.ocean), durationSeconds: 1)

        model.stopPreview()

        XCTAssertNil(model.previewingSource)
        XCTAssertEqual(model.layers, originalLayers)
        XCTAssertTrue(model.audio.isPlaying)
    }

    @MainActor
    func testStartingTimerEndsPreviewAndKeepsTheMixPlaying() async throws {
        let (model, _) = makeModel()
        XCTAssertFalse(model.audio.isPlaying)
        model.previewLockedSource(.ambient(.ocean), durationSeconds: 0.15)
        XCTAssertNotNil(model.previewingSource)

        model.startTimer(minutes: 60, fadeMinutes: 5)

        XCTAssertNil(model.previewingSource)
        XCTAssertTrue(model.sleepTimer.isActive)
        XCTAssertTrue(model.audio.isPlaying)
        try await Task.sleep(for: .milliseconds(350))
        XCTAssertTrue(model.audio.isPlaying, "The cancelled preview must not pause the new timer playback")
        XCTAssertTrue(model.sleepTimer.isActive)
    }

    @MainActor
    func testExpiredTimerRequestAfterPurchaseDoesNotStartPlayback() {
        let (model, _) = makeModel()
        model.requestTimer(endingAt: Date().addingTimeInterval(-1), fadeMinutes: 10, isPro: false)
        XCTAssertNotNil(model.pendingPremiumAction)

        model.completePendingPremiumAction()

        XCTAssertNil(model.pendingPremiumAction)
        XCTAssertFalse(model.audio.isPlaying)
        XCTAssertFalse(model.sleepTimer.isActive)
        XCTAssertNil(model.lastTimerRoutine)
    }

    @MainActor
    func testReplacingATimerCancelsItsPendingStopAndPreview() async throws {
        let (model, _) = makeModel()
        model.audio.play()
        model.sleepTimer.startForTesting(seconds: 0.15, fadeSeconds: 0.15) { gain in
            model.audio.setRuntimeGain(gain)
        } onFinish: {
            model.audio.pause()
        }
        model.previewLockedSource(.noise(.green), durationSeconds: 0.2)
        XCTAssertNotNil(model.previewingSource)

        model.startTimer(minutes: 60, fadeMinutes: 5)
        try await Task.sleep(for: .milliseconds(400))

        XCTAssertNil(model.previewingSource)
        XCTAssertTrue(model.audio.isPlaying)
        XCTAssertTrue(model.sleepTimer.isActive)
        XCTAssertEqual(model.audio.currentRuntimeGain, 1)
        XCTAssertEqual(model.sleepTimer.completionCount, 0)
    }

    @MainActor
    func testRecoveryChecksElapsedTimeBeforeTheNextTimerTick() {
        let (model, _) = makeModel()
        model.sleepTimer.startForTesting(seconds: 0.02, fadeSeconds: 0.02) { _ in } onFinish: {}
        // Keep the main actor occupied to simulate the recovery notification
        // arriving before the timer task has run on wake.
        Thread.sleep(forTimeInterval: 0.04)
        XCTAssertTrue(model.sleepTimer.isActive)
        XCTAssertEqual(model.audio.canResumePlayback?(), false)
        XCTAssertEqual(model.sleepTimer.currentFadeGain, 0)

        model.cancelTimer()
        XCTAssertEqual(model.audio.canResumePlayback?(), true)
    }

    @MainActor
    func testTimerExpiryClearsALongerPreviewBeforeTheNextPlay() async throws {
        let (model, _) = makeModel()
        model.audio.play()
        model.startTimer(endingAt: Date().addingTimeInterval(1), fadeMinutes: 5)
        model.previewLockedSource(.noise(.green), durationSeconds: 10)
        XCTAssertNotNil(model.previewingSource)

        try await Task.sleep(for: .milliseconds(1400))

        XCTAssertFalse(model.sleepTimer.isActive)
        XCTAssertFalse(model.audio.isPlaying)
        XCTAssertNil(model.previewingSource)
        XCTAssertNil(model.previewEndsAt)
        XCTAssertEqual(model.audio.currentRuntimeGain, 1)
        model.audio.play()
        XCTAssertTrue(model.audio.isPlaying)
        XCTAssertEqual(model.visualAmbient, .rain)
    }

    @MainActor
    func testOverlappingFadesCannotRaiseVolumeAndCancellingKeepsThePreviewFade() async throws {
        let (model, _) = makeModel()
        model.audio.play()
        model.startTimer(endingAt: Date().addingTimeInterval(3), fadeMinutes: 5)
        model.previewLockedSource(.noise(.green), durationSeconds: 2)
        var previousGain = model.audio.currentRuntimeGain
        let timeout = ContinuousClock.now.advanced(by: .seconds(3))
        while previousGain > 0.3, model.previewingSource != nil, ContinuousClock.now < timeout {
            try await Task.sleep(for: .milliseconds(30))
            let gain = model.audio.currentRuntimeGain
            XCTAssertLessThanOrEqual(gain, previousGain)
            previousGain = gain
        }
        XCTAssertNotNil(model.previewingSource)
        XCTAssertLessThanOrEqual(previousGain, 0.3)

        model.cancelTimer()
        XCTAssertNotNil(model.previewingSource)
        XCTAssertLessThan(model.audio.currentRuntimeGain, 1)
        model.stopPreview()
        XCTAssertEqual(model.audio.currentRuntimeGain, 1)
        XCTAssertTrue(model.audio.isPlaying)
    }

    @MainActor
    func testCancellingStudioAfterTimerCompletesKeepsPlaybackStopped() async throws {
        let (model, _) = makeModel()
        model.audio.play()
        XCTAssertTrue(model.audio.isPlaying)
        let snapshot = model.studioSnapshot()
        model.updateLayers(ListeningPreset.quietCabin.layers, isPro: true)
        model.sleepTimer.startForTesting(seconds: 0.12, fadeSeconds: 0.06) { gain in
            model.audio.setRuntimeGain(gain)
        } onFinish: {
            model.audio.pause()
            model.audio.resetRuntimeGain()
        }
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertFalse(model.audio.isPlaying)
        XCTAssertFalse(model.sleepTimer.isActive)

        model.restoreStudioSnapshot(snapshot, isPro: true)

        XCTAssertEqual(model.layers, snapshot.layers)
        XCTAssertFalse(model.audio.isPlaying)
        XCTAssertFalse(model.sleepTimer.isActive)
    }

    @MainActor
    func testCancellingStudioPreservesAnExplicitPause() {
        let (model, _) = makeModel()
        model.audio.play()
        XCTAssertTrue(model.audio.isPlaying)
        let snapshot = model.studioSnapshot()
        model.updateLayers(ListeningPreset.quietCabin.layers, isPro: true)
        model.audio.masterVolume = 0.3
        model.audio.pause()

        model.restoreStudioSnapshot(snapshot, isPro: true)

        XCTAssertEqual(model.layers, snapshot.layers)
        XCTAssertEqual(model.audio.masterVolume, snapshot.masterVolume)
        XCTAssertFalse(model.audio.isPlaying)
    }

    @MainActor
    func testFreeLayerInsertionChecksTheSourceAndTheCapacity() {
        let (model, _) = makeModel()
        model.updateLayers([.calibrated(source: .noise(.pink))], isPro: false)
        let original = model.layers
        XCTAssertFalse(model.insertLayer(.calibrated(source: .ambient(.ocean)), isPro: false))
        XCTAssertEqual(model.layers, original)
        XCTAssertEqual(model.pendingPremiumAction, .addLayer(.ambient(.ocean)))

        XCTAssertTrue(model.insertLayer(.calibrated(source: .ambient(.rain)), isPro: false))
        let twoLayers = model.layers
        XCTAssertFalse(model.insertLayer(.calibrated(source: .noise(.brown)), at: 0, isPro: false))
        XCTAssertEqual(model.layers, twoLayers)
        XCTAssertEqual(model.layers.count, 2)
        XCTAssertTrue(model.layers.allSatisfy { !$0.source.isPro })
    }

    @MainActor
    func testFirstLayerUnlockKeepsOriginalMixUntilApprovedThenRestoresDraftVolume() {
        let (model, _) = makeModel()
        model.audio.masterVolume = 0.51
        let original = model.studioSnapshot()
        for approve in [false, true] {
            model.updateLayers([], isPro: false)
            model.audio.masterVolume = 0.24
            model.requestFirstLayerUnlock(.ambient(.ocean), original: original)
            model.deferPaywallUntilDismissal()
            model.editorSheetDidDismiss(isPro: false)
            XCTAssertTrue(model.showPaywall)
            XCTAssertEqual(model.layers, original.layers)
            XCTAssertEqual(model.audio.masterVolume, original.masterVolume)

            model.showPaywall = false
            if !approve { model.cancelPendingPremiumAction() }
            model.completePendingPremiumAction()
            if approve {
                XCTAssertEqual(model.layers.map(\.source), [.ambient(.ocean)])
                XCTAssertEqual(model.audio.masterVolume, 0.24)
            } else {
                XCTAssertEqual(model.layers, original.layers)
                XCTAssertEqual(model.audio.masterVolume, original.masterVolume)
            }
            XCTAssertNil(model.pendingPremiumAction)
            XCTAssertFalse(model.audio.isPlaying)
        }
    }

    @MainActor
    func testDelayedFirstLayerApprovalPreservesANewerVolumeAdjustment() {
        let (model, _) = makeModel()
        let original = model.studioSnapshot()
        model.updateLayers([], isPro: false)
        model.audio.masterVolume = 0.42
        model.requestFirstLayerUnlock(.noise(.green), original: original)
        model.showPaywall = false
        model.audio.masterVolume = 0.12
        model.completePendingPremiumAction()
        XCTAssertEqual(model.layers.map(\.source), [.noise(.green)])
        XCTAssertEqual(model.audio.masterVolume, 0.12)
        XCTAssertFalse(model.audio.isPlaying)
    }

    @MainActor
    func testFirstLayerApprovalCannotReplaceANewerSceneWithIdenticalLayers() throws {
        let (model, _) = makeModel()
        let original = model.studioSnapshot()
        model.updateLayers([], isPro: false)
        model.audio.masterVolume = 0.25
        model.requestFirstLayerUnlock(.noise(.green), original: original)
        let stale = try XCTUnwrap(model.pendingPremiumAction)
        model.showPaywall = false
        var next = scene("New", .white, volume: original.masterVolume)
        next.layers = original.layers
        model.playScene(next)
        XCTAssertNil(model.pendingPremiumAction)
        // Even a re-delivered action must match the scene generation.
        model.pendingPremiumAction = stale
        model.completePendingPremiumAction()
        XCTAssertEqual(model.activeSceneIdentifier, next.id)
        XCTAssertEqual(model.layers, next.layers)
        XCTAssertEqual(model.audio.masterVolume, next.masterVolume)
    }

    @MainActor
    func testUndoInsertionDoesNotExceedTheProLayerLimit() {
        let (model, _) = makeModel()
        let removed = SoundLayer.calibrated(source: .ambient(.ocean))
        model.updateLayers([
            .calibrated(source: .noise(.pink)),
            .calibrated(source: .ambient(.rain)),
            removed
        ], isPro: true)
        model.updateLayers(Array(model.layers.dropLast()), isPro: true)
        XCTAssertTrue(model.insertLayer(.calibrated(source: .noise(.brown)), isPro: true))
        let current = model.layers

        XCTAssertFalse(model.insertLayer(removed, at: 2, isPro: true))
        XCTAssertEqual(model.layers, current)
        XCTAssertEqual(model.layers.count, 3)
    }

    @MainActor
    func testFreeEditsReturnTheSameNormalizedLayersAsTheModel() {
        let (model, _) = makeModel()
        let accepted = model.updateLayers([
            .calibrated(source: .noise(.green)),
            .calibrated(source: .ambient(.ocean)),
            .calibrated(source: .noise(.pink))
        ], isPro: false)

        XCTAssertEqual(accepted, model.layers)
        XCTAssertEqual(accepted.count, 2)
        XCTAssertTrue(accepted.allSatisfy { !$0.source.isPro })
    }

    @MainActor
    func testRestoredTimerPreservesFadeGainBeforeReturning() {
        let defaults = makeDefaults()
        defaults.set(Date().addingTimeInterval(120).timeIntervalSince1970, forKey: "drift.timer.targetWallDate")
        defaults.set(300.0, forKey: "drift.timer.fadeSeconds")
        defaults.set(5, forKey: "drift.timer.fadeMinutes")
        let timer = SleepTimerController(defaults: defaults)
        defer { timer.cancel() }
        var firstGain: Double?

        XCTAssertTrue(timer.restoreIfNeeded(onFade: { firstGain = $0 }, onFinish: {}))

        XCTAssertEqual(timer.currentFadeGain, 0.4, accuracy: 0.01)
        XCTAssertEqual(firstGain ?? -1, 0.4, accuracy: 0.01)
        XCTAssertEqual(timer.fadeMinutes, 5)
        XCTAssertEqual(defaults.double(forKey: "drift.timer.fadeSeconds"), 300)
    }

    @MainActor
    func testTimerDoesNotWakeOrRepeatFullGainOutsideItsFade() async throws {
        let timer = SleepTimerController(defaults: makeDefaults())
        defer { timer.cancel() }
        var gains: [Double] = []
        var ticks = 0
        timer.startForTesting(seconds: 5, fadeSeconds: 1, onTick: { ticks += 1 }) {
            gains.append($0)
        } onFinish: {}

        try await Task.sleep(for: .milliseconds(650))

        XCTAssertEqual(gains, [1])
        XCTAssertEqual(ticks, 1)
        XCTAssertEqual(SleepTimerController.tickInterval(remainingSeconds: 3_600, fadeSeconds: 300), 30)
        XCTAssertEqual(SleepTimerController.tickInterval(remainingSeconds: 300.5, fadeSeconds: 300), 0.5)
        XCTAssertEqual(SleepTimerController.tickInterval(remainingSeconds: 299, fadeSeconds: 300), 0.25)
    }

    @MainActor
    func testMixEditsAreCoalescedAndExplicitFlushSavesTheLatestValue() throws {
        let (model, defaults) = makeModel()
        var edited = model.layers
        for value in [0.3, 0.4, 0.6] {
            edited[0].volume = value
            model.updateLayers(edited, isPro: false)
        }

        XCTAssertEqual(model.layers[0].volume, 0.6)
        XCTAssertNil(defaults.data(forKey: "drift.layers"))
        model.flushPendingMixPersistence()
        let saved = try JSONDecoder().decode(
            [SoundLayer].self,
            from: XCTUnwrap(defaults.data(forKey: "drift.layers"))
        )
        XCTAssertEqual(saved, model.layers)
    }

    @MainActor
    func testSettledMixEditsPersistWithoutAnExplicitFlush() async throws {
        let (model, defaults) = makeModel()
        var edited = model.layers
        edited[0].volume = 0.43
        model.updateLayers(edited, isPro: false)

        try await Task.sleep(for: .milliseconds(550))

        let saved = try JSONDecoder().decode(
            [SoundLayer].self,
            from: XCTUnwrap(defaults.data(forKey: "drift.layers"))
        )
        XCTAssertEqual(saved, model.layers)
    }

    @MainActor
    private func makeModel(
        currentPorts: (() -> [AVAudioSession.Port])? = nil
    ) -> (AppModel, UserDefaults) {
        let defaults = makeDefaults()
        let model = AppModel(
            defaults: defaults,
            arguments: ["-driftSkipOnboarding", "-driftDisableAutoPlay"],
            audioController: currentPorts.map { AudioEngineController(defaults: defaults, currentPorts: $0) }
        )
        addTeardownBlock {
            await MainActor.run {
                model.stopPreview()
                model.sleepTimer.cancel()
                model.flushPendingMixPersistence()
                model.audio.stop()
            }
        }
        return (model, defaults)
    }

    private func makeDefaults() -> UserDefaults {
        let suite = "DriftStateReviewTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        return defaults
    }
}

extension StateReviewRegressionTests {
    private func scene(_ name: String, _ kind: NoiseKind, volume: Double = 0.4) -> SoundSceneSnapshot {
        SoundSceneSnapshot(
            id: UUID(), name: name, layers: [SoundLayer(source: .noise(kind))],
            masterVolume: volume, updatedAt: .now
        )
    }

    @MainActor
    func testDelayedUnlockCannotOverrideNewSelectionOrPause() {
        let (model, _) = makeModel()
        model.selectLibrarySource(.ambient(.ocean), isPro: false)
        model.showPaywall = false
        model.selectLibrarySource(.noise(.brown), isPro: false)
        XCTAssertNil(model.pendingPremiumAction)
        XCTAssertTrue(model.audio.isPlaying)
        model.togglePlayback()
        model.completePendingPremiumAction()
        XCTAssertFalse(model.audio.isPlaying)
        XCTAssertEqual(model.layers.first?.source, .noise(.brown))

        model.togglePlayback()
        model.requestTimer(minutes: 40, fadeMinutes: 10, isPro: false)
        model.audio.pauseFromRemoteCommand()
        model.completePendingPremiumAction()
        XCTAssertFalse(model.sleepTimer.isActive)
        XCTAssertFalse(model.audio.isPlaying)
    }

    @MainActor
    func testApprovalWithoutNewerIntentResumesOnlyOnce() {
        let (model, _) = makeModel()
        model.selectLibrarySource(.ambient(.ocean), isPro: false)
        model.showPaywall = false
        model.completePendingPremiumAction()
        XCTAssertTrue(model.audio.isPlaying)
        XCTAssertEqual(model.layers.map(\.source), [.ambient(.ocean)])
        model.audio.pause()
        model.completePendingPremiumAction()
        XCTAssertFalse(model.audio.isPlaying)
    }

    @MainActor
    func testProEditAppliesWithoutReversingDisconnectPause() throws {
        var ports: [AVAudioSession.Port] = [.headphones]
        let (model, _) = makeModel(currentPorts: { ports })
        model.audio.pauseWhenHeadphonesDisconnect = true
        model.audio.play()
        XCTAssertTrue(model.audio.isPlaying)
        let id = try XCTUnwrap(model.layers.first?.id)
        model.requestReplacement(layerID: id, source: .ambient(.ocean), isPro: false)
        ports = [.builtInSpeaker]
        model.audio.handleRouteDisconnect(previousOutputTypes: [.headphones])
        XCTAssertFalse(model.audio.isPlaying)
        model.completePendingPremiumAction()
        XCTAssertFalse(model.audio.isPlaying)
        XCTAssertEqual(model.layers.first?.source, .ambient(.ocean))
        model.audio.play()
        model.requestThirdLayer(.noise(.green), isPro: false)
        model.completePendingPremiumAction()
        XCTAssertEqual(model.layers.count, 3)
        XCTAssertTrue(model.audio.isPlaying)
    }

    @MainActor
    func testTimerEndMakesPendingPlaybackObsoleteButAllowsSilentEditing() async throws {
        let (model, _) = makeModel()
        for editing in [false, true] {
            model.startTimer(endingAt: Date().addingTimeInterval(1.1), fadeMinutes: 5)
            XCTAssertTrue(model.sleepTimer.isActive)
            if editing {
                model.requestThirdLayer(.ambient(.ocean), isPro: false)
            } else {
                model.selectLibrarySource(.ambient(.ocean), isPro: false)
            }
            try await Task.sleep(for: .milliseconds(1400))
            XCTAssertFalse(model.sleepTimer.isActive)
            model.completePendingPremiumAction()
            XCTAssertFalse(model.audio.isPlaying)
            XCTAssertEqual(model.layers.count, editing ? 3 : 2)
        }
    }

    @MainActor
    func testExternalSceneSwitchInvalidatesStudioSnapshotEvenForIdenticalLayers() {
        let (model, _) = makeModel()
        let old = scene("Old", .white)
        var next = scene("New", .brown, volume: 0.23)
        for identical in [false, true] {
            if identical { next.layers = old.layers }
            model.playScene(old)
            model.showStudio = true
            let draft = model.studioSnapshot()
            ShortcutRequestStore.request(savedSceneID: next.id)
            model.handlePendingShortcut(isPro: true, availableScenes: [old, next])
            XCTAssertFalse(model.showStudio)
            XCTAssertFalse(model.isCurrentStudioSnapshot(draft))
            model.restoreStudioSnapshot(draft, isPro: true)
            XCTAssertEqual(model.activeSceneIdentifier, next.id)
            XCTAssertEqual(model.currentTitle, next.name)
            XCTAssertEqual(model.layers, next.layers)
            XCTAssertEqual(model.audio.masterVolume, next.masterVolume)
        }
    }

    @MainActor
    func testEmptyDraftDoesNotOverwriteLastRestorableMixOrForceDowngrade() {
        let (model, defaults) = makeModel()
        let saved = scene("Saved", .brown)
        model.playScene(saved)
        model.showStudio = true
        model.audio.pause()
        model.toastMessage = nil
        model.updateLayers([], isPro: false)
        model.enforceFreeAccessIfNeeded(isEntitlementResolved: true, isPro: false)
        XCTAssertTrue(model.layers.isEmpty)
        XCTAssertNil(model.toastMessage)
        model.flushPendingMixPersistence()
        let relaunched = AppModel(defaults: defaults, arguments: ["-driftDisableAutoPlay"])
        defer { relaunched.audio.stop() }
        XCTAssertEqual(relaunched.activeSceneIdentifier, saved.id)
        XCTAssertEqual(relaunched.currentTitle, saved.name)
        XCTAssertEqual(relaunched.layers, saved.layers)
    }

    @MainActor
    func testOldEmptyOrCorruptMixCannotOverwriteUnrelatedSavedScene() {
        for data in [Data("[]".utf8), Data("bad".utf8)] {
            let defaults = makeDefaults()
            defaults.set(data, forKey: "drift.layers")
            defaults.set(UUID().uuidString, forKey: "drift.scene.activeID")
            defaults.set("Old name", forKey: "drift.scene.activeName")
            let relaunched = AppModel(defaults: defaults, arguments: ["-driftDisableAutoPlay"])
            XCTAssertNil(relaunched.activeSceneIdentifier)
            XCTAssertNotEqual(relaunched.currentTitle, "Old name")
            XCTAssertNil(defaults.string(forKey: "drift.scene.activeID"))
            XCTAssertNil(defaults.string(forKey: "drift.scene.activeName"))
            XCTAssertTrue(relaunched.hasAudibleMix)
            relaunched.audio.stop()
        }
    }

    @MainActor
    func testEntitlementFallbackNeverTurnsUpQuietLayers() {
        let (model, _) = makeModel()
        model.updateLayers([
            SoundLayer(source: .ambient(.ocean), volume: 0),
            SoundLayer(source: .noise(.green), volume: 0.01)
        ], isPro: true)
        model.enforceFreeAccessIfNeeded(isEntitlementResolved: true, isPro: false)
        XCTAssertEqual(model.layers.map(\.source), [.ambient(.rain), .noise(.pink)])
        XCTAssertEqual(model.layers.map(\.volume), [0, 0.01])
        let muted = SoundLayer(source: .ambient(.ocean), volume: 1, isMuted: true)
        let result = SoundSceneSafety.accessibleLayers([muted], isPro: false)
        XCTAssertTrue(result[0].isMuted)
        XCTAssertLessThanOrEqual(result[0].volume, AmbientKind.rain.mixVolume)
    }

    @MainActor
    func testSilentMixCannotStartPlaybackOrTimersFromAnyEntryPoint() {
        let (model, _) = makeModel()
        for layer in [
            SoundLayer(source: .noise(.pink), isMuted: true),
            SoundLayer(source: .noise(.white), volume: 0),
            SoundLayer(source: .unavailable("removed"))
        ] {
            model.selectLibrarySource(.noise(.brown), isPro: false)
            var silent = scene("Silent", .white)
            silent.layers = [layer]
            model.playScene(silent)
            XCTAssertEqual(model.activeSceneIdentifier, silent.id)
            XCTAssertFalse(model.audio.isPlaying)
            XCTAssertFalse(model.canTogglePlayback)
            model.togglePlayback()
            model.startTimer(minutes: 15, fadeMinutes: 5)
            model.startTimer(endingAt: Date().addingTimeInterval(300), fadeMinutes: 5)
            model.playLastRoutine(isPro: false)
            XCTAssertFalse(model.sleepTimer.isActive)
            XCTAssertFalse(model.audio.isPlaying)
            XCTAssertNil(model.lastTimerRoutine)
        }
        model.updateLayers([.calibrated(source: .noise(.pink))])
        model.playLastRoutine(isPro: false)
        XCTAssertTrue(model.audio.isPlaying)
        XCTAssertTrue(model.sleepTimer.isActive)
    }

    @MainActor
    func testLaunchShortcutTakesPriorityOverAutoplayEvenIfBlocked() {
        let defaults = makeDefaults()
        defaults.set(true, forKey: "drift.playback.autoPlayOnLaunch")
        ShortcutRequestStore.request(.softFocus)
        let model = AppModel(defaults: defaults, arguments: ["-driftSkipOnboarding"])
        defer { model.audio.stop() }
        XCTAssertFalse(model.audio.isPlaying)
        model.handlePendingShortcut(isPro: false)
        model.finishLaunchPlayback()
        XCTAssertTrue(model.showPaywall)
        XCTAssertFalse(model.audio.isPlaying)
        model.completePendingPremiumAction()
        XCTAssertTrue(model.audio.isPlaying)
        XCTAssertEqual(model.layers.map(\.source), ListeningPreset.softFocus.layers.map(\.source))
    }

    @MainActor
    func testOrdinaryLaunchAutoplaysOnlyOnceAndRespectsANewerPause() {
        let defaults = makeDefaults()
        defaults.set(true, forKey: "drift.playback.autoPlayOnLaunch")
        let normal = AppModel(defaults: defaults, arguments: ["-driftSkipOnboarding"])
        normal.finishLaunchPlayback()
        XCTAssertTrue(normal.audio.isPlaying)
        normal.audio.pause()
        normal.finishLaunchPlayback()
        XCTAssertFalse(normal.audio.isPlaying)
        normal.audio.stop()

        let paused = AppModel(defaults: defaults, arguments: ["-driftSkipOnboarding"])
        paused.audio.pause()
        paused.finishLaunchPlayback()
        XCTAssertFalse(paused.audio.isPlaying)
        paused.audio.stop()
    }
}

extension StateReviewRegressionTests {
    @MainActor
    func testDisconnectDuringPausedPaywallCancelsPlayBeforeOrAfterNotification() {
        for notificationArrived in [false, true] {
            var ports: [AVAudioSession.Port] = [.headphones]
            let (model, _) = makeModel(currentPorts: { ports })
            model.audio.pauseWhenHeadphonesDisconnect = true
            model.previewLockedSource(.ambient(.ocean))
            XCTAssertTrue(model.audio.isPlaying)
            model.selectLibrarySource(.ambient(.ocean), isPro: false)
            XCTAssertFalse(model.audio.isPlaying)
            XCTAssertNotNil(model.pendingPremiumAction)
            ports = [.builtInSpeaker]
            if notificationArrived { model.audio.handleRouteDisconnect(previousOutputTypes: [.headphones]) }
            model.completePendingPremiumAction()
            XCTAssertFalse(model.audio.isPlaying)
            XCTAssertNil(model.pendingPremiumAction)
            XCTAssertEqual(model.audio.playbackHealth.lastEvent, .userPaused)
        }
    }

    @MainActor
    func testTimerPaywallTransitionRespectsPauseAndDoesNotDelayRegistration() {
        let (model, _) = makeModel()
        model.audio.play()
        model.requestTimer(minutes: 20, fadeMinutes: 10, isPro: false)
        model.deferPaywallUntilDismissal()
        XCTAssertFalse(model.showPaywall)
        model.audio.pause()
        model.editorSheetDidDismiss(isPro: false)
        model.completePendingPremiumAction()
        XCTAssertFalse(model.showPaywall)
        XCTAssertFalse(model.audio.isPlaying)
        XCTAssertFalse(model.sleepTimer.isActive)

        model.requestTimer(minutes: 20, fadeMinutes: 10, isPro: false)
        model.deferPaywallUntilDismissal()
        model.editorSheetDidDismiss(isPro: true)
        XCTAssertFalse(model.showPaywall)
        XCTAssertTrue(model.audio.isPlaying)
        XCTAssertTrue(model.sleepTimer.isActive)
    }

    @MainActor
    func testFailedDeletionPreservesIdentityAndCommittedDeletionInvalidatesQueuedScene() {
        let (model, _) = makeModel()
        let active = scene("Current", .white)
        let other = scene("Pending", .green)
        model.playScene(active)
        model.audio.pause()
        model.deleteScene(id: active.id) { false }
        XCTAssertEqual(model.activeSceneIdentifier, active.id)
        XCTAssertEqual(model.currentTitle, active.name)
        model.requestScene(other, isPro: false)
        XCTAssertNotNil(model.pendingPremiumAction)
        model.deleteScene(id: other.id) { true }
        model.completePendingPremiumAction()
        XCTAssertFalse(model.audio.isPlaying)
        XCTAssertEqual(model.activeSceneIdentifier, active.id)
        model.deleteScene(id: active.id) { true }
        XCTAssertNil(model.activeSceneIdentifier)
    }

    @MainActor
    func testLaterPreviewSupersedesOldStudioEdit() {
        let (model, _) = makeModel()
        let before = model.layers
        model.requestThirdLayer(.ambient(.ocean), isPro: false)
        model.deferPaywallUntilDismissal()
        model.editorSheetDidDismiss(isPro: false)
        XCTAssertTrue(model.showPaywall)
        model.showPaywall = false
        model.previewLockedSource(.noise(.green))
        model.completePendingPremiumAction()
        XCTAssertEqual(model.layers, before)
        XCTAssertEqual(model.previewingSource, .noise(.green))
        XCTAssertTrue(model.audio.isPlaying)
    }

    @MainActor
    func testCorruptShortcutDoesNotAnnounceAnotherSceneAsPlaying() {
        let (model, _) = makeModel()
        model.playScene(scene("Playing", .pink))
        var invalid = scene("Broken", .brown)
        invalid.layers = []
        ShortcutRequestStore.request(savedSceneID: invalid.id)
        model.handlePendingShortcut(isPro: true, availableScenes: [invalid])
        XCTAssertEqual(model.currentTitle, "Playing")
        XCTAssertEqual(model.toastMessage, AppLocalization.string("Unavailable sound"))
    }
}
