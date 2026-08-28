import AVFoundation
import AudioToolbox
import MediaPlayer
import Observation
import UIKit

@MainActor
@Observable
final class AudioEngineController {
    private(set) var isPlaying = false
    private(set) var lastError: String?
    private(set) var noticeMessage: String?
    private(set) var playbackHealth = PlaybackHealthSnapshot()
    var mixWithOtherAudio = false {
        didSet {
            UserDefaults.standard.set(mixWithOtherAudio, forKey: DefaultsKey.mixWithOtherAudio)
            reconfigureSessionIfNeeded()
        }
    }
    var pauseWhenHeadphonesDisconnect = AudioRoutePolicy.pauseOnDisconnectByDefault {
        didSet {
            UserDefaults.standard.set(
                pauseWhenHeadphonesDisconnect,
                forKey: DefaultsKey.pauseWhenHeadphonesDisconnect
            )
        }
    }
    var resumeAfterInterruptionEnabled = true {
        didSet {
            UserDefaults.standard.set(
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
            UserDefaults.standard.set(masterVolume, forKey: DefaultsKey.masterVolume)
            updateRendererGain()
        }
    }

    private var engine = AVAudioEngine()
    private let renderer = NoiseRenderer()
    private var sourceNode: AVAudioSourceNode?
    private var limiterNode: AVAudioUnitEffect?
    private var layers: [SoundLayer] = []
    private var runtimeGain = 1.0
    private var observers: [NSObjectProtocol] = []
    private var resumeAfterInterruption = false
    private(set) var isSessionInterrupted = false
    private var wantsPlayback = false
    private var sceneTitle = "Drift"
    private var timerRemainingText: String?
    private var timerEndDate: Date?
    private var timerFadeMinutes: Int?
    private var previousSceneHandler: (() -> Void)?
    private var nextSceneHandler: (() -> Void)?
    private var configurationRecoveryTask: Task<Void, Never>?
    private var routeHandoffRecoveryTask: Task<Void, Never>?
    private var interruptionEndDecisionTask: Task<Void, Never>?
    private var remotePauseDecisionTask: Task<Void, Never>?
    private var remotePauseEngineTask: Task<Void, Never>?
    private var pausedNowPlayingRefreshTask: Task<Void, Never>?
    private var isRebuildingGraph = false
    private(set) var isRouteHandoffInProgress = false
    private(set) var isRemotePauseDecisionPending = false
    private var interruptionBeganOnPersonalAudio = false
    private var preparedAmbientKinds: Set<AmbientKind> = []
    private var preparingAmbientKinds: Set<AmbientKind> = []
    private var queueCount = 0
    private var queueIndex: Int?
    private var artworkIdentity: String?
    private var cachedArtwork: MPMediaItemArtwork?

    var currentRuntimeGain: Double { runtimeGain }

    init() {
        let defaults = UserDefaults.standard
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
        let requestedKinds = Set(self.layers.compactMap { layer -> AmbientKind? in
            guard case .ambient(let kind) = layer.source else { return nil }
            return kind
        })
        preparedAmbientKinds.formIntersection(requestedKinds)
        renderer.releaseUnusedAmbientSamples(keeping: requestedKinds)
        updateRendererGain()
        prepareAmbientRecordingsIfNeeded()
        updateNowPlaying()
    }

    /// Updates the audible mix and its public system title as one Now Playing
    /// transaction so the Lock Screen never combines a new source list with a
    /// stale scene name (or vice versa).
    func setScene(title: String, layers: [SoundLayer]) {
        sceneTitle = title
        setLayers(layers)
    }

    private func prepareAmbientRecordingsIfNeeded() {
        let requestedKinds = Set(layers.compactMap { layer -> AmbientKind? in
            guard case .ambient(let kind) = layer.source else { return nil }
            return kind
        })
        let missing = requestedKinds.subtracting(preparedAmbientKinds)
            .subtracting(preparingAmbientKinds)
        guard !missing.isEmpty else { return }
        preparingAmbientKinds.formUnion(missing)
        let requestedLayers = layers.filter { layer in
            guard case .ambient(let kind) = layer.source else { return false }
            return missing.contains(kind)
        }
        let renderer = renderer
        Task { @MainActor [weak self] in
            await Task.detached(priority: .utility) {
                renderer.prepareAmbientSamples(for: requestedLayers)
            }.value
            guard let self else { return }
            self.preparingAmbientKinds.subtract(missing)
            let activeKinds = Set(self.layers.compactMap { layer -> AmbientKind? in
                guard case .ambient(let kind) = layer.source else { return nil }
                return kind
            })
            self.preparedAmbientKinds.formUnion(missing.intersection(activeKinds))
            renderer.releaseUnusedAmbientSamples(keeping: activeKinds)
            self.updateRendererGain()
        }
    }

    /// Applies transient gain (for example a sleep-timer fade) without overwriting
    /// the listener's saved master-volume preference.
    func setRuntimeGain(_ gain: Double) {
        runtimeGain = gain.isFinite ? max(0, min(gain, 1)) : 1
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
        cancelRemotePauseDecision(preservePlaybackIntent: true)
        pausedNowPlayingRefreshTask?.cancel()
        interruptionEndDecisionTask?.cancel()
        wantsPlayback = true
        let wasMarkedInterrupted = isSessionInterrupted
        if wasMarkedInterrupted {
            // Bluetooth route removal can occasionally leave us without a
            // matching interruption-ended notification. A direct user/remote
            // Play command must therefore make a real activation attempt
            // instead of becoming a permanent no-op. If another app still owns
            // the session, activation fails visibly and the pending intent is
            // retained for the eventual interruption-ended notification.
            isSessionInterrupted = false
            DiagnosticLog.shared.record("audio.play_retrying_interrupted_session")
        }
        let started = startPlayback(isRecovery: false)
        if started {
            resumeAfterInterruption = false
            completeRouteHandoffIfNeeded()
        } else if wasMarkedInterrupted {
            isSessionInterrupted = true
            resumeAfterInterruption = true
        }
    }

    @discardableResult
    private func startPlayback(isRecovery: Bool, reportsFailure: Bool = true) -> Bool {
        var finalError: Error?

        // A newly launched app can briefly have no usable hardware format until
        // its playback session is active. Build the graph lazily, then rebuild it
        // once if Core Audio rejected the first configuration.
        for attempt in 1...2 {
            do {
                try startAudio()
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
        renderer.update(layers: layers, masterGain: masterVolume * runtimeGain)
    }

    func pause() {
        cancelRemotePauseDecision(preservePlaybackIntent: false)
        wantsPlayback = false
        resumeAfterInterruption = false
        cancelRouteHandoff()
        pauseEngine(event: .userPaused)
    }

    private func pauseEngine(event: PlaybackHealthEvent) {
        engine.pause()
        isPlaying = false
        recordHealth(event)
        DiagnosticLog.shared.record("audio.paused reason=\(event.rawValue)")
        updateNowPlaying()
        retainNowPlayingAfterPause()
    }

    /// AirPods and some Bluetooth headsets issue a remote pause when they are
    /// put in their case, shortly before iOS reports oldDeviceUnavailable. Do
    /// not immediately discard the listener's playback intent: keep a short
    /// decision window in which a confirmed route removal can hand audio to the
    /// speaker. UI state changes immediately, while the render engine gets a
    /// very short grace period so an in-case auto-pause cannot manufacture an
    /// avoidable gap immediately before the hardware route moves.
    func pauseFromRemoteCommand() {
        if isRouteHandoffInProgress {
            DiagnosticLog.shared.record("audio.remote_pause_ignored_during_route_handoff")
            return
        }
        guard isPlaying || wantsPlayback else { return }

        remotePauseDecisionTask?.cancel()
        isRemotePauseDecisionPending = true
        resumeAfterInterruption = false
        DiagnosticLog.shared.record("audio.remote_pause_pending_route_decision")
        isPlaying = false
        recordHealth(.userPaused)
        updateNowPlaying()
        retainNowPlayingAfterPause()

        remotePauseEngineTask?.cancel()
        remotePauseEngineTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(180))
            guard !Task.isCancelled,
                  let self,
                  self.isRemotePauseDecisionPending else { return }
            self.engine.pause()
            DiagnosticLog.shared.record("audio.remote_pause_engine_committed")
        }

        remotePauseDecisionTask = Task { @MainActor [weak self] in
            // Bluetooth stacks differ considerably in how long they take to
            // publish the settled route after an in-case auto-pause.
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled,
                  let self,
                  self.isRemotePauseDecisionPending else { return }
            self.isRemotePauseDecisionPending = false
            self.remotePauseDecisionTask = nil
            self.wantsPlayback = false
            self.resumeAfterInterruption = false
            DiagnosticLog.shared.record("audio.remote_pause_finalized_as_user_pause")
            self.updateNowPlaying()
        }
    }

    private func toggleFromRemoteCommand() {
        isPlaying ? pauseFromRemoteCommand() : play()
    }

    private func cancelRemotePauseDecision(preservePlaybackIntent: Bool) {
        remotePauseEngineTask?.cancel()
        remotePauseEngineTask = nil
        remotePauseDecisionTask?.cancel()
        remotePauseDecisionTask = nil
        guard isRemotePauseDecisionPending else { return }
        isRemotePauseDecisionPending = false
        if preservePlaybackIntent {
            wantsPlayback = true
        }
    }

    func toggle() {
        isPlaying ? pause() : play()
    }

    func clearNotice() {
        noticeMessage = nil
    }

    func stop() {
        cancelRemotePauseDecision(preservePlaybackIntent: false)
        wantsPlayback = false
        resumeAfterInterruption = false
        configurationRecoveryTask?.cancel()
        routeHandoffRecoveryTask?.cancel()
        interruptionEndDecisionTask?.cancel()
        isRouteHandoffInProgress = false
        interruptionBeganOnPersonalAudio = false
        pausedNowPlayingRefreshTask?.cancel()
        engine.stop()
        isPlaying = false
        recordHealth(.userStopped)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    private func startAudio() throws {
        try configureSession(active: true)
        if sourceNode == nil { configureGraph() }
        guard !engine.isRunning else { return }
        engine.prepare()
        do {
            try engine.start()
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

    private func reconfigureSessionIfNeeded() {
        guard wantsPlayback,
              !isRemotePauseDecisionPending,
              !isSessionInterrupted else { return }
        do {
            try configureSession(active: true)
            if !engine.isRunning {
                resetGraph()
                try startAudio()
            }
            lastError = nil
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
            Task { @MainActor in self?.play() }
            return .success
        }
        commands.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pauseFromRemoteCommand() }
            return .success
        }
        commands.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.toggleFromRemoteCommand() }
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
                timerEndDate.formatted(date: .omitted, time: .shortened)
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

    private func observeAudioSession() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
            Task { @MainActor in
                if type == .began {
                    guard let self else { return }
                    // Some routes deliver duplicate began notifications. Do
                    // not overwrite the original playback intent after the
                    // first notification has already paused the engine.
                    guard !self.isSessionInterrupted else { return }
                    let outputTypes = AVAudioSession.sharedInstance().currentRoute.outputs
                        .map(\.portType)
                    self.interruptionBeganOnPersonalAudio =
                        AudioRoutePolicy.removedPersonalAudioOutput(outputTypes)
                    DiagnosticLog.shared.record(
                        "audio.interruption_began outputs=\(outputTypes.map(\.rawValue).joined(separator: ",")) personal=\(self.interruptionBeganOnPersonalAudio) route_handoff=\(self.isRouteHandoffInProgress)"
                    )
                    self.isSessionInterrupted = true
                    self.resumeAfterInterruption = self.isPlaying
                    if self.isPlaying {
                        self.pauseEngine(event: .interrupted)
                    }
                } else {
                    let rawOptions = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
                    let options = AVAudioSession.InterruptionOptions(rawValue: rawOptions)
                    guard let self else { return }
                    self.isSessionInterrupted = false
                    let currentOutputs = AVAudioSession.sharedInstance().currentRoute.outputs
                        .map(\.portType)
                    let personalOutputDisappeared = self.interruptionBeganOnPersonalAudio
                        && !AudioRoutePolicy.removedPersonalAudioOutput(currentOutputs)
                    DiagnosticLog.shared.record(
                        "audio.interruption_ended should_resume=\(options.contains(.shouldResume)) outputs=\(currentOutputs.map(\.rawValue).joined(separator: ",")) personal_disappeared=\(personalOutputDisappeared) route_handoff=\(self.isRouteHandoffInProgress) wants=\(self.wantsPlayback)"
                    )

                    if self.wantsPlayback,
                       !self.pauseWhenHeadphonesDisconnect,
                       (self.isRouteHandoffInProgress || personalOutputDisappeared) {
                        self.beginRouteHandoffRecovery(
                            trigger: personalOutputDisappeared
                                ? "interruption_output_changed"
                                : "interruption_ended",
                            initialDelay: .milliseconds(80),
                            allowsInterruptedProbe: true
                        )
                        self.resumeAfterInterruption = false
                        self.interruptionBeganOnPersonalAudio = false
                        return
                    }

                    let shouldResume = PlaybackRecoveryPolicy.shouldResumeAfterInterruption(
                        wasPlayingBeforeInterruption: self.resumeAfterInterruption,
                        userStillWantsPlayback: self.wantsPlayback,
                        resumeEnabled: self.resumeAfterInterruptionEnabled,
                        systemShouldResume: options.contains(.shouldResume)
                    )
                    if shouldResume {
                        self.recordHealth(.resumedAfterInterruption)
                        self.startPlayback(isRecovery: true)
                        self.resumeAfterInterruption = false
                        self.interruptionBeganOnPersonalAudio = false
                    } else if self.resumeAfterInterruption {
                        if self.interruptionBeganOnPersonalAudio,
                           !self.pauseWhenHeadphonesDisconnect {
                            // On some iOS/Bluetooth combinations the route
                            // notification lands shortly after interruption
                            // ended. Keep the user's intent briefly, then decide
                            // from the settled output route instead of clearing
                            // it immediately because shouldResume was absent.
                            self.schedulePostInterruptionRouteDecision()
                        } else {
                            self.wantsPlayback = false
                            self.resumeAfterInterruption = false
                            self.interruptionBeganOnPersonalAudio = false
                        }
                    } else {
                        self.interruptionBeganOnPersonalAudio = false
                    }
                }
            }
        })

