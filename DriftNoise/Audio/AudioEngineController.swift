import AVFoundation
import AudioToolbox
import MediaPlayer
import Observation
import UIKit

@MainActor
@Observable
final class AudioEngineController {
    private(set) var isPlaying = false {
        didSet {
            guard oldValue != isPlaying else { return }
            if !isPlaying && ambientPreparation.playbackLayers != layers {
                ambientPreparation.selectPlayback(on: renderer, isPlaying: false)
                updateRendererGain()
            }
            onPlaybackStateChange?(isPlaying)
            notifyPersonalPlaybackIfNeeded()
        }
    }
    @ObservationIgnored var onPlaybackStateChange: ((Bool) -> Void)?
    @ObservationIgnored var onPlaybackIntentCancelled: (() -> Void)?
    @ObservationIgnored var onPersonalAudioPlayback: (() -> Void)?
    @ObservationIgnored var onPrivateOutputLost: (() -> Void)?
    @ObservationIgnored var canResumePlayback: (() -> Bool)?
    @ObservationIgnored private let currentPorts: () -> [AVAudioSession.Port]
    private(set) var output: PlaybackOutput {
        didSet {
            guard oldValue != output else { return }
            if output.isPersonal { bluetoothPauseProtectionUntil = nil }
            if pauseWhenHeadphonesDisconnect, oldValue.isPersonal, !output.isPersonal {
                // Even when a preview has stopped, an unlock may be waiting
                // to start playback. Invalidate it without changing idle health.
                onPrivateOutputLost?()
            }
            notifyPersonalPlaybackIfNeeded()
        }
    }
    private(set) var lastError: String?
    private(set) var noticeMessage: String?
    private(set) var playbackHealth = PlaybackHealthSnapshot()
    var mixWithOtherAudio = false {
        didSet {
            defaults.set(mixWithOtherAudio, forKey: DefaultsKey.mixWithOtherAudio)
            reconfigureSessionIfNeeded()
        }
    }
    var pauseWhenHeadphonesDisconnect = AudioRoutePolicy.pauseOnDisconnectByDefault {
        didSet {
            defaults.set(
                pauseWhenHeadphonesDisconnect,
                forKey: DefaultsKey.pauseWhenHeadphonesDisconnect
            )
            guard oldValue != pauseWhenHeadphonesDisconnect else { return }
            if wantsPlayback { applyDisconnectPreference() }
            if pauseWhenHeadphonesDisconnect && isRouteHandoffInProgress {
                pauseForDisconnectedOutput()
            }
        }
    }
    var resumeAfterInterruptionEnabled = true {
        didSet {
            defaults.set(
                resumeAfterInterruptionEnabled,
                forKey: DefaultsKey.resumeAfterInterruption
            )
        }
    }
    var masterVolume: Double = 0.78 {
        didSet {
            let normalized = SoundSceneSafety.normalizedMasterVolume(masterVolume)
            guard masterVolume == normalized else {
                masterVolume = normalized
                return
            }
            defaults.set(masterVolume, forKey: DefaultsKey.masterVolume)
            updateRendererGain()
        }
    }

    private var engine = AVAudioEngine()
    private let defaults: UserDefaults
    private let renderer = NoiseRenderer()
    private var sourceNode: AVAudioSourceNode?
    private var limiterNode: AVAudioUnitEffect?
    private var layers: [SoundLayer] = [] {
        didSet {
            if isPlaying && !oldValue.contains(where: \.isAudible) { notifyPersonalPlaybackIfNeeded() }
        }
    }
    private var runtimeGain = 1.0
    private var observers: [NSObjectProtocol] = []
    private var resumeAfterInterruption = false
    private(set) var isSessionInterrupted = false
    private var wantsPlayback = false
    private var hasNowPlayingSession = false
    private var sceneTitle = "Pink Noise"
    private var timerRemainingText: String?
    private var timerEndDate: Date?
    private var timerFadeMinutes: Int?
    private var previousSceneHandler: (() -> Void)?
    private var nextSceneHandler: (() -> Void)?
    private var configurationRecoveryTask: Task<Void, Never>?
    private var routeHandoffRecoveryTask: Task<Void, Never>?
    private var bluetoothPauseProtectionUntil: ContinuousClock.Instant?
    private var remotePauseDecision: (deadline: ContinuousClock.Instant, wasBluetooth: Bool)?
    private var remotePauseDecisionTask: Task<Void, Never>?
    private var pausedNowPlayingRefreshTask: Task<Void, Never>?
    private var isRebuildingGraph = false
    private(set) var isRouteHandoffInProgress = false
    var isRemotePauseDecisionPending: Bool { remotePauseDecision != nil }
    private var interruptionBeganOnPersonalAudio = false
    private var interruptionReasonWasMissing = false
    @ObservationIgnored private var ambientPreparation = AmbientSamplePreparation()
    private var queueCount = 0
    private var queueIndex: Int?
    private var artworkIdentity: String?
    private var cachedArtwork: MPMediaItemArtwork?

    var currentRuntimeGain: Double { runtimeGain }

    /// Read by the artwork at its own cadence, without publishing render callbacks to SwiftUI.
    var visualizationLevels: SIMD3<Float> { renderer.visualizationLevels }

    func setVisualizationEnabled(_ enabled: Bool) {
        renderer.setVisualizationEnabled(enabled)
    }

