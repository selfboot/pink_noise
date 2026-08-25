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
    var mixWithOtherAudio = true {
        didSet {
            UserDefaults.standard.set(mixWithOtherAudio, forKey: DefaultsKey.mixWithOtherAudio)
            reconfigureSessionIfNeeded()
        }
    }
    var pauseWhenHeadphonesDisconnect = true {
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
    private var sceneTitle = "Drift"
    private var timerRemainingText: String?
    private var previousSceneHandler: (() -> Void)?
    private var nextSceneHandler: (() -> Void)?
    private var configurationRecoveryTask: Task<Void, Never>?
    private var isRebuildingGraph = false
    private var preparedAmbientKinds: Set<AmbientKind> = []
    private var preparingAmbientKinds: Set<AmbientKind> = []

    var currentRuntimeGain: Double { runtimeGain }

    init() {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: DefaultsKey.mixWithOtherAudio) != nil {
            mixWithOtherAudio = defaults.bool(forKey: DefaultsKey.mixWithOtherAudio)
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

    func setTimerRemainingText(_ text: String?) {
        guard timerRemainingText != text else { return }
        timerRemainingText = text
        updateNowPlaying()
    }

    func configureSceneNavigation(
        previous: @escaping () -> Void,
        next: @escaping () -> Void
    ) {
        previousSceneHandler = previous
        nextSceneHandler = next
    }

    func setSceneNavigationEnabled(_ enabled: Bool) {
        let commands = MPRemoteCommandCenter.shared()
        commands.previousTrackCommand.isEnabled = enabled
        commands.nextTrackCommand.isEnabled = enabled
    }

    func play() {
        var finalError: Error?

        // A newly launched app can briefly have no usable hardware format until
        // its playback session is active. Build the graph lazily, then rebuild it
        // once if Core Audio rejected the first configuration.
        for attempt in 1...2 {
            do {
                try startAudio()
                isPlaying = true
                lastError = nil
                DiagnosticLog.shared.record("audio.played attempt=\(attempt)")
                updateNowPlaying()
                return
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
        let error = finalError ?? AudioStartError.unknown
        lastError = String(
            format: AppLocalization.string("Audio could not start. %@"),
            error.localizedDescription
        )
    }

    private func updateRendererGain() {
        renderer.update(layers: layers, masterGain: masterVolume * runtimeGain)
    }

    func pause() {
        engine.pause()
        isPlaying = false
        DiagnosticLog.shared.record("audio.paused")
        updateNowPlaying()
    }

    func toggle() {
        isPlaying ? pause() : play()
    }

    func clearNotice() {
        noticeMessage = nil
    }

    func stop() {
        engine.stop()
        isPlaying = false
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
        guard isPlaying else { return }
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
        let commands = MPRemoteCommandCenter.shared()
        commands.playCommand.isEnabled = true
        commands.pauseCommand.isEnabled = true
        commands.togglePlayPauseCommand.isEnabled = true
        commands.previousTrackCommand.isEnabled = false
        commands.nextTrackCommand.isEnabled = false

        commands.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.play() }
            return .success
        }
        commands.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pause() }
            return .success
        }
        commands.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.toggle() }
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
        guard !layers.isEmpty else { return }
        let primarySource = layers.first?.source.title ?? "Drift"
        let subtitle = timerRemainingText.map {
            String(format: AppLocalization.string("%@ remaining"), $0)
        } ?? (layers.count > 1
            ? String(format: AppLocalization.string("Drift · %d layers"), layers.count)
            : primarySource)
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: sceneTitle,
            MPMediaItemPropertyArtist: subtitle,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyIsLiveStream: true
        ]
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
                    DiagnosticLog.shared.record("audio.interruption_began")
                    self?.resumeAfterInterruption = self?.isPlaying == true
                    self?.pause()
                } else {
                    DiagnosticLog.shared.record("audio.interruption_ended")
                    let rawOptions = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
                    let options = AVAudioSession.InterruptionOptions(rawValue: rawOptions)
                    if self?.resumeAfterInterruption == true,
                       self?.resumeAfterInterruptionEnabled == true,
                       options.contains(.shouldResume) {
                        self?.play()
                    }
                    self?.resumeAfterInterruption = false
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
                if self?.pauseWhenHeadphonesDisconnect == true {
                    DiagnosticLog.shared.record("audio.route_old_device_unavailable")
                    self?.pause()
                    self?.noticeMessage = AppLocalization.string("Audio paused when headphones disconnected.")
                }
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
                      self.isPlaying,
                      !self.isRebuildingGraph else { return }
                self.scheduleConfigurationRecovery()
            }
        })
    }

    private func rebuildGraphAfterMediaServicesReset() {
        DiagnosticLog.shared.record("audio.media_services_reset")
        let shouldResume = isPlaying
        resetGraph(recreateEngine: true)
        isPlaying = false
        if shouldResume { play() }
    }

    private func scheduleConfigurationRecovery() {
        configurationRecoveryTask?.cancel()
        configurationRecoveryTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled, let self, self.isPlaying else { return }
            DiagnosticLog.shared.record("audio.engine_configuration_changed")
            self.isRebuildingGraph = true
            self.resetGraph()
            self.isRebuildingGraph = false
            self.isPlaying = false
            self.play()
        }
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
        static let pauseWhenHeadphonesDisconnect = "drift.audio.pauseOnRouteChange"
        static let resumeAfterInterruption = "drift.audio.resumeAfterInterruption"
        static let masterVolume = "drift.audio.masterVolume"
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
    static func categoryOptions(
        mixWithOtherAudio: Bool
    ) -> AVAudioSession.CategoryOptions {
        mixWithOtherAudio ? [.mixWithOthers] : []
    }
}