        observers.append(center.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  AVAudioSession.RouteChangeReason(rawValue: raw) == .oldDeviceUnavailable else { return }
            Task { @MainActor in
                let previousOutputs = (note.userInfo?[AVAudioSessionRouteChangePreviousRouteKey]
                    as? AVAudioSessionRouteDescription)?.outputs.map(\.portType) ?? []
                self?.handleRouteDisconnect(previousOutputTypes: previousOutputs)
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
        if isRouteHandoffInProgress, wantsPlayback {
            beginRouteHandoffRecovery(
                trigger: "media_services_reset_during_handoff",
                initialDelay: .milliseconds(120),
                allowsInterruptedProbe: !isSessionInterrupted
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
                  self.wantsPlayback,
                  !self.isRemotePauseDecisionPending,
                  !self.isSessionInterrupted else { return }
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
    func handleRouteDisconnect(previousOutputTypes: [AVAudioSession.Port]) {
        guard wantsPlayback || resumeAfterInterruption || isRemotePauseDecisionPending else { return }
        let currentOutputs = AVAudioSession.sharedInstance().currentRoute.outputs.map(\.portType)
        let removedPersonalAudio = AudioRoutePolicy.removedPersonalAudioOutput(
            previousOutputTypes
        )
        DiagnosticLog.shared.record(
            "audio.route_old_device_unavailable previous=\(previousOutputTypes.map(\.rawValue).joined(separator: ",")) current=\(currentOutputs.map(\.rawValue).joined(separator: ",")) personal=\(removedPersonalAudio) pause=\(pauseWhenHeadphonesDisconnect) interrupted=\(isSessionInterrupted)"
        )
        if pauseWhenHeadphonesDisconnect {
            cancelRemotePauseDecision(preservePlaybackIntent: false)
            wantsPlayback = false
            resumeAfterInterruption = false
            cancelRouteHandoff()
            pauseEngine(event: .pausedForRouteChange)
            noticeMessage = AppLocalization.string("Audio paused when headphones disconnected.")
            return
        }

        // oldDeviceUnavailable is itself sufficient evidence for a handoff.
        // previousRoute is useful diagnostics but is missing on some real
        // Bluetooth stacks, so never make recovery depend on it.
        if isRemotePauseDecisionPending {
            cancelRemotePauseDecision(preservePlaybackIntent: true)
            DiagnosticLog.shared.record("audio.remote_pause_cancelled_for_route_handoff")
        }
        wantsPlayback = true
        beginRouteHandoffRecovery(
            trigger: removedPersonalAudio ? "personal_output_removed" : "old_device_unavailable",
            initialDelay: .zero,
            allowsInterruptedProbe: removedPersonalAudio
        )
    }

    private func beginRouteHandoffRecovery(
        trigger: String,
        initialDelay: Duration,
        allowsInterruptedProbe: Bool
    ) {
        if isRemotePauseDecisionPending {
            cancelRemotePauseDecision(preservePlaybackIntent: true)
            DiagnosticLog.shared.record("audio.remote_pause_cancelled_for_route_handoff")
        }
        interruptionEndDecisionTask?.cancel()
        configurationRecoveryTask?.cancel()
        routeHandoffRecoveryTask?.cancel()
        isRouteHandoffInProgress = true
        lastError = nil
        DiagnosticLog.shared.record("audio.route_handoff_started trigger=\(trigger)")

        routeHandoffRecoveryTask = Task { @MainActor [weak self] in
            guard let self else { return }

            // A playback session can migrate an already-running graph between
            // output devices on its own. Observe actual render callbacks rather
            // than trusting AVAudioEngine.isRunning: if frames are still being
            // pulled after the route settles, preserve the graph and its sample
            // timeline instead of introducing a stop/restart gap.
            if self.engine.isRunning && !self.isSessionInterrupted {
                let epochBeforeRouteSettled = self.renderer.renderEpoch
                try? await Task.sleep(for: .milliseconds(90))
                guard !Task.isCancelled,
                      self.wantsPlayback,
                      !self.pauseWhenHeadphonesDisconnect else { return }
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
                      self.wantsPlayback,
                      !self.pauseWhenHeadphonesDisconnect else { return }
                if self.isSessionInterrupted && !allowsInterruptedProbe {
                    DiagnosticLog.shared.record(
                        "audio.route_handoff_waiting_for_interruption_end"
                    )
                    return
                }

                let attempt = index + 1
                let isFinalAttempt = attempt == delays.count
                let wasMarkedInterrupted = self.isSessionInterrupted
                self.isSessionInterrupted = false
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
                if wasMarkedInterrupted {
                    self.isSessionInterrupted = true
                    self.resumeAfterInterruption = true
                }
            }

            DiagnosticLog.shared.record("audio.route_handoff_exhausted wants=\(self.wantsPlayback)")
        }
    }

    private func schedulePostInterruptionRouteDecision() {
        interruptionEndDecisionTask?.cancel()
        interruptionEndDecisionTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled, let self, self.wantsPlayback else { return }
            let outputs = AVAudioSession.sharedInstance().currentRoute.outputs.map(\.portType)
            if !AudioRoutePolicy.removedPersonalAudioOutput(outputs),
               !self.pauseWhenHeadphonesDisconnect {
                self.beginRouteHandoffRecovery(
                    trigger: "delayed_interruption_route_check",
                    initialDelay: .milliseconds(80),
                    allowsInterruptedProbe: true
                )
            } else {
                self.wantsPlayback = false
                self.resumeAfterInterruption = false
                self.interruptionBeganOnPersonalAudio = false
                DiagnosticLog.shared.record(
                    "audio.interruption_no_resume_finalized outputs=\(outputs.map(\.rawValue).joined(separator: ","))"
                )
            }
        }
    }

    private func completeRouteHandoffIfNeeded() {
        guard isRouteHandoffInProgress else { return }
        routeHandoffRecoveryTask?.cancel()
        routeHandoffRecoveryTask = nil
        interruptionEndDecisionTask?.cancel()
        interruptionEndDecisionTask = nil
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
        interruptionEndDecisionTask?.cancel()
        interruptionEndDecisionTask = nil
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
        guard !isRemotePauseDecisionPending else {
            DiagnosticLog.shared.record("audio.foreground_recovery_deferred_for_remote_pause")
            return
        }
        if isRouteHandoffInProgress, wantsPlayback {
            DiagnosticLog.shared.record("audio.foreground_route_handoff_recovery")
            beginRouteHandoffRecovery(
                trigger: "foreground_health_check",
                initialDelay: .milliseconds(80),
                allowsInterruptedProbe: !isSessionInterrupted
            )
            return
        }
        guard wantsPlayback,
              !isSessionInterrupted,
              !engine.isRunning,
              !isRebuildingGraph else { return }
        DiagnosticLog.shared.record("audio.foreground_health_recovery")
        recordHealth(.recoveringForeground)
        isRebuildingGraph = true
        resetGraph()
        isRebuildingGraph = false
        isPlaying = false
        startPlayback(isRecovery: true)
    }

    private func restorePlaybackHealth() {
        let defaults = UserDefaults.standard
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
        let defaults = UserDefaults.standard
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