    init(
        defaults: UserDefaults = .standard,
        currentPorts: @escaping () -> [AVAudioSession.Port] = {
            AVAudioSession.sharedInstance().currentRoute.outputs.map(\.portType)
        }
    ) {
        self.defaults = defaults
        self.currentPorts = currentPorts
        output = PlaybackOutput(ports: currentPorts())
        let storedMixPreference = defaults.object(forKey: DefaultsKey.mixWithOtherAudio) as? Bool
        let didApplyNowPlayingMigration = defaults.bool(
            forKey: DefaultsKey.didApplyNowPlayingSessionMigration
        )
        mixWithOtherAudio = AudioSessionPolicy.resolvedMixPreference(
            storedValue: storedMixPreference,
            didApplyNowPlayingMigration: didApplyNowPlayingMigration
        )
        if !didApplyNowPlayingMigration {
            // Previous releases defaulted to `.mixWithOthers`, which can keep
            // Drift from becoming the system's active Now Playing app. Move
            // every installation to the reliable playback mode once; choices
            // made after this migration remain user-controlled.
            defaults.set(false, forKey: DefaultsKey.mixWithOtherAudio)
            defaults.set(true, forKey: DefaultsKey.didApplyNowPlayingSessionMigration)
        }
        if defaults.object(forKey: DefaultsKey.pauseWhenHeadphonesDisconnect) != nil {
            pauseWhenHeadphonesDisconnect = defaults.bool(forKey: DefaultsKey.pauseWhenHeadphonesDisconnect)
        }
        if defaults.object(forKey: DefaultsKey.masterVolume) != nil {
            masterVolume = SoundSceneSafety.normalizedMasterVolume(
                defaults.double(forKey: DefaultsKey.masterVolume)
            )
        }
        if defaults.object(forKey: DefaultsKey.resumeAfterInterruption) != nil {
            resumeAfterInterruptionEnabled = defaults.bool(forKey: DefaultsKey.resumeAfterInterruption)
        }
        restorePlaybackHealth()
        configureRemoteCommands()
        observeAudioSession()
    }

    func setLayers(_ layers: [SoundLayer]) {
        self.layers = SoundSceneSafety.normalizedLayers(layers)
        let missing = ambientPreparation.request(self.layers, on: renderer, isPlaying: isPlaying)
        updateRendererGain()
        prepareAmbientRecordingsIfNeeded(missing)
        updateNowPlaying()
    }

    /// Updates the audible mix and its public system title as one Now Playing
    /// transaction so the Lock Screen never combines a new source list with a
    /// stale scene name (or vice versa).
    func setScene(title: String, layers: [SoundLayer]) {
        sceneTitle = title
        setLayers(layers)
    }

    private func prepareAmbientRecordingsIfNeeded(_ missing: Set<AmbientKind>) {
        guard !missing.isEmpty else { return }
        let renderer = renderer
        Task { @MainActor [weak self] in
            await Task.detached(priority: .utility) {
                renderer.prepareAmbientSamples(kinds: missing)
            }.value
            guard let self else { return }
            self.ambientPreparation.finish(missing, on: renderer, isPlaying: self.isPlaying)
            self.updateRendererGain()
        }
    }

    /// Applies transient gain (for example a sleep-timer fade) without overwriting
    /// the listener's saved master-volume preference.
    func setRuntimeGain(_ gain: Double) {
        let normalized = gain.isFinite ? max(0, min(gain, 1)) : 1
        guard normalized != runtimeGain else { return }
        runtimeGain = normalized
        updateRendererGain()
    }

    func resetRuntimeGain() {
        setRuntimeGain(1)
    }

    func setSceneTitle(_ title: String) {
        sceneTitle = title
        updateNowPlaying()
    }

    func setTimerPresentation(
        remainingText text: String?,
        endDate: Date? = nil,
        fadeMinutes: Int? = nil
    ) {
        guard timerRemainingText != text
                || timerEndDate != endDate
                || timerFadeMinutes != fadeMinutes else { return }
        timerRemainingText = text
        timerEndDate = endDate
        timerFadeMinutes = fadeMinutes
        updateNowPlaying()
    }

    func setTimerRemainingText(_ text: String?) {
        setTimerPresentation(remainingText: text)
    }

    func configureSceneNavigation(
        previous: @escaping () -> Void,
        next: @escaping () -> Void
    ) {
        previousSceneHandler = previous
        nextSceneHandler = next
    }

    func setSceneNavigationEnabled(_: Bool) {
        let commands = MPRemoteCommandCenter.shared()
        // Continuous noise has no meaningful previous or next track. Keep
        // these commands unavailable even when saved scenes exist; presenting
        // track semantics for a timer-based ambient session is misleading.
        commands.previousTrackCommand.isEnabled = false
        commands.nextTrackCommand.isEnabled = false
    }

    func setSceneQueue(count _: Int, index _: Int?) {
        // Do not publish queue metadata. iOS owns the Now Playing layout, but
        // omitting a media queue and disabling its commands is the clearest
        // representation of a continuous noise session.
        queueCount = 0
        queueIndex = nil
        setSceneNavigationEnabled(false)
        updateNowPlaying()
    }

    func play() {
        cancelRemotePauseDecision()
        cancelRouteHandoff()
        configurationRecoveryTask?.cancel()
        pausedNowPlayingRefreshTask?.cancel()
        noticeMessage = nil
        wantsPlayback = true
        // An explicit Play can repair a missing interruption-ended notification.
        // If activation fails, do not leave a latent request that could start
        // unexpectedly on foregrounding or after a failed timer launch.
        isSessionInterrupted = false
        resumeAfterInterruption = false
        output = PlaybackOutput(ports: currentPorts())
        startPlayback(isRecovery: false)
    }

    private func notifyPersonalPlaybackIfNeeded() {
        guard isPlaying, output.isPersonal, engine.isRunning, layers.contains(where: \.isAudible) else { return }
        onPersonalAudioPlayback?()
    }

    var allowsDeferredPlayback: Bool {
        // A store callback can beat the route-change notification.
        guard !isRemotePauseDecisionPending, !isSessionInterrupted else { return false }
        return !pauseWhenHeadphonesDisconnect || !output.isPersonal
            || PlaybackOutput(ports: currentPorts()).isPersonal
    }

    private func mayRecoverPlayback() -> Bool {
        guard wantsPlayback, !isRemotePauseDecisionPending, !isSessionInterrupted else { return false }
        guard canResumePlayback?() != false else {
            pause()
            return false
        }
        return refreshOutputForPlayback()
    }

