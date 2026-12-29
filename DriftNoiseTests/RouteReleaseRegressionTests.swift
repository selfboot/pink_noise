import AVFoundation
import MediaPlayer
import XCTest
@testable import DriftNoise

final class RouteReleaseRegressionTests: XCTestCase {
    private final class Route {
        var output: AVAudioSession.Port

        init(_ output: AVAudioSession.Port) {
            self.output = output
        }
    }

    @MainActor
    private func makeController(_ route: Route) -> (AudioEngineController, UserDefaults) {
        let suite = "DriftNoise.RouteRelease.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        let audio = AudioEngineController(defaults: defaults, currentPorts: { [route.output] })
        audio.setLayers([SoundLayer(source: .noise(.pink))])
        addTeardownBlock {
            await MainActor.run {
                audio.stop()
                UserDefaults.standard.removePersistentDomain(forName: suite)
            }
        }
        return (audio, defaults)
    }

    @MainActor
    private func postRouteChange(_ reason: AVAudioSession.RouteChangeReason) async throws {
        NotificationCenter.default.post(
            name: AVAudioSession.routeChangeNotification,
            object: nil,
            userInfo: [AVAudioSessionRouteChangeReasonKey: reason.rawValue]
        )
        try await Task.sleep(for: .milliseconds(65))
    }

    @MainActor
    func testWiredAndUSBRemotePauseIsFinalBeforeUnplug() async throws {
        for port in [AVAudioSession.Port.headphones, .usbAudio] {
            let route = Route(port)
            let (audio, _) = makeController(route)
            audio.play()
            XCTAssertTrue(audio.isPlaying)
            audio.pauseFromRemoteCommand()
            XCTAssertFalse(audio.isPlaying)
            XCTAssertFalse(audio.isRemotePauseDecisionPending)
            route.output = .builtInSpeaker
            audio.handleRouteDisconnect(previousOutputTypes: [port])
            try await Task.sleep(for: .milliseconds(250))
            audio.verifyPlaybackHealth()
            XCTAssertFalse(audio.isRouteHandoffInProgress)
            XCTAssertFalse(audio.isPlaying)
            XCTAssertEqual(audio.playbackHealth.lastEvent, .userPaused)
            audio.stop()
        }
    }

    @MainActor
    func testDefaultUnplugDuringPlaybackContinuesButWiredHandoffAcceptsPause() async throws {
        let route = Route(.headphones)
        let (audio, _) = makeController(route)
        XCTAssertFalse(audio.pauseWhenHeadphonesDisconnect)
        audio.play()
        route.output = .builtInSpeaker
        audio.handleRouteDisconnect(previousOutputTypes: [.headphones])
        try await Task.sleep(for: .milliseconds(350))
        XCTAssertTrue(audio.isPlaying)
        XCTAssertEqual(audio.output, .local)
        route.output = .headphones
        try await postRouteChange(.newDeviceAvailable)
        route.output = .builtInSpeaker
        audio.handleRouteDisconnect(previousOutputTypes: [.headphones])
        audio.pauseFromRemoteCommand()
        XCTAssertFalse(audio.isPlaying)
        XCTAssertFalse(audio.isRouteHandoffInProgress)
    }

    @MainActor
    func testUnknownRemovalDoesNotUndoRemotePauseWithoutBluetoothEvidence() {
        let (audio, _) = makeController(Route(.builtInSpeaker))
        audio.play()
        audio.pauseFromRemoteCommand()
        audio.handleRouteDisconnect(previousOutputTypes: [])
        audio.verifyPlaybackHealth()
        XCTAssertFalse(audio.isRemotePauseDecisionPending)
        XCTAssertFalse(audio.isRouteHandoffInProgress)
        XCTAssertFalse(audio.isPlaying)
    }

    @MainActor
    func testBluetoothPauseExpiresEvenWhenMainActorHasNotRunTheTimeoutTask() {
        let route = Route(.bluetoothLE)
        let (audio, _) = makeController(route)
        audio.play()
        let now = ContinuousClock.now
        audio.pauseFromRemoteCommand(at: now.advanced(by: .seconds(-2)))
        XCTAssertTrue(audio.isRemotePauseDecisionPending)
        route.output = .builtInSpeaker
        audio.handleRouteDisconnect(previousOutputTypes: [.bluetoothLE], at: now)
        XCTAssertFalse(audio.isRemotePauseDecisionPending)
        XCTAssertFalse(audio.isRouteHandoffInProgress)
        XCTAssertFalse(audio.isPlaying)
    }

    @MainActor
    func testBluetoothLatePauseWindowSurvivesSuccessfulHandoffAndExpires() async throws {
        let route = Route(.bluetoothA2DP)
        let (audio, _) = makeController(route)
        audio.play()
        route.output = .builtInSpeaker
        let removal = ContinuousClock.now
        audio.handleRouteDisconnect(previousOutputTypes: [.bluetoothA2DP], at: removal)
        try await Task.sleep(for: .milliseconds(420))
        XCTAssertFalse(audio.isRouteHandoffInProgress)
        XCTAssertTrue(audio.isPlaying)
        // Use receipt timestamps so main-thread scheduling doesn't change the test.
        audio.pauseFromRemoteCommand(at: removal.advanced(by: .milliseconds(180)))
        XCTAssertTrue(audio.isPlaying)
        XCTAssertFalse(audio.isRemotePauseDecisionPending)
        audio.pauseFromRemoteCommand(at: removal.advanced(by: .milliseconds(310)))
        XCTAssertFalse(audio.isPlaying)
    }