    /// Activating or reconfiguring a session can change its output before iOS
    /// posts a route notification. Honor the privacy setting before rendering.
    private func refreshOutputForPlayback(previousWasPersonal: Bool = false) -> Bool {
        let wasPersonal = output.isPersonal || previousWasPersonal
        output = PlaybackOutput(ports: currentPorts())
        if wantsPlayback && pauseWhenHeadphonesDisconnect && wasPersonal && !output.isPersonal {
            pauseForDisconnectedOutput()
            return false
        }
        return true
    }

    @discardableResult
    private func startPlayback(isRecovery: Bool, reportsFailure: Bool = true) -> Bool {
        if isRecovery, !mayRecoverPlayback() { return false }
        // Scene edits and repeated remote Play commands can arrive while audio
        // is already flowing. Session changes have their own explicit path;
        // avoid resetting its configuration and health history on each edit.
        if isPlaying, engine.isRunning, !isSessionInterrupted,
           !isRouteHandoffInProgress, !isRebuildingGraph {
            lastError = nil
            return true
        }
        var finalError: Error?

        // A newly launched app can briefly have no usable hardware format until
        // its playback session is active. Build the graph lazily, then rebuild it
        // once if Core Audio rejected the first configuration.
        for attempt in 1...2 {
            do {
                guard try startAudio(), refreshOutputForPlayback() else { return false }
                hasNowPlayingSession = true
                isPlaying = true
                lastError = nil
                recordHealth(isRecovery ? .recoverySucceeded : .playing, successfulStart: true)
                DiagnosticLog.shared.record("audio.played attempt=\(attempt)")
                updateNowPlaying()
                return true
            } catch {
                finalError = error
                let nsError = error as NSError
                DiagnosticLog.shared.record(
                    "audio.start_failed attempt=\(attempt) domain=\(nsError.domain) code=\(nsError.code)"
                )
                resetGraph()
            }
        }

        isPlaying = false
        if reportsFailure {
            clearPlaybackIntent()
            onPlaybackIntentCancelled?()
            recordHealth(.failed, failure: true)
            let error = finalError ?? AudioStartError.unknown
            lastError = String(
                format: AppLocalization.string("Audio could not start. %@"),
                error.localizedDescription
            )
        } else {
            DiagnosticLog.shared.record("audio.start_failure_deferred_for_route_handoff")
        }
        updateNowPlaying()
        return false
    }

    private func updateRendererGain() {
        renderer.update(layers: ambientPreparation.playbackLayers, masterGain: masterVolume * runtimeGain)
    }

    private func clearPlaybackIntent() {
        configurationRecoveryTask?.cancel()
        cancelRemotePauseDecision()
        cancelRouteHandoff()
        wantsPlayback = false
        resumeAfterInterruption = false
    }

    func pause() {
        clearPlaybackIntent()
        pauseEngine(event: .userPaused)
        onPlaybackIntentCancelled?()
    }

    private func pauseForDisconnectedOutput() {
        clearPlaybackIntent()
        pauseEngine(event: .pausedForRouteChange)
        noticeMessage = AppLocalization.string("Audio paused when headphones disconnected.")
        onPlaybackIntentCancelled?()
    }

    private func pauseEngine(event: PlaybackHealthEvent) {
        engine.pause()
        isPlaying = false
        recordHealth(event)
        DiagnosticLog.shared.record("audio.paused reason=\(event.rawValue)")
        updateNowPlaying()
        retainNowPlayingAfterPause()
    }

    /// Bluetooth case-close pauses can arrive before or just after removal.
    /// Use event times rather than task completion to bound both windows.
    func pauseFromRemoteCommand(at eventTime: ContinuousClock.Instant = .now) {
        if let bluetoothPauseProtectionUntil, eventTime < bluetoothPauseProtectionUntil,
           !pauseWhenHeadphonesDisconnect, !isSessionInterrupted, !output.isPersonal {
            DiagnosticLog.shared.record("audio.remote_pause_during_route_switch")
            return
        }
        guard isPlaying || wantsPlayback else { return }
        let current = PlaybackOutput(ports: currentPorts())
        if output == .headphones || current == .headphones || output == .airPlay
            || isSessionInterrupted || isRouteHandoffInProgress || isRemotePauseDecisionPending {
            pause()
            return
        }
        // The system can already report speaker before the old Bluetooth port
        // arrives in a removal notification. That notification must supply
        // Bluetooth evidence when neither snapshot does.
        let deadline = eventTime.advanced(by: .milliseconds(1500))
        remotePauseDecision = (deadline, output == .bluetooth || current == .bluetooth)
        resumeAfterInterruption = false
        pauseEngine(event: .userPaused)
        remotePauseDecisionTask = Task { @MainActor [weak self] in
            do { try await ContinuousClock().sleep(until: deadline) } catch { return }
            guard !Task.isCancelled else { return }
            self?.finalizeRemotePause()
        }
    }

    private func finalizeRemotePause() {
        guard isRemotePauseDecisionPending else { return }
        clearPlaybackIntent()
        onPlaybackIntentCancelled?()
        DiagnosticLog.shared.record("audio.remote_pause_finalized_as_user_pause")
    }

    func playFromRemoteCommand() {
        guard layers.contains(where: \.isAudible) else { return }
        play()
    }

    private func toggleFromRemoteCommand(at eventTime: ContinuousClock.Instant) {
        isPlaying ? pauseFromRemoteCommand(at: eventTime) : playFromRemoteCommand()
    }

    private func cancelRemotePauseDecision() {
        remotePauseDecisionTask?.cancel()
        remotePauseDecisionTask = nil
        remotePauseDecision = nil
    }

    func toggle() {
        isPlaying ? pause() : play()
    }

    func clearNotice() {
        noticeMessage = nil
    }

    func stop() {
        clearPlaybackIntent()
        hasNowPlayingSession = false
        pausedNowPlayingRefreshTask?.cancel()
        engine.stop()
        isPlaying = false
        recordHealth(.userStopped)
        onPlaybackIntentCancelled?()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    private func startAudio() throws -> Bool {
        renderer.reclaimUnusedAmbientSamples()
        try configureSession(active: true)
        guard refreshOutputForPlayback() else { return false }
        if sourceNode == nil { configureGraph() }
        guard !engine.isRunning else { return true }
        renderer.prepareForPlaybackStart()
        engine.prepare()
        do {
            try engine.start()
            return true
        } catch {
            let nsError = error as NSError
            DiagnosticLog.shared.record(
                "audio.engine_start_failed domain=\(nsError.domain) code=\(nsError.code)"
            )
            throw error
        }
    }

    private func configureGraph() {
        let sessionRate = AVAudioSession.sharedInstance().sampleRate
        let outputRate = engine.outputNode.outputFormat(forBus: 0).sampleRate
        let sampleRate = AudioGraphFormatPolicy.sampleRate(
            sessionSampleRate: sessionRate,
            outputSampleRate: outputRate
        )
        let format = AVAudioFormat(
            standardFormatWithSampleRate: sampleRate,
            channels: AudioGraphFormatPolicy.channelCount
        )!
        let renderer = self.renderer
        let node = AVAudioSourceNode(format: format) { _, _, frameCount, audioBufferList in
            renderer.render(
                frameCount: frameCount,
                audioBufferList: UnsafeMutableAudioBufferListPointer(audioBufferList),
                sampleRate: sampleRate
            )
            return noErr
        }
        let limiterDescription = AudioComponentDescription(
            componentType: kAudioUnitType_Effect,
            componentSubType: kAudioUnitSubType_PeakLimiter,
            componentManufacturer: kAudioUnitManufacturer_Apple,
            componentFlags: 0,
            componentFlagsMask: 0
        )
        let limiter = AVAudioUnitEffect(audioComponentDescription: limiterDescription)
        sourceNode = node
        limiterNode = limiter
        engine.attach(node)
        engine.attach(limiter)
        engine.connect(node, to: limiter, format: format)
        engine.connect(limiter, to: engine.mainMixerNode, format: format)
        AudioUnitSetParameter(
            limiter.audioUnit, kLimiterParam_AttackTime,
            kAudioUnitScope_Global, 0, 0.003, 0
        )
        AudioUnitSetParameter(
            limiter.audioUnit, kLimiterParam_DecayTime,
            kAudioUnitScope_Global, 0, 0.040, 0
        )
        AudioUnitSetParameter(
            limiter.audioUnit, kLimiterParam_PreGain,
            kAudioUnitScope_Global, 0, -1.5, 0
        )
        engine.mainMixerNode.outputVolume = 1
        DiagnosticLog.shared.record("audio.graph_configured sample_rate=\(Int(sampleRate))")
    }

    private func configureSession(active: Bool) throws {
        let session = AVAudioSession.sharedInstance()
        let options = AudioSessionPolicy.categoryOptions(
            mixWithOtherAudio: mixWithOtherAudio
        )

        // Playback already routes to AirPlay and Bluetooth A2DP automatically.
        // Apple only permits allowAirPlay to be set explicitly with playAndRecord;
        // passing it with playback returns paramErr (-50) on physical devices.
        do {
            try session.setCategory(.playback, mode: .default, options: options)
        } catch {
            let nsError = error as NSError
            DiagnosticLog.shared.record(
                "audio.session_category_failed domain=\(nsError.domain) code=\(nsError.code) options=\(options.rawValue)"
            )
            throw error
        }

        applyDisconnectPreference()
        do {
            try session.setPreferredSampleRate(AudioGraphFormatPolicy.canonicalSampleRate)
        } catch {
            let nsError = error as NSError
            DiagnosticLog.shared.record(
                "audio.preferred_rate_unavailable domain=\(nsError.domain) code=\(nsError.code)"
            )
        }

        do {
            try session.setActive(active)
        } catch {
            let nsError = error as NSError
            DiagnosticLog.shared.record(
                "audio.session_active_failed domain=\(nsError.domain) code=\(nsError.code) active=\(active)"
            )
            throw error
        }
    }

    private func applyDisconnectPreference() {
        do {
            try AVAudioSession.sharedInstance().setPrefersInterruptionOnRouteDisconnect(
                pauseWhenHeadphonesDisconnect
            )
        } catch {
            // Older accessories can reject preferences. Keep observing route changes.
            DiagnosticLog.shared.record("audio.disconnect_preference_unavailable code=\((error as NSError).code)")
        }
    }

    private func reconfigureSessionIfNeeded() {
        guard !isRouteHandoffInProgress, mayRecoverPlayback() else { return }
        do {
            try configureSession(active: true)
            guard refreshOutputForPlayback() else { return }
            if !engine.isRunning {
                resetGraph()
                isPlaying = false
                startPlayback(isRecovery: true)
            } else {
                lastError = nil
            }
        } catch {
            lastError = error.localizedDescription
        }
    }

    private func configureRemoteCommands() {
        UIApplication.shared.beginReceivingRemoteControlEvents()
        let commands = MPRemoteCommandCenter.shared()
        commands.playCommand.isEnabled = true
        commands.pauseCommand.isEnabled = true
        commands.togglePlayPauseCommand.isEnabled = true
        commands.stopCommand.isEnabled = true
        commands.previousTrackCommand.isEnabled = false
        commands.nextTrackCommand.isEnabled = false
        commands.skipBackwardCommand.isEnabled = false
        commands.skipForwardCommand.isEnabled = false
        commands.seekBackwardCommand.isEnabled = false
        commands.seekForwardCommand.isEnabled = false
        commands.changePlaybackPositionCommand.isEnabled = false

        commands.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.playFromRemoteCommand() }
            return .success
        }
        commands.pauseCommand.addTarget { [weak self] _ in
            let eventTime = ContinuousClock.now
            Task { @MainActor in self?.pauseFromRemoteCommand(at: eventTime) }
            return .success
        }
        commands.togglePlayPauseCommand.addTarget { [weak self] _ in
            let eventTime = ContinuousClock.now
            Task { @MainActor in self?.toggleFromRemoteCommand(at: eventTime) }
            return .success
        }
        commands.stopCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.stop() }
            return .success
        }
        commands.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.previousSceneHandler?() }
            return .success
        }
        commands.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.nextSceneHandler?() }
            return .success
        }
    }

    private func updateNowPlaying() {
        // Paused sessions stay on the Lock Screen. Stopped sessions must not
        // return when a timer ticks, a scene changes or the queue refreshes.
        guard hasNowPlayingSession else { return }
        guard let presentation = NowPlayingPresentation.make(
            sceneTitle: sceneTitle,
            layers: layers,
            timerSummary: timerSummary,
            queueCount: queueCount,
            queueIndex: queueIndex
        ) else {
            // Never leave stale scene metadata on the Lock Screen when every
            // layer is muted or unavailable.
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: presentation.title,
            MPMediaItemPropertyArtist: presentation.lockScreenSubtitle,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
            MPNowPlayingInfoPropertyExternalContentIdentifier: presentation.artworkSource.sourceIdentifier,
            MPNowPlayingInfoPropertyServiceIdentifier: Bundle.main.bundleIdentifier
                ?? "com.daemonzhao.driftnoise",
            MPNowPlayingInfoPropertyIsLiveStream: presentation.isLiveStream
        ]
        if presentation.timerSummary != nil {
            // Preserve the mix description for destinations that expose album
            // metadata while the visible artist line shows the timer.
            info[MPMediaItemPropertyAlbumTitle] = presentation.sourceSummary
        }
        if let artwork = artwork(for: presentation.artworkSource) {
            info[MPMediaItemPropertyArtwork] = artwork
        }
        if presentation.queueCount > 0 {
            info[MPNowPlayingInfoPropertyPlaybackQueueCount] = presentation.queueCount
            if let queueIndex = presentation.queueIndex {
                info[MPNowPlayingInfoPropertyPlaybackQueueIndex] = queueIndex
            }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func retainNowPlayingAfterPause() {
        pausedNowPlayingRefreshTask?.cancel()
        guard hasNowPlayingSession else { return }
        pausedNowPlayingRefreshTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled, let self, !self.isPlaying else { return }
            // The remote command callback returns before its MainActor work is
            // observed by MediaRemote. Republish once after that transaction so
            // iOS keeps Drift's paused item instead of falling back to generic
            // media recommendations.
            self.updateNowPlaying()
        }
    }

    private var timerSummary: String? {
        guard let timerRemainingText else { return nil }
        var components = [String(format: AppLocalization.string("%@ remaining"), timerRemainingText)]
        if let timerEndDate {
            components.append(String(
                format: AppLocalization.string("Ends at %@"),
                AppLocalization.language.shortTime(timerEndDate)
            ))
        }
        if let timerFadeMinutes {
            components.append(String(
                format: AppLocalization.string("%d min fade"),
                timerFadeMinutes
            ))
        }
        return components.joined(separator: " · ")
    }

    private func artwork(for source: SoundSource) -> MPMediaItemArtwork? {
        let identity = source.sourceIdentifier
        if artworkIdentity == identity { return cachedArtwork }
        let image: UIImage?
        switch source {
        case .ambient(let kind):
            image = UIImage(named: kind.sceneAssetName)
        case .noise(let kind):
            image = noiseArtwork(for: kind)
        case .unavailable:
            image = nil
        }
        artworkIdentity = identity
        cachedArtwork = image.map { image in
            MPMediaItemArtwork(boundsSize: image.size) { size in
                guard size.width > 0, size.height > 0 else { return image }
                return UIGraphicsImageRenderer(size: size).image { _ in
                    image.draw(in: CGRect(origin: .zero, size: size))
                }
            }
        }
        return cachedArtwork
    }

    private func noiseArtwork(for kind: NoiseKind) -> UIImage {
        let size = CGSize(width: 600, height: 600)
        return UIGraphicsImageRenderer(size: size).image { context in
            let rectangle = CGRect(origin: .zero, size: size)
            UIColor(red: 0.035, green: 0.045, blue: 0.085, alpha: 1).setFill()
            context.fill(rectangle)
            let accent = UIColor(kind.color)
            for ring in 0..<5 {
                let inset = CGFloat(72 + ring * 38)
                accent.withAlphaComponent(0.30 - CGFloat(ring) * 0.045).setStroke()
                let path = UIBezierPath(ovalIn: rectangle.insetBy(
                    dx: inset,
                    dy: inset + CGFloat(ring % 2) * 16
                ))
                path.lineWidth = 8
                path.stroke()
            }
            accent.withAlphaComponent(0.42).setFill()
            UIBezierPath(ovalIn: rectangle.insetBy(dx: 172, dy: 172)).fill()
        }
    }

    private func handleInterruptionBegan(reason: AVAudioSession.InterruptionReason?) {
        if reason == .routeDisconnected {
            // The interruption itself can be the only removal notification.
            handleRouteDisconnect(previousOutputTypes: [])
            return
        }
        if isSessionInterrupted {
            // A duplicate untyped event must never downgrade a known interruption.
            if reason != nil { interruptionReasonWasMissing = false }
            return
        }
        let current = PlaybackOutput(ports: currentPorts())
        interruptionReasonWasMissing = reason == nil
        let hadPersonalOutput = output.isPersonal || current.isPersonal
        let shouldKeepIntent = wantsPlayback && !isRemotePauseDecisionPending
        cancelRouteHandoff()
        configurationRecoveryTask?.cancel()
        interruptionBeganOnPersonalAudio = hadPersonalOutput
        isSessionInterrupted = true
        resumeAfterInterruption = shouldKeepIntent
        if shouldKeepIntent {
            pauseEngine(event: .interrupted)
        } else if isRemotePauseDecisionPending {
            clearPlaybackIntent()
            onPlaybackIntentCancelled?()
        }
        DiagnosticLog.shared.record("audio.interruption_began personal=\(hadPersonalOutput)")
    }

    private func handleInterruptionEnded(shouldResume: Bool) {
        guard isSessionInterrupted else { return }
        isSessionInterrupted = false
        let current = PlaybackOutput(ports: currentPorts())
        let personalOutputDisappeared = interruptionBeganOnPersonalAudio && !current.isPersonal
        let allowed = PlaybackRecoveryPolicy.shouldResumeAfterInterruption(
            wasPlayingBeforeInterruption: resumeAfterInterruption,
            userStillWantsPlayback: wantsPlayback,
            resumeEnabled: resumeAfterInterruptionEnabled,
            systemShouldResume: shouldResume
        )
        // Legacy, untyped Bluetooth events sometimes arrive without shouldResume.
        // Only a confirmed handoff may use this fallback. Phone/Siri interruptions
        // with a reported reason always require permission to resume.
        let legacyHandoff = interruptionReasonWasMissing && isRouteHandoffInProgress
            && resumeAfterInterruption && resumeAfterInterruptionEnabled
        interruptionBeganOnPersonalAudio = false
        interruptionReasonWasMissing = false
        resumeAfterInterruption = false
        output = current
        guard wantsPlayback else { return }
        if personalOutputDisappeared && pauseWhenHeadphonesDisconnect {
            pauseForDisconnectedOutput()
        } else if !allowed && !legacyHandoff {
            clearPlaybackIntent()
            onPlaybackIntentCancelled?()
        } else if isRouteHandoffInProgress || personalOutputDisappeared {
            beginRouteHandoffRecovery(trigger: "interruption_ended", initialDelay: .milliseconds(80))
        } else {
            recordHealth(.resumedAfterInterruption)
            startPlayback(isRecovery: true)
        }
    }

    private func handleRouteChange(
        reason: AVAudioSession.RouteChangeReason,
        previous: [AVAudioSession.Port],
        at eventTime: ContinuousClock.Instant
    ) {
        if reason == .oldDeviceUnavailable {
            handleRouteDisconnect(previousOutputTypes: previous, at: eventTime)
        } else if reason == .override {
            // An explicit output selection is not an accessory disappearing.
            output = PlaybackOutput(ports: currentPorts())
        } else {
            // Some devices report only a category/configuration change. Check
            // the old output before replacing the last known personal route.
            _ = refreshOutputForPlayback(
                previousWasPersonal: AudioRoutePolicy.removedPersonalAudioOutput(previous)
            )
        }
    }

    private func observeAudioSession() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
            let reason = (note.userInfo?[AVAudioSessionInterruptionReasonKey] as? UInt)
                .flatMap(AVAudioSession.InterruptionReason.init(rawValue:))
            let options = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            Task { @MainActor in
                if type == .began {
                    self?.handleInterruptionBegan(reason: reason)
                } else {
                    self?.handleInterruptionEnded(
                        shouldResume: AVAudioSession.InterruptionOptions(rawValue: options).contains(.shouldResume)
                    )
                }
            }
        })

        observers.append(center.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let eventTime = ContinuousClock.now
            let reason = (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt)
                .flatMap(AVAudioSession.RouteChangeReason.init(rawValue:)) ?? .unknown
            let previous = (note.userInfo?[AVAudioSessionRouteChangePreviousRouteKey]
                as? AVAudioSessionRouteDescription)?.outputs.map(\.portType) ?? []
            Task { @MainActor in
                self?.handleRouteChange(reason: reason, previous: previous, at: eventTime)
            }
        })

        observers.append(center.addObserver(
            forName: AVAudioSession.mediaServicesWereResetNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.rebuildGraphAfterMediaServicesReset() }
        })

        observers.append(center.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: nil,
            queue: .main
        ) { [weak self] note in
            Task { @MainActor in
                guard let self,
                      note.object as AnyObject? === self.engine,
                      self.wantsPlayback,
                      !self.isRemotePauseDecisionPending,
                      !self.isRebuildingGraph else { return }
                if self.isRouteHandoffInProgress {
                    DiagnosticLog.shared.record(
                        "audio.engine_configuration_deferred_to_route_handoff"
                    )
                    return
                }
                self.scheduleConfigurationRecovery()
            }
        })
    }

    private func rebuildGraphAfterMediaServicesReset() {
        DiagnosticLog.shared.record("audio.media_services_reset")
        let shouldResume = wantsPlayback
            && !isRemotePauseDecisionPending
            && !isSessionInterrupted
        recordHealth(.recoveringMediaServices)
        resetGraph(recreateEngine: true)
        isPlaying = false
        if isRouteHandoffInProgress, shouldResume {
            beginRouteHandoffRecovery(
                trigger: "media_services_reset_during_handoff",
                initialDelay: .milliseconds(120)
            )
        } else if shouldResume {
            startPlayback(isRecovery: true)
        }
    }

    private func scheduleConfigurationRecovery() {
        configurationRecoveryTask?.cancel()
        let renderEpochAtNotification = renderer.renderEpoch
        configurationRecoveryTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled,
                  let self,
                  !self.isRouteHandoffInProgress,
                  self.mayRecoverPlayback() else { return }
            if self.engine.isRunning,
               self.renderer.renderEpoch != renderEpochAtNotification {
                self.isPlaying = true
                self.lastError = nil
                self.updateNowPlaying()
                DiagnosticLog.shared.record(
                    "audio.engine_configuration_preserved_live_graph"
                )
                return
            }
            DiagnosticLog.shared.record("audio.engine_configuration_changed")
            self.recordHealth(.recoveringConfiguration)
            self.isRebuildingGraph = true
            self.resetGraph()
            self.isRebuildingGraph = false
            self.isPlaying = false
            self.startPlayback(isRecovery: true)
        }
    }

    /// Route selection belongs to iOS for a playback session. Bluetooth removal
    /// can produce route, interruption and graph-change notifications in any
    /// order. Once old-device removal is confirmed, this controller owns the
    /// handoff until playback starts on the settled route or the user cancels.
    func handleRouteDisconnect(
        previousOutputTypes: [AVAudioSession.Port],
        at eventTime: ContinuousClock.Instant = .now
    ) {
        let removedBluetooth = previousOutputTypes.isEmpty
            ? (output == .bluetooth || remotePauseDecision?.wasBluetooth == true)
            : previousOutputTypes.contains(where: AudioRoutePolicy.isBluetoothOutput)
        let current = PlaybackOutput(ports: currentPorts())
        output = current
        guard wantsPlayback else { return }
        // Between two sets of headphones there is no speaker exposure.
        // Preserve a prior pause and let the engine handle the format change.
        if current.isPersonal {
            if !isRemotePauseDecisionPending && !isSessionInterrupted { scheduleConfigurationRecovery() }
            return
        }
        if pauseWhenHeadphonesDisconnect {
            pauseForDisconnectedOutput()
            return
        }
        let removedPersonal = AudioRoutePolicy.removedPersonalAudioOutput(previousOutputTypes)
        if let remotePauseDecision {
            guard removedBluetooth, eventTime < remotePauseDecision.deadline else {
                finalizeRemotePause()
                return
            }
            cancelRemotePauseDecision()
        }
        if isSessionInterrupted {
            // Some older Bluetooth stacks report only an untyped began plus a
            // confirmed headset loss. Never probe during a known interruption.
            guard interruptionReasonWasMissing, resumeAfterInterruptionEnabled,
                  resumeAfterInterruption else { return }
            if !removedPersonal {
                isRouteHandoffInProgress = true
                return
            }
            isSessionInterrupted = false
            resumeAfterInterruption = false
        }
        if removedBluetooth {
            bluetoothPauseProtectionUntil = eventTime.advanced(by: .milliseconds(300))
        } else if !previousOutputTypes.isEmpty {
            bluetoothPauseProtectionUntil = nil
        }
        beginRouteHandoffRecovery(
            trigger: removedPersonal ? "personal_output_removed" : "old_device_unavailable",
            initialDelay: .zero
        )
    }

    private func beginRouteHandoffRecovery(trigger: String, initialDelay: Duration) {
        guard mayRecoverPlayback() else { return }
        configurationRecoveryTask?.cancel()
        routeHandoffRecoveryTask?.cancel()
        isRouteHandoffInProgress = true
        lastError = nil
        DiagnosticLog.shared.record("audio.route_handoff_started trigger=\(trigger)")

        routeHandoffRecoveryTask = Task { @MainActor [weak self] in
            guard !Task.isCancelled, let self else { return }

            // A playback session can migrate an already-running graph between
            // output devices on its own. Observe actual render callbacks rather
            // than trusting AVAudioEngine.isRunning: if frames are still being
            // pulled after the route settles, preserve the graph and its sample
            // timeline instead of introducing a stop/restart gap.
            if self.engine.isRunning && !self.isSessionInterrupted {
                let epochBeforeRouteSettled = self.renderer.renderEpoch
                try? await Task.sleep(for: .milliseconds(90))
                guard !Task.isCancelled,
                      self.mayRecoverPlayback() else { return }
                if self.engine.isRunning,
                   self.renderer.renderEpoch != epochBeforeRouteSettled {
                    self.isPlaying = true
                    self.lastError = nil
                    self.recordHealth(.recoverySucceeded, successfulStart: true)
                    self.updateNowPlaying()
                    DiagnosticLog.shared.record("audio.route_handoff_preserved_live_graph")
                    self.completeRouteHandoffIfNeeded()
                    return
                }
                DiagnosticLog.shared.record("audio.route_handoff_live_graph_stalled")
            }

            let delays: [Duration] = [
                initialDelay,
                .milliseconds(120),
                .milliseconds(350),
                .milliseconds(700),
                .milliseconds(1_400),
                .milliseconds(2_600)
            ]

            for (index, delay) in delays.enumerated() {
                try? await Task.sleep(for: delay)
                guard !Task.isCancelled,
                      self.mayRecoverPlayback() else { return }
                let attempt = index + 1
                let isFinalAttempt = attempt == delays.count
                self.recordHealth(.recoveringConfiguration)
                self.isRebuildingGraph = true

                // isRunning can remain true while an AVAudioEngine graph is
                // silent after Bluetooth removal. Rebuilding is intentional;
                // the renderer keeps its loop positions, so content continues
                // without restarting recordings from the beginning.
                self.resetGraph()
                if attempt > 1 {
                    try? AVAudioSession.sharedInstance().setActive(false)
                }
                self.isRebuildingGraph = false
                self.isPlaying = false
                DiagnosticLog.shared.record(
                    "audio.route_handoff_attempt index=\(attempt) final=\(isFinalAttempt)"
                )
                let started = self.startPlayback(
                    isRecovery: true,
                    reportsFailure: isFinalAttempt
                )
                if started {
                    self.completeRouteHandoffIfNeeded()
                    return
                }
            }
            DiagnosticLog.shared.record("audio.route_handoff_exhausted")
        }
    }

    private func completeRouteHandoffIfNeeded() {
        guard isRouteHandoffInProgress else { return }
        routeHandoffRecoveryTask?.cancel()
        routeHandoffRecoveryTask = nil
        isRouteHandoffInProgress = false
        isSessionInterrupted = false
        resumeAfterInterruption = false
        interruptionBeganOnPersonalAudio = false
        lastError = nil
        noticeMessage = AppLocalization.string("Audio continued on the available output.")
        DiagnosticLog.shared.record(
            "audio.route_handoff_succeeded outputs=\(AVAudioSession.sharedInstance().currentRoute.outputs.map { $0.portType.rawValue }.joined(separator: ","))"
        )
    }

    private func cancelRouteHandoff() {
        routeHandoffRecoveryTask?.cancel()
        routeHandoffRecoveryTask = nil
        bluetoothPauseProtectionUntil = nil
        isRouteHandoffInProgress = false
        interruptionBeganOnPersonalAudio = false
    }

    var diagnosticContextLines: [String] {
        let session = AVAudioSession.sharedInstance()
        let healthDate = playbackHealth.lastSuccessfulStart.map {
            ISO8601DateFormatter().string(from: $0)
        } ?? "none"
        return [
            "is_playing=\(isPlaying)",
            "wants_playback=\(wantsPlayback)",
            "engine_running=\(engine.isRunning)",
            "session_interrupted=\(isSessionInterrupted)",
            "route_handoff_in_progress=\(isRouteHandoffInProgress)",
            "remote_pause_decision_pending=\(isRemotePauseDecisionPending)",
            "mix_with_other_audio=\(mixWithOtherAudio)",
            "pause_when_headphones_disconnect=\(pauseWhenHeadphonesDisconnect)",
            "resume_after_interruption=\(resumeAfterInterruptionEnabled)",
            "master_volume=\(String(format: "%.2f", masterVolume))",
            "health_event=\(playbackHealth.lastEvent.rawValue)",
            "recovery_count=\(playbackHealth.recoveryCount)",
            "failure_count=\(playbackHealth.failureCount)",
            "last_successful_start=\(healthDate)",
            "audio_category=\(session.category.rawValue)",
            "audio_mode=\(session.mode.rawValue)",
            "sample_rate=\(Int(session.sampleRate))",
            "io_buffer_duration=\(String(format: "%.6f", session.ioBufferDuration))",
            "current_outputs=\(session.currentRoute.outputs.map { $0.portType.rawValue }.joined(separator: ","))",
            "current_inputs=\(session.currentRoute.inputs.map { $0.portType.rawValue }.joined(separator: ","))",
            "other_audio_playing=\(session.isOtherAudioPlaying)"
        ]
    }

    func verifyPlaybackHealth() {
        guard mayRecoverPlayback(), !isRouteHandoffInProgress,
              !engine.isRunning, !isRebuildingGraph else { return }
        DiagnosticLog.shared.record("audio.foreground_health_recovery")
        recordHealth(.recoveringForeground)
        isRebuildingGraph = true
        resetGraph()
        isRebuildingGraph = false
        isPlaying = false
        startPlayback(isRecovery: true)
    }

    private func restorePlaybackHealth() {
        playbackHealth = PlaybackHealthSnapshot(
            lastEvent: defaults.string(forKey: DefaultsKey.healthEvent)
                .flatMap(PlaybackHealthEvent.init(rawValue:)) ?? .ready,
            recoveryCount: defaults.integer(forKey: DefaultsKey.recoveryCount),
            failureCount: defaults.integer(forKey: DefaultsKey.failureCount),
            lastSuccessfulStart: defaults.object(forKey: DefaultsKey.lastSuccessfulStart) as? Date
        )
    }

    private func recordHealth(
        _ event: PlaybackHealthEvent,
        successfulStart: Bool = false,
        failure: Bool = false
    ) {
        playbackHealth.lastEvent = event
        if event == .recoverySucceeded { playbackHealth.recoveryCount += 1 }
        if failure { playbackHealth.failureCount += 1 }
        if successfulStart { playbackHealth.lastSuccessfulStart = .now }
        defaults.set(event.rawValue, forKey: DefaultsKey.healthEvent)
        defaults.set(playbackHealth.recoveryCount, forKey: DefaultsKey.recoveryCount)
        defaults.set(playbackHealth.failureCount, forKey: DefaultsKey.failureCount)
        defaults.set(playbackHealth.lastSuccessfulStart, forKey: DefaultsKey.lastSuccessfulStart)
    }

    private func resetGraph(recreateEngine: Bool = false) {
        engine.stop()
        if let sourceNode {
            engine.disconnectNodeOutput(sourceNode)
            engine.detach(sourceNode)
        }
        if let limiterNode {
            engine.disconnectNodeOutput(limiterNode)
            engine.detach(limiterNode)
        }
        self.sourceNode = nil
        self.limiterNode = nil
        engine.reset()
        if recreateEngine { engine = AVAudioEngine() }
    }

    private enum DefaultsKey {
        static let mixWithOtherAudio = "drift.audio.mixWithOtherAudio"
        static let didApplyNowPlayingSessionMigration =
            "drift.audio.didApplyNowPlayingSessionMigrationV1"
        static let pauseWhenHeadphonesDisconnect = "drift.audio.pauseOnRouteChange"
        static let resumeAfterInterruption = "drift.audio.resumeAfterInterruption"
        static let masterVolume = "drift.audio.masterVolume"
        static let healthEvent = "drift.audio.health.event"
        static let recoveryCount = "drift.audio.health.recoveryCount"
        static let failureCount = "drift.audio.health.failureCount"
        static let lastSuccessfulStart = "drift.audio.health.lastSuccessfulStart"
    }

    private enum AudioStartError: LocalizedError {
        case unknown

        var errorDescription: String? { AppLocalization.string("Unknown error") }
    }
}

enum AudioGraphFormatPolicy {
    static let channelCount: AVAudioChannelCount = 2
    static let canonicalSampleRate = 48_000.0

    static func sampleRate(sessionSampleRate: Double, outputSampleRate: Double) -> Double {
        canonicalSampleRate
    }
}

enum AudioSessionPolicy {
    static func resolvedMixPreference(
        storedValue: Bool?,
        didApplyNowPlayingMigration: Bool
    ) -> Bool {
        guard didApplyNowPlayingMigration else { return false }
        return storedValue ?? false
    }

    static func categoryOptions(
        mixWithOtherAudio: Bool
    ) -> AVAudioSession.CategoryOptions {
        mixWithOtherAudio ? [.mixWithOthers] : []
    }
}