    @MainActor
    func testPrivacySettingProtectsAgainstUnannouncedLossOfPersonalOutput() async throws {
        let route = Route(.bluetoothHFP)
        let (audio, _) = makeController(route)
        audio.pauseWhenHeadphonesDisconnect = true
        for reason in [AVAudioSession.RouteChangeReason.categoryChange, .unknown, .routeConfigurationChange] {
            route.output = .bluetoothHFP
            audio.play()
            XCTAssertTrue(audio.isPlaying)
            route.output = .builtInSpeaker
            try await postRouteChange(reason)
            XCTAssertEqual(audio.output, .local)
            XCTAssertFalse(audio.isPlaying)
            audio.verifyPlaybackHealth()
            XCTAssertFalse(audio.isPlaying)
            XCTAssertEqual(audio.playbackHealth.lastEvent, .pausedForRouteChange)
        }
    }

    @MainActor
    func testPrivacySettingAllowsExplicitOutputOverride() async throws {
        let route = Route(.headphones)
        let (audio, _) = makeController(route)
        audio.pauseWhenHeadphonesDisconnect = true
        audio.play()
        try await Task.sleep(for: .milliseconds(100))
        route.output = .builtInSpeaker
        try await postRouteChange(.override)
        XCTAssertEqual(audio.output, .local)
        XCTAssertTrue(audio.isPlaying)
    }

    @MainActor
    func testRemotePlaySkipsMutedUnavailableAndZeroVolumeLayers() {
        let (audio, _) = makeController(Route(.headphones))
        audio.setLayers([
            SoundLayer(source: .noise(.pink), isMuted: true),
            SoundLayer(source: .noise(.brown), volume: 0),
            SoundLayer(source: .unavailable("removed"))
        ])
        audio.playFromRemoteCommand()
        XCTAssertFalse(audio.isPlaying)
        audio.setLayers([SoundLayer(source: .noise(.pink))])
        audio.playFromRemoteCommand()
        XCTAssertTrue(audio.isPlaying)
    }

    @MainActor
    func testStopSuppressesMetadataUntilNewPlaybackButPauseKeepsControls() async throws {
        let (audio, _) = makeController(Route(.builtInSpeaker))
        let center = MPNowPlayingInfoCenter.default()
        audio.play()
        audio.setTimerPresentation(remainingText: "2 min")
        audio.pause()
        XCTAssertNotNil(center.nowPlayingInfo)
        audio.stop()
        XCTAssertNil(center.nowPlayingInfo)
        audio.setTimerPresentation(remainingText: "1 min")
        audio.setScene(title: "Edited", layers: [SoundLayer(source: .noise(.brown))])
        audio.setSceneQueue(count: 1, index: 0)
        try await Task.sleep(for: .milliseconds(420))
        XCTAssertNil(center.nowPlayingInfo)
        audio.playFromRemoteCommand()
        XCTAssertEqual(center.nowPlayingInfo?[MPMediaItemPropertyTitle] as? String, "Edited")
    }

    @MainActor
    func testSpeakerOnboardingPreservesFirstHeadphoneReminder() {
        let route = Route(.builtInSpeaker)
        let (audio, defaults) = makeController(route)
        defaults.set(true, forKey: "drift.experience.didShowVolumeReminder")
        let model = AppModel(defaults: defaults, arguments: ["-driftDisableAutoPlay"], audioController: audio)
        model.completeOnboarding(intent: .travel)
        XCTAssertFalse(defaults.bool(forKey: "drift.experience.didShowHeadphoneVolumeReminder"))
        audio.pause()
        model.toastMessage = nil
        route.output = .headphones
        model.togglePlayback()
        XCTAssertTrue(audio.isPlaying)
        XCTAssertTrue(defaults.bool(forKey: "drift.experience.didShowHeadphoneVolumeReminder"))
        XCTAssertEqual(model.toastMessage, AppLocalization.string("Keep the volume at a comfortable level"))
        model.toastMessage = nil
        audio.pause()
        model.togglePlayback()
        XCTAssertNil(model.toastMessage)
    }

    @MainActor
    func testFirstAudibleLayerOnExistingHeadphonesPrioritizesVolumeReminder() {
        let (audio, defaults) = makeController(Route(.headphones))
        let model = AppModel(defaults: defaults, arguments: ["-driftDisableAutoPlay"], audioController: audio)
        let layer = SoundLayer(source: .noise(.brown))
        var muted = layer
        muted.isMuted = true
        audio.setLayers([muted])
        audio.play()
        XCTAssertTrue(audio.isPlaying)
        XCTAssertFalse(defaults.bool(forKey: "drift.experience.didShowHeadphoneVolumeReminder"))
        audio.setLayers([layer])
        model.toastMessage = "Saved scene"
        XCTAssertEqual(model.toastMessage, AppLocalization.string("Keep the volume at a comfortable level"))
        model.toastMessage = nil
        XCTAssertEqual(model.toastMessage, "Saved scene")
    }

    @MainActor
    func testHeadphoneReminderFollowsLiveRouteAndRespectsUserPreference() async throws {
        let route = Route(.builtInSpeaker)
        let (audio, defaults) = makeController(route)
        let model = AppModel(defaults: defaults, arguments: ["-driftDisableAutoPlay"], audioController: audio)
        model.volumeReminderEnabled = false
        audio.play()
        route.output = .bluetoothA2DP
        try await postRouteChange(.newDeviceAvailable)
        XCTAssertNil(model.toastMessage)
        route.output = .builtInSpeaker
        try await postRouteChange(.override)
        model.volumeReminderEnabled = true
        route.output = .bluetoothLE
        try await postRouteChange(.newDeviceAvailable)
        XCTAssertEqual(model.toastMessage, AppLocalization.string("Keep the volume at a comfortable level"))
    }
}
