import Foundation
import Observation
import UIKit

@MainActor
@Observable
final class AppModel {
    var selectedTab: DriftTab = .listen
    var selectedNoise: NoiseKind = .pink
    var layers: [SoundLayer]
    var showStudio = false
    var showTimer = false
    var showPaywall = false
    var showSettings = false
    private var transientMessage: String?
    private var showingHeadphoneReminder = false
    var toastMessage: String? {
        get {
            showingHeadphoneReminder
                ? AppLocalization.string("Keep the volume at a comfortable level")
                : transientMessage
        }
        set {
            // A scene/timer success message can arrive in the same turn as
            // the first headphone playback. Let the reminder finish first.
            if showingHeadphoneReminder, newValue == nil {
                showingHeadphoneReminder = false
            } else {
                transientMessage = newValue
            }
        }
    }
    var pendingPremiumAction: PremiumAction?
    private(set) var previewEndsAt: Date?
    private(set) var previewingSource: SoundSource? {
        didSet {
            reviewPrompts.playbackChanged(isPlaying: audio.isPlaying && previewingSource == nil)
        }
    }
    private(set) var shortcutRequestGeneration = 0
    var appearance: AppAppearance {
        didSet { defaults.set(appearance.rawValue, forKey: Keys.appearance) }
    }
    var appLanguage: AppLanguage {
        didSet {
            defaults.set(appLanguage.rawValue, forKey: Keys.language)
            audio.setSceneTitle(previewingSource.map(previewTitle) ?? currentTitle)
            if sleepTimer.isActive { updateTimerPresentation() }
        }
    }
    var hasCompletedOnboarding: Bool {
        didSet { defaults.set(hasCompletedOnboarding, forKey: Keys.onboarding) }
    }
    var hapticsEnabled: Bool {
        didSet { defaults.set(hapticsEnabled, forKey: Keys.haptics) }
    }
    var volumeReminderEnabled: Bool {
        didSet { defaults.set(volumeReminderEnabled, forKey: Keys.volumeReminder) }
    }
    var autoPlayOnLaunch: Bool {
        didSet { defaults.set(autoPlayOnLaunch, forKey: Keys.autoPlayOnLaunch) }
    }

    let audio: AudioEngineController
    let sleepTimer: SleepTimerController
    let reviewPrompts: ReviewPromptController
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var mixPersistenceTask: Task<Void, Never>?
    @ObservationIgnored private var mixNeedsPersistence = false
    @ObservationIgnored private var previewTask: Task<Void, Never>?
    @ObservationIgnored private var previewDeadline: ContinuousClock.Instant?
    @ObservationIgnored private var shortcutObserver: NSObjectProtocol?
    @ObservationIgnored private var previewRestoreWasPlaying = false
    @ObservationIgnored private var previewRestoreGain = 1.0
    @ObservationIgnored private var previewFadeDuration: TimeInterval = 0
    @ObservationIgnored private var remoteScenes: [SoundSceneSnapshot] = []
    private var activeSceneID: UUID?
    private var activeSceneName: String?
    private var onboardingChoice: OnboardingChoice?
    private var mixGeneration = 0
    @ObservationIgnored private var launchPlaybackPending = false
    @ObservationIgnored private var paywallWaitingForDismissal = false
    private(set) var lastTimerRoutine: TimerRoutine?

    init(
        defaults: UserDefaults = .standard,
        arguments: [String] = ProcessInfo.processInfo.arguments,
        audioController: AudioEngineController? = nil
    ) {
        self.defaults = defaults
        audio = audioController ?? AudioEngineController(defaults: defaults)
        sleepTimer = SleepTimerController(defaults: defaults)
        reviewPrompts = ReviewPromptController(defaults: defaults)
        hasCompletedOnboarding = arguments.contains("-driftForceOnboarding")
            ? false
            : arguments.contains("-driftSkipOnboarding")
                || defaults.bool(forKey: Keys.onboarding)
        let appearanceOverride = arguments.firstIndex(of: "-driftAppearance").flatMap { index in
            arguments.indices.contains(index + 1) ? arguments[index + 1] : nil
        }
        appearance = AppAppearance(
            rawValue: appearanceOverride
                ?? defaults.string(forKey: Keys.appearance)
                ?? "system"
        ) ?? .system
        let languageOverride = arguments.firstIndex(of: "-driftLanguage").flatMap { index in
            arguments.indices.contains(index + 1) ? arguments[index + 1] : nil
        }
        appLanguage = AppLanguage(
            rawValue: languageOverride
                ?? defaults.string(forKey: Keys.language)
                ?? "system"
        ) ?? .system
        if let languageOverride {
            defaults.set(languageOverride, forKey: Keys.language)
        }
        hapticsEnabled = defaults.object(forKey: Keys.haptics) == nil
            ? true
            : defaults.bool(forKey: Keys.haptics)
        volumeReminderEnabled = defaults.object(forKey: Keys.volumeReminder) == nil
            ? true
            : defaults.bool(forKey: Keys.volumeReminder)
        autoPlayOnLaunch = arguments.contains("-driftDisableAutoPlay")
            ? false
            : defaults.bool(forKey: Keys.autoPlayOnLaunch)
        if arguments.contains("-driftResetTimerRoutine") {
            defaults.removeObject(forKey: Keys.lastTimerRoutine)
        }
        lastTimerRoutine = defaults.data(forKey: Keys.lastTimerRoutine).flatMap {
            try? JSONDecoder().decode(TimerRoutine.self, from: $0)
        }
        activeSceneID = defaults.string(forKey: Keys.activeSceneID).flatMap(UUID.init(uuidString:))
        activeSceneName = defaults.string(forKey: Keys.activeSceneName)
        onboardingChoice = defaults.data(forKey: Keys.onboardingChoice).flatMap {
            try? JSONDecoder().decode(OnboardingChoice.self, from: $0)
        }
        let defaultLayers = [
            SoundLayer(source: .noise(.pink), volume: 0.72, tone: 0.48, warmth: 0.62, width: 0.38),
            SoundLayer(source: .ambient(.rain), volume: 0.28, tone: 0.5, warmth: 0.45, width: 0.7)
        ]
        let shouldResetMix = arguments.contains("-driftResetMix")
        if shouldResetMix {
            defaults.removeObject(forKey: Keys.layers)
            activeSceneID = nil
            activeSceneName = nil
            defaults.removeObject(forKey: Keys.activeSceneID)
            defaults.removeObject(forKey: Keys.activeSceneName)
        }
        if !shouldResetMix,
           let data = defaults.data(forKey: Keys.layers),
           let restored = try? JSONDecoder().decode([SoundLayer].self, from: data),
           !restored.isEmpty {
            layers = SoundSceneSafety.normalizedLayers(restored)
        } else {
            layers = defaultLayers
            // Older builds could persist a transient empty Studio draft.
            // Never offer to overwrite a named scene with the fallback mix.
            activeSceneID = nil
            activeSceneName = nil
            defaults.removeObject(forKey: Keys.activeSceneID)
            defaults.removeObject(forKey: Keys.activeSceneName)
        }
        if case .noise(let kind) = layers.first(where: {
            if case .noise = $0.source { true } else { false }
        })?.source {
            selectedNoise = kind
        }
        if let screenIndex = arguments.firstIndex(of: "-driftScreen"),
           arguments.indices.contains(screenIndex + 1) {
            switch arguments[screenIndex + 1] {
            case "sounds": selectedTab = .sounds
            case "saved": selectedTab = .saved
            case "settings": selectedTab = .settings
            default: selectedTab = .listen
            }
        }
        if let sheetIndex = arguments.firstIndex(of: "-driftSheet"),
           arguments.indices.contains(sheetIndex + 1) {
            switch arguments[sheetIndex + 1] {
            case "studio": showStudio = true
            case "timer": showTimer = true
            case "paywall": showPaywall = true
            case "settings": showSettings = true
            default: break
            }
        }
        audio.onPlaybackStateChange = { [weak self] isPlaying in
            guard let self else { return }
            if isPlaying || audio.isRemotePauseDecisionPending {
                cancelDeferredPlayback()
            }
            reviewPrompts.playbackChanged(isPlaying: isPlaying && previewingSource == nil)
        }
        audio.onPersonalAudioPlayback = { [weak self] in
            self?.presentVolumeReminderIfNeeded()
        }
        audio.onPrivateOutputLost = { [weak self] in self?.cancelDeferredPlayback() }
        audio.canResumePlayback = { [weak self] in
            guard let self, !self.sleepTimer.hasReachedDeadline else { return false }
            if let previewDeadline, ContinuousClock.now >= previewDeadline {
                guard previewRestoreWasPlaying else { return false }
                restoreMixAfterPreview()
            }
            if sleepTimer.isActive || previewingSource != nil { applyRuntimeGain() }
            return true
        }
        audio.onPlaybackIntentCancelled = { [weak self] in
            // A temporary interruption or a Bluetooth handoff is not a stop.
            // Only a final decision should relinquish the preview scene.
            self?.cancelDeferredPlayback()
            self?.restoreMixAfterPreview()
        }
        audio.setScene(title: currentTitle, layers: layers)
        audio.configureSceneNavigation(
            previous: { [weak self] in self?.playRemoteScene(offset: -1) },
            next: { [weak self] in self?.playRemoteScene(offset: 1) }
        )
        shortcutObserver = NotificationCenter.default.addObserver(
            forName: .driftShortcutRequest,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.shortcutRequestGeneration += 1 }
        }
        _ = sleepTimer.restoreIfNeeded(onTick: { [weak self] in
            self?.updateTimerPresentation()
        }) { [weak self] progress in
            self?.applyRuntimeGain(timerGain: progress)
        } onFinish: { [weak self] in
            self?.finishTimer(afterRestore: true)
        }
        let timerExpiredWhileAppWasNotRunning = sleepTimer.didExpireWhileAppWasNotRunning
        if timerExpiredWhileAppWasNotRunning {
            DiagnosticLog.shared.record("timer.expired_while_app_not_running")
        }
        launchPlaybackPending = hasCompletedOnboarding && autoPlayOnLaunch
            && !timerExpiredWhileAppWasNotRunning && !ShortcutRequestStore.hasPendingRequest
        if arguments.contains("-driftAutoPlay"), hasAudibleMix, !ShortcutRequestStore.hasPendingRequest {
            audio.play()
        }
    }

    /// The first active scene delivers launch URLs and pending App Intents.
    /// Ordinary autoplay is the fallback, once, after those have had priority.
    func finishLaunchPlayback() {
        guard launchPlaybackPending else { return }
        launchPlaybackPending = false
        guard autoPlayOnLaunch, !ShortcutRequestStore.hasPendingRequest,
              !showPaywall, !audio.isPlaying, audio.allowsDeferredPlayback, !sleepTimer.hasReachedDeadline,
              !sleepTimer.didExpireWhileAppWasNotRunning, hasAudibleMix else { return }
        audio.play()
    }

    var hasAudibleMix: Bool { layers.contains(where: \.isAudible) }
    var canTogglePlayback: Bool { audio.isPlaying || previewingSource != nil || hasAudibleMix }

    private func cancelDeferredPlayback() {
        launchPlaybackPending = false
        if pendingPremiumAction?.startsPlayback == true { cancelPendingPremiumAction() }
    }

    private func beginMixReplacement() {
        cancelDeferredPlayback()
        cancelPendingPremiumAction()
        mixGeneration &+= 1
        showStudio = false
        stopPreview()
    }

    var currentTitle: String {
        if let activeSceneName, !activeSceneName.isEmpty { return activeSceneName }
        if let onboardingTitle { return onboardingTitle }
        let audible = layers.filter(\.isAudible)
        let sources = (audible.isEmpty ? layers : audible).map(\.source)
        if sources.isEmpty { return selectedNoise.displayName }
        if sources.count == 1 { return sources[0].title }
        return sources.map { source in
            if case .noise(let kind) = source { return kind.name }
            return source.title
        }.joined(separator: " · ")
    }

    var activeSceneIdentifier: UUID? { activeSceneID }

    /// The Sounds library is a single-source player. Multi-layer scenes are
    /// intentionally edited in Studio, so they do not make several library
    /// cards look like the primary playing item at the same time.
    var activeLibrarySource: SoundSource? {
        guard previewingSource == nil, layers.count == 1, layers[0].isAudible else { return nil }
        return layers.first?.source
    }

    var activeAmbient: AmbientKind? {
        layers.lazy.compactMap { layer -> AmbientKind? in
            guard layer.isAudible, case .ambient(let kind) = layer.source else { return nil }
            return kind
        }.first
    }

    /// The preview layer temporarily replaces the engine mix without mutating
    /// the saved scene. Drive visual effects from it so previewing thunder,
    /// ocean, fan, etc. never leaves the previous rain effect on screen.
    var visualAmbient: AmbientKind? {
        guard let previewingSource else { return activeAmbient }
        if case .ambient(let kind) = previewingSource { return kind }
        return nil
    }

    var currentSubtitle: String {
        let sources = layers.filter(\.isAudible).map(\.source.title).joined(separator: " · ")
        guard !sources.isEmpty else { return AppLocalization.string("Available offline") }
        return String(format: AppLocalization.string("%@ · Available offline"), sources)
    }

    // A customized sleep mix can use the same sounds as the focus preset.
    // Keep its intent tied to those particular layers, independent of language.
    private struct OnboardingChoice: Codable {
        let intent: String
        let ids: [UUID]
        let sources: [SoundSource]
    }

    var onboardingTitle: String? {
        guard activeSceneID == nil, let choice = onboardingChoice,
              let intent = ListeningIntent(rawValue: choice.intent),
              layers.allSatisfy(\.isAudible),
              layers.map(\.id) == choice.ids, layers.map(\.source) == choice.sources,
              case let .noise(kind) = choice.sources.first else { return nil }
        let preference: String
        switch kind {
        case .white: preference = AppLocalization.string("Bright")
        case .pink: preference = AppLocalization.string("Balanced")
        case .brown: preference = AppLocalization.string("Deep")
        default: return nil
        }
        return [intent.title, preference].joined(separator: " · ")
    }

    func previewOnboarding(intent: ListeningIntent, preferredNoise: NoiseKind?) {
        var mix = intent.initialPreset.layers
        let presetSource = mix[0].source
        if let preferredNoise, !preferredNoise.isPro {
            // Keep the supporting layer distinct when the chosen color is
            // already part of the travel preset.
            if mix.count == 2, mix[1].source == .noise(preferredNoise) {
                mix.swapAt(0, 1)
            } else if mix[0].source != .noise(preferredNoise) {
                mix[0] = .calibrated(source: .noise(preferredNoise))
            }
        }
        stopPreview()
        // Keep unchanged layers running across preference changes and
        // completion, including the current playback position in the rain.
        for index in mix.indices where layers.indices.contains(index) && layers[index].source == mix[index].source {
            mix[index].id = layers[index].id
        }
        if mix[0].source != presetSource {
            let choice = OnboardingChoice(intent: intent.rawValue, ids: mix.map(\.id), sources: mix.map(\.source))
            onboardingChoice = choice
            defaults.set(try? JSONEncoder().encode(choice), forKey: Keys.onboardingChoice)
        } else {
            onboardingChoice = nil
            defaults.removeObject(forKey: Keys.onboardingChoice)
        }
        activeSceneID = nil
        activeSceneName = nil
        persistActiveSceneIdentity()
        layers = mix
        if case .noise(let kind) = mix[0].source { selectedNoise = kind }
        syncAudio(playIfNeeded: true)
    }

    func completeOnboarding(intent: ListeningIntent, preferredNoise: NoiseKind? = nil) {
        previewOnboarding(intent: intent, preferredNoise: preferredNoise)
        hasCompletedOnboarding = true
        notifySuccess()
    }

    func togglePlayback() {
        cancelDeferredPlayback()
        if previewingSource != nil {
            stopPreview()
            return
        }
        guard canTogglePlayback else {
            toastMessage = AppLocalization.string("Unmute or turn up a layer to hear this mix.")
            return
        }
        audio.toggle()
        notifyImpact()
    }

    func selectNoise(_ kind: NoiseKind, isPro: Bool) {
        stopPreview()
        guard !kind.isPro || isPro else {
            pendingPremiumAction = .selectNoise(kind)
            showPaywall = true
            return
        }
        applyNoise(kind)
    }

    func selectAmbient(_ kind: AmbientKind, isPro: Bool) {
        stopPreview()
        guard !kind.isPro || isPro else {
            pendingPremiumAction = .selectAmbient(kind)
            showPaywall = true
            return
        }
        applyAmbient(kind)
    }

    func selectLibrarySource(_ source: SoundSource, isPro: Bool) {
        stopPreview()
        guard !source.isPro || isPro else {
            pendingPremiumAction = .selectLibrarySource(source)
            showPaywall = true
            return
        }
        applyLibrarySource(source)
    }

    func requestThirdLayer(_ source: SoundSource, isPro: Bool) {
        guard isPro else {
            pendingPremiumAction = .addLayer(source)
            showPaywall = true
            return
        }
        addLayer(source)
    }

    func requestTimer(minutes: Int, fadeMinutes: Int, isPro: Bool) {
        guard fadeMinutes == 5 || isPro else {
            pendingPremiumAction = .startTimer(minutes: minutes, fadeMinutes: fadeMinutes)
            showPaywall = true
            return
        }
        startTimer(minutes: minutes, fadeMinutes: fadeMinutes)
    }

    func requestTimer(endingAt endDate: Date, fadeMinutes: Int, isPro: Bool) {
        guard fadeMinutes == 5 || isPro else {
            pendingPremiumAction = .startTimerAt(endDate: endDate, fadeMinutes: fadeMinutes)
            showPaywall = true
            return
        }
        startTimer(endingAt: endDate, fadeMinutes: fadeMinutes)
    }

    func requestPreset(_ preset: ListeningPreset, isPro: Bool) {
        guard !preset.isPro || isPro else {
            pendingPremiumAction = .applyPreset(preset)
            showPaywall = true
            return
        }
        applyPreset(preset)
        audio.play()
    }

    func requestSoundCharacter(_ preset: SoundCharacterPreset, isPro: Bool) {
        guard isPro else {
            pendingPremiumAction = .applySoundCharacter(preset)
            showPaywall = true
            return
        }
        applySoundCharacter(preset)
    }

    func requestReplacement(layerID: UUID, source: SoundSource, isPro: Bool) {
        guard !source.isPro || isPro else {
            pendingPremiumAction = .replaceLayer(layerID, source)
            showPaywall = true
            return
        }
        replaceLayer(id: layerID, source: source)
    }

    func requestFirstLayerUnlock(_ source: SoundSource, original: StudioEditingSnapshot) {
        guard source.isPro, layers.isEmpty, isCurrentStudioSnapshot(original) else { return }
        // Never leave an empty mix behind if the purchase is cancelled.
        let draftVolume = audio.masterVolume
        restoreStudioSnapshot(original, isPro: false)
        pendingPremiumAction = .addFirstLayer(source, restored: studioSnapshot(), draftVolume: draftVolume)
        showPaywall = true
    }

    func completePendingPremiumAction() {
        guard let action = pendingPremiumAction else { return }
        cancelPendingPremiumAction()
        guard !action.startsPlayback || audio.allowsDeferredPlayback else { return }
        performPremiumAction(action)
    }

    private func performPremiumAction(_ action: PremiumAction) {
        switch action {
        case .selectNoise(let kind): applyNoise(kind)
        case .selectAmbient(let kind): applyAmbient(kind)
        case .selectLibrarySource(let source): applyLibrarySource(source)
        case .addLayer(let source): addLayer(source)
        case .addFirstLayer(let source, let restored, let draftVolume):
            guard isCurrentStudioSnapshot(restored), layers == restored.layers else { return }
            // A delayed approval can arrive after a separate volume adjustment.
            if audio.masterVolume == restored.masterVolume {
                audio.masterVolume = draftVolume
            }
            updateLayers([.calibrated(source: source, volumeScale: 0.62)], isPro: true)
        case .replaceLayer(let id, let source): replaceLayer(id: id, source: source)
        case .startTimer(let minutes, let fadeMinutes):
            startTimer(minutes: minutes, fadeMinutes: fadeMinutes)
        case .startTimerAt(let endDate, let fadeMinutes):
            startTimer(endingAt: endDate, fadeMinutes: fadeMinutes)
        case .applyPreset(let preset):
            applyPreset(preset)
            audio.play()
            if audio.isPlaying {
                toastMessage = String(format: AppLocalization.string("Playing %@"), preset.name)
            }
        case .applySoundCharacter(let preset):
            applySoundCharacter(preset)
        case .playScene(let snapshot):
            playScene(snapshot)
        }
    }

    func cancelPendingPremiumAction() {
        pendingPremiumAction = nil
        paywallWaitingForDismissal = false
    }

    // Register the action synchronously, then wait only for sheet dismissal.
    // A pause in the transition can now cancel the request before it appears.
    func deferPaywallUntilDismissal() {
        if !showPaywall { pendingPremiumAction = nil }
        showPaywall = false
        paywallWaitingForDismissal = true
    }

    func editorSheetDidDismiss(isPro: Bool) {
        guard paywallWaitingForDismissal else { return }
        paywallWaitingForDismissal = false
        if isPro { completePendingPremiumAction() }
        else { showPaywall = true }
    }

    private func applyNoise(_ kind: NoiseKind) {
        selectedNoise = kind
        if let index = layers.firstIndex(where: {
            if case .noise = $0.source { true } else { false }
        }) {
            layers[index].source = .noise(kind)
            layers[index].volume = kind.mixVolume
            layers[index].tone = kind.defaultTone
            layers[index].warmth = kind.defaultWarmth
            layers[index].width = kind.defaultWidth
        } else {
            if layers.count >= 3 { layers.removeLast() }
            layers.insert(SoundLayer(
                source: .noise(kind),
                volume: kind.mixVolume,
                tone: kind.defaultTone,
                warmth: kind.defaultWarmth,
                width: kind.defaultWidth
            ), at: 0)
        }
        syncAudio(playIfNeeded: true)
    }

    private func applyAmbient(_ kind: AmbientKind) {
        layers.removeAll { layer in
            if case .ambient = layer.source { return true }
            return false
        }
        if layers.count >= 3 { layers.removeLast() }
        layers.append(SoundLayer(
            source: .ambient(kind),
            volume: kind.mixVolume,
            tone: kind.defaultTone,
            warmth: kind.defaultWarmth,
            width: 0.74
        ))
        syncAudio(playIfNeeded: true)
    }

    private func applyLibrarySource(_ source: SoundSource) {
        guard !source.isUnavailable else { return }
        beginMixReplacement()
        activeSceneID = nil
        activeSceneName = nil
        persistActiveSceneIdentity()

        let layer: SoundLayer
        switch source {
        case .noise(let kind):
            selectedNoise = kind
            layer = SoundLayer(
                source: source,
                volume: kind.mixVolume,
                tone: kind.defaultTone,
                warmth: kind.defaultWarmth,
                width: kind.defaultWidth
            )
        case .ambient(let kind):
            layer = SoundLayer(
                source: source,
                volume: kind.mixVolume,
                tone: kind.defaultTone,
                warmth: kind.defaultWarmth,
                width: 0.74
            )
        case .unavailable:
            return
        }

        layers = [layer]
        syncAudio(playIfNeeded: true)
    }

    private func addLayer(_ source: SoundSource) {
        guard layers.count < 3 else { return }
        layers.append(.calibrated(source: source, volumeScale: 0.62))
        syncAudio(playIfNeeded: false)
    }

    private func replaceLayer(id: UUID, source: SoundSource) {
        guard let index = layers.firstIndex(where: { $0.id == id }) else { return }
        layers[index].replaceSourceWithCalibration(source)
        if case .noise(let kind) = source { selectedNoise = kind }
        syncAudio(playIfNeeded: false)
    }

    @discardableResult
    func updateLayers(_ updated: [SoundLayer], isPro: Bool? = nil) -> [SoundLayer] {
        stopPreview()
        let normalized = isPro.map {
            SoundSceneSafety.accessibleLayers(updated, isPro: $0)
        } ?? SoundSceneSafety.normalizedLayers(updated)
        guard normalized != layers else { return layers }
        layers = normalized
        if case .noise(let kind) = layers.first(where: {
            if case .noise = $0.source { true } else { false }
        })?.source {
            selectedNoise = kind
        }
        syncAudio(playIfNeeded: false, persistImmediately: false)
        return layers
    }

    /// Insertions and Undo share the same source and capacity checks.
    @discardableResult
    func insertLayer(_ layer: SoundLayer, at index: Int? = nil, isPro: Bool) -> Bool {
        guard layers.count < 3 else { return false }
        guard isPro || (!layer.source.isPro && layers.count < 2) else {
            pendingPremiumAction = .addLayer(layer.source)
            showPaywall = true
            return false
        }
        var updated = layers
        updated.insert(layer, at: min(max(0, index ?? updated.count), updated.count))
        updateLayers(updated, isPro: isPro)
        return true
    }

    func studioSnapshot() -> StudioEditingSnapshot {
        stopPreview()
        return StudioEditingSnapshot(
            mixGeneration: mixGeneration,
            layers: layers,
            masterVolume: audio.masterVolume
        )
    }

    func restoreStudioSnapshot(_ snapshot: StudioEditingSnapshot, isPro: Bool) {
        guard isCurrentStudioSnapshot(snapshot) else { return }
        updateLayers(snapshot.layers, isPro: isPro)
        audio.masterVolume = snapshot.masterVolume
        // Cancelling edits restores the mix, not an obsolete playback intent.
        // A timer, remote pause, or explicit pause may have stopped it meanwhile.
        flushPendingMixPersistence()
    }

    func isCurrentStudioSnapshot(_ snapshot: StudioEditingSnapshot) -> Bool {
        snapshot.mixGeneration == mixGeneration
    }

    func playScene(_ snapshot: SoundSceneSnapshot) {
        guard !snapshot.layers.isEmpty else {
            toastMessage = AppLocalization.string("Unavailable sound")
            return
        }
        beginMixReplacement()
        activeSceneID = snapshot.id
        activeSceneName = snapshot.name
        updateLayers(snapshot.layers)
        mixNeedsPersistence = true
        flushPendingMixPersistence()
        persistActiveSceneIdentity()
        audio.masterVolume = SoundSceneSafety.normalizedMasterVolume(snapshot.masterVolume)
        audio.setSceneTitle(snapshot.name)
        syncRemoteSceneQueue()
        selectedTab = .listen
        guard hasAudibleMix else {
            audio.pause()
            toastMessage = AppLocalization.string("Unmute or turn up a layer to hear this mix.")
            return
        }
        audio.play()
        guard audio.isPlaying else { return }
        toastMessage = String(
            format: AppLocalization.string("Playing %@"),
            snapshot.name
        )
    }

    func requestScene(_ snapshot: SoundSceneSnapshot, isPro: Bool) {
        guard !snapshot.requiresPro || isPro else {
            pendingPremiumAction = .playScene(snapshot)
            showPaywall = true
            return
        }
        playScene(snapshot)
    }

    func enforceFreeAccessIfNeeded(isEntitlementResolved: Bool, isPro: Bool) {
        guard isEntitlementResolved, !isPro else { return }
        let normalized = SoundSceneSafety.accessibleLayers(layers, isPro: false)
        guard normalized != layers else { return }
        activeSceneID = nil
        activeSceneName = nil
        persistActiveSceneIdentity()
        updateLayers(normalized)
        flushPendingMixPersistence()
        toastMessage = AppLocalization.string("Pro sounds were replaced with free sounds because Drift Pro is not active.")
    }

    func markSceneActive(id: UUID, name: String) {
        guard !layers.isEmpty else { return }
        mixNeedsPersistence = true
        flushPendingMixPersistence()
        activeSceneID = id
        activeSceneName = name
        persistActiveSceneIdentity()
        audio.setSceneTitle(name)
        syncRemoteSceneQueue()
    }

    func deleteScene(id: UUID, commit: () -> Bool) {
        guard commit() else { return }
        if case .playScene(let pending) = pendingPremiumAction, pending.id == id {
            cancelPendingPremiumAction()
        }
        guard activeSceneID == id else { return }
        activeSceneID = nil
        activeSceneName = nil
        persistActiveSceneIdentity()
        audio.setSceneTitle(currentTitle)
        syncRemoteSceneQueue()
    }

    func applyPreset(_ preset: ListeningPreset) {
        beginMixReplacement()
        activeSceneID = nil
        activeSceneName = nil
        persistActiveSceneIdentity()
        layers = preset.layers
        if case .noise(let kind) = layers[0].source { selectedNoise = kind }
        syncAudio(playIfNeeded: false)
    }

    func applySoundCharacter(_ preset: SoundCharacterPreset) {
        stopPreview()
        layers = SoundSceneSafety.normalizedLayers(preset.apply(to: layers))
        syncAudio(playIfNeeded: false)
        toastMessage = String(
            format: AppLocalization.string("Sound character: %@"),
            preset.title
        )
        notifySuccess()
    }

    var currentSoundCharacter: SoundCharacterPreset? {
        SoundCharacterPreset.matching(layers)
    }

    func playLastRoutine(isPro: Bool) {
        let routine = lastTimerRoutine ?? .duration(minutes: 60, fadeMinutes: 5)
        let safeFade = isPro ? routine.fadeMinutes : 5
        switch routine.mode {
        case .duration:
            startTimer(minutes: routine.minutes ?? 60, fadeMinutes: safeFade)
        case .clockTime:
            startTimer(endingAt: routine.nextEndDate(), fadeMinutes: safeFade)
        }
    }

    private func previewTitle(_ source: SoundSource) -> String {
        String(format: AppLocalization.string("%@ preview"), source.title)
    }

    func previewLockedSource(_ source: SoundSource, durationSeconds: Double = 30) {
        guard source.isPro else { return }
        previewSource(source, durationSeconds: durationSeconds)
    }

    /// Studio can audition any bundled source without committing it to the mix.
    func previewSource(_ source: SoundSource, durationSeconds: Double = 30) {
        guard !source.isUnavailable else { return }
        cancelDeferredPlayback()
        // An edit from a previous paywall must not replace the audio under
        // this preview while its countdown is still visible.
        cancelPendingPremiumAction()
        if previewingSource == source {
            stopPreview()
            return
        }
        stopPreview()
        previewRestoreWasPlaying = audio.isPlaying
        previewRestoreGain = sleepTimer.isActive ? 1 : audio.currentRuntimeGain
        previewingSource = source
        // Preview at the same level and tone as the unlocked source.
        audio.setScene(title: previewTitle(source), layers: [.calibrated(source: source)])
        audio.play()
        guard audio.isPlaying else {
            restoreMixAfterPreview()
            return
        }

        let duration = min(30, max(0.1, durationSeconds))
        previewEndsAt = Date().addingTimeInterval(duration)
        let fadeDuration = min(1, duration * 0.3)
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(duration))
        previewFadeDuration = fadeDuration
        previewDeadline = deadline
        previewTask = Task { @MainActor [weak self] in
            // Absolute wake times keep a suspended app from playing an extra
            // second of preview when its deadline has already passed.
            let steps = 12
            for step in 1..<steps {
                let remaining = fadeDuration * Double(steps - step) / Double(steps)
                try? await clock.sleep(until: deadline.advanced(by: .seconds(-remaining)))
                guard !Task.isCancelled, let self else { return }
                if clock.now >= deadline { break }
                applyRuntimeGain()
            }
            try? await clock.sleep(until: deadline)
            guard !Task.isCancelled else { return }
            self?.stopPreview()
        }
    }

    func stopPreview() {
        guard previewingSource != nil else { return }
        if !previewRestoreWasPlaying {
            // The preview started the engine. Pausing also restores the mix
            // through onPlaybackIntentCancelled, even during an interruption.
            audio.pause()
        } else {
            restoreMixAfterPreview()
        }
    }

    func updateRemoteScenes(_ snapshots: [SoundSceneSnapshot]) {
        remoteScenes = snapshots
        syncRemoteSceneQueue()
    }

    func handlePendingShortcut(
        isPro: Bool,
        availableScenes: [SoundSceneSnapshot] = []
    ) {
        guard let request = ShortcutRequestStore.takePendingRequest() else { return }
        cancelDeferredPlayback()
        cancelPendingPremiumAction()
        let action: PremiumAction
        switch request {
        case .preset(let preset):
            action = .applyPreset(preset)
        case .savedScene(let id):
            guard let snapshot = availableScenes.first(where: { $0.id == id }) else {
                toastMessage = AppLocalization.string("That saved scene is no longer available.")
                return
            }
            action = .playScene(snapshot)
        }
        guard isPro else {
            pendingPremiumAction = action
            showPaywall = true
            return
        }
        performPremiumAction(action)
    }

    func handleSystemControlURL(_ url: URL, isPro: Bool) {
        guard url.scheme == "driftnoise", url.host == "play" else { return }
        let rawValue = url.pathComponents.dropFirst().first ?? ""
        guard let preset = ListeningPreset(rawValue: rawValue) else {
            DiagnosticLog.shared.record("control.invalid_url")
            return
        }
        DiagnosticLog.shared.record("control.scene_requested preset=\(preset.rawValue)")
        requestPreset(preset, isPro: isPro)
        selectedTab = .listen
        if audio.isPlaying && pendingPremiumAction == nil {
            toastMessage = String(format: AppLocalization.string("Playing %@"), preset.name)
        }
    }

    private func restoreMixAfterPreview() {
        guard previewingSource != nil else { return }
        previewTask?.cancel()
        previewTask = nil
        previewDeadline = nil
        previewEndsAt = nil
        previewingSource = nil
        // Never send Play or Pause here. The engine may have just stopped
        // because headphones were removed or a remote command was received.
        audio.setScene(title: currentTitle, layers: layers)
        applyRuntimeGain()
        previewRestoreGain = 1
    }

    // Timer ticks and the faster preview fade share one gain envelope.
    // Neither writer can raise the volume above the other's current level.
    private func applyRuntimeGain(timerGain: Double? = nil) {
        let base = timerGain ?? (sleepTimer.isActive ? sleepTimer.currentFadeGain : previewRestoreGain)
        guard let previewDeadline else {
            audio.setRuntimeGain(base)
            return
        }
        // A recovery callback may run before the next scheduled fade step.
        let remaining = ContinuousClock.now.duration(to: previewDeadline)
        let previewGain = min(1, max(0, remaining / .seconds(previewFadeDuration)))
        audio.setRuntimeGain(base * previewGain)
    }

    func playRemoteScene(offset: Int) {
        guard remoteScenes.count >= 2 else { return }
        let currentIndex = activeSceneID.flatMap { id in
            remoteScenes.firstIndex(where: { $0.id == id })
        } ?? 0
        let nextIndex = (currentIndex + offset + remoteScenes.count) % remoteScenes.count
        playScene(remoteScenes[nextIndex])
    }

    private func persistActiveSceneIdentity() {
        if let activeSceneID, let activeSceneName {
            defaults.set(activeSceneID.uuidString, forKey: Keys.activeSceneID)
            defaults.set(activeSceneName, forKey: Keys.activeSceneName)
        } else {
            defaults.removeObject(forKey: Keys.activeSceneID)
            defaults.removeObject(forKey: Keys.activeSceneName)
        }
    }

    private func syncRemoteSceneQueue() {
        let index = activeSceneID.flatMap { id in
            remoteScenes.firstIndex(where: { $0.id == id })
        }
        audio.setSceneQueue(count: remoteScenes.count, index: index)
    }

    func startTimer(minutes: Int, fadeMinutes: Int) {
        guard startPlaybackForTimerIfNeeded() else { return }
        rememberTimerRoutine(.duration(minutes: minutes, fadeMinutes: fadeMinutes))
        DiagnosticLog.shared.record("timer.started duration=\(minutes) fade=\(fadeMinutes)")
        sleepTimer.start(minutes: minutes, fadeMinutes: fadeMinutes, onTick: { [weak self] in
            self?.updateTimerPresentation()
        }) { [weak self] progress in
            self?.applyRuntimeGain(timerGain: progress)
        } onFinish: { [weak self] in
            self?.finishTimer()
        }
        showTimer = false
        toastMessage = String(
            format: AppLocalization.string("Timer set for %d minutes"),
            minutes
        )
        notifySuccess()
    }

    func startTimer(endingAt endDate: Date, fadeMinutes: Int) {
        // A pending purchase can resolve after the requested stop time.
        guard endDate > .now else { return }
        guard startPlaybackForTimerIfNeeded() else { return }
        rememberTimerRoutine(.clockTime(endDate, fadeMinutes: fadeMinutes))
        DiagnosticLog.shared.record(
            "timer.started target=\(endDate.timeIntervalSince1970) fade=\(fadeMinutes)"
        )
        sleepTimer.start(until: endDate, fadeMinutes: fadeMinutes, onTick: { [weak self] in
            self?.updateTimerPresentation()
        }) { [weak self] progress in
            self?.applyRuntimeGain(timerGain: progress)
        } onFinish: { [weak self] in
            self?.finishTimer()
        }
        showTimer = false
        toastMessage = String(
            format: AppLocalization.string("Timer set for %@"),
            appLanguage.shortTime(endDate)
        )
        notifySuccess()
    }

    func cancelTimer() {
        cancelDeferredPlayback()
        DiagnosticLog.shared.record("timer.cancelled")
        sleepTimer.cancel { [weak self] in
            self?.applyRuntimeGain(timerGain: 1)
            self?.audio.setTimerPresentation(remainingText: nil)
        }
    }

    private func finishTimer(afterRestore: Bool = false) {
        audio.pause()
        audio.resetRuntimeGain()
        audio.setTimerPresentation(remainingText: nil)
        DiagnosticLog.shared.record(afterRestore ? "timer.ended_after_restore" : "timer.ended")
    }

    private func startPlaybackForTimerIfNeeded() -> Bool {
        cancelDeferredPlayback()
        guard hasAudibleMix else {
            toastMessage = AppLocalization.string("Unmute or turn up a layer to hear this mix.")
            return false
        }
        // A timer takes over playback, even if the preview began from pause.
        restoreMixAfterPreview()
        guard !audio.isPlaying else { return true }
        audio.play()
        guard audio.isPlaying else {
            toastMessage = audio.lastError
                ?? AppLocalization.string("Unable to start audio. Please try again.")
            return false
        }
        return true
    }

    private func rememberTimerRoutine(_ routine: TimerRoutine) {
        lastTimerRoutine = routine
        if let data = try? JSONEncoder().encode(routine) {
            defaults.set(data, forKey: Keys.lastTimerRoutine)
        }
    }

    private func updateTimerPresentation() {
        audio.setTimerPresentation(
            remainingText: sleepTimer.isActive ? sleepTimer.remainingText : nil,
            endDate: sleepTimer.endDate,
            fadeMinutes: sleepTimer.fadeMinutes
        )
    }

    private func syncAudio(playIfNeeded: Bool, persistImmediately: Bool = true) {
        cancelPendingPremiumAction()
        launchPlaybackPending = false
        mixNeedsPersistence = true
        mixPersistenceTask?.cancel()
        if persistImmediately {
            flushPendingMixPersistence()
        } else {
            // Slider changes still reach the engine immediately. Coalesce the
            // JSON/defaults write until the controls settle or the app leaves.
            mixPersistenceTask = Task { @MainActor [weak self] in
                do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
                self?.flushPendingMixPersistence()
            }
        }
        audio.setScene(title: currentTitle, layers: layers)
        syncRemoteSceneQueue()
        if playIfNeeded && hasAudibleMix { audio.play() }
    }

    func flushPendingMixPersistence() {
        mixPersistenceTask?.cancel()
        mixPersistenceTask = nil
        // The editor temporarily allows zero layers, but that is not a
        // restorable mix. Retain the last complete sound and its identity.
        guard mixNeedsPersistence, !layers.isEmpty,
              let data = try? JSONEncoder().encode(layers) else { return }
        defaults.set(data, forKey: Keys.layers)
        mixNeedsPersistence = false
    }

    func notifySuccess() {
        guard hapticsEnabled else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    private func notifyImpact() {
        guard hapticsEnabled else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private func presentVolumeReminderIfNeeded() {
        guard audio.output.isPersonal, audio.isPlaying, volumeReminderEnabled,
              !defaults.bool(forKey: Keys.didShowVolumeReminder) else { return }
        defaults.set(true, forKey: Keys.didShowVolumeReminder)
        showingHeadphoneReminder = true
    }

    private enum Keys {
        static let onboarding = "drift.onboarding.completed"
        static let onboardingChoice = "drift.onboarding.choice"
        static let appearance = "drift.appearance"
        static let language = "drift.language"
        static let layers = "drift.layers"
        static let haptics = "drift.experience.haptics"
        static let volumeReminder = "drift.experience.volumeReminder"
        static let didShowVolumeReminder = "drift.experience.didShowHeadphoneVolumeReminder"
        static let autoPlayOnLaunch = "drift.playback.autoPlayOnLaunch"
        static let activeSceneID = "drift.scene.activeID"
        static let activeSceneName = "drift.scene.activeName"
        static let lastTimerRoutine = "drift.timer.lastRoutine"
    }
}

struct StudioEditingSnapshot: Equatable {
    let mixGeneration: Int
    let layers: [SoundLayer]
    let masterVolume: Double
}

struct TimerRoutine: Codable, Equatable {
    enum Mode: String, Codable {
        case duration
        case clockTime
    }

    let mode: Mode
    let minutes: Int?
    let hour: Int?
    let minute: Int?
    let fadeMinutes: Int

    static func duration(minutes: Int, fadeMinutes: Int) -> TimerRoutine {
        TimerRoutine(
            mode: .duration,
            minutes: max(1, minutes),
            hour: nil,
            minute: nil,
            fadeMinutes: max(0, fadeMinutes)
        )
    }

    static func clockTime(
        _ date: Date,
        fadeMinutes: Int,
        calendar: Calendar = .autoupdatingCurrent
    ) -> TimerRoutine {
        let components = calendar.dateComponents([.hour, .minute], from: date)
        return TimerRoutine(
            mode: .clockTime,
            minutes: nil,
            hour: components.hour ?? 0,
            minute: components.minute ?? 0,
            fadeMinutes: max(0, fadeMinutes)
        )
    }

    func nextEndDate(
        after now: Date = .now,
        calendar: Calendar = .autoupdatingCurrent
    ) -> Date {
        guard mode == .clockTime, let hour, let minute else {
            return now.addingTimeInterval(TimeInterval(max(1, minutes ?? 60) * 60))
        }
        return calendar.nextDate(
            after: now,
            matching: DateComponents(hour: hour, minute: minute),
            matchingPolicy: .nextTime,
            repeatedTimePolicy: .first,
            direction: .forward
        ) ?? now.addingTimeInterval(60)
    }
}

enum PremiumAction: Equatable {
    case selectNoise(NoiseKind)
    case selectAmbient(AmbientKind)
    case selectLibrarySource(SoundSource)
    case addLayer(SoundSource)
    case addFirstLayer(SoundSource, restored: StudioEditingSnapshot, draftVolume: Double)
    case replaceLayer(UUID, SoundSource)
    case startTimer(minutes: Int, fadeMinutes: Int)
    case startTimerAt(endDate: Date, fadeMinutes: Int)
    case applyPreset(ListeningPreset)
    case applySoundCharacter(SoundCharacterPreset)
    case playScene(SoundSceneSnapshot)

    var startsPlayback: Bool {
        switch self {
        case .addLayer, .addFirstLayer, .replaceLayer, .applySoundCharacter: false
        case .selectNoise, .selectAmbient, .selectLibrarySource, .startTimer,
             .startTimerAt, .applyPreset, .playScene: true
        }
    }
}

extension ListeningIntent {
    var initialPreset: ListeningPreset {
        switch self {
        case .sleep: .deepRest
        case .focus: .softFocus
        case .travel: .quietCabin
        }
    }

    var initialNoise: NoiseKind {
        if case let .noise(kind) = initialPreset.layers.first?.source { return kind }
        return .pink
    }
}

enum ListeningPreset: String, CaseIterable, Identifiable {
    case deepRest
    case softFocus
    case quietCabin

    var id: String { rawValue }

    var name: String {
        switch self {
        case .deepRest: AppLocalization.string("Deep Rest")
        case .softFocus: AppLocalization.string("Soft Focus")
        case .quietCabin: AppLocalization.string("Quiet Cabin")
        }
    }

    var detail: String {
        switch self {
        case .deepRest: AppLocalization.string("Brown · Rain")
        case .softFocus: AppLocalization.string("Pink · Rain")
        case .quietCabin: AppLocalization.string("Brown · White")
        }
    }

    var symbol: String {
        switch self {
        case .deepRest: "moon.stars"
        case .softFocus: "scope"
        case .quietCabin: "airplane"
        }
    }

    var isPro: Bool { layers.contains { $0.source.isPro } }

    var layers: [SoundLayer] {
        switch self {
        case .deepRest:
            [
                SoundLayer(source: .noise(.brown), volume: 0.72, tone: 0.3, warmth: 0.75, width: 0.35),
                SoundLayer(source: .ambient(.rain), volume: 0.22, width: 0.72)
            ]
        case .softFocus:
            [
                SoundLayer(source: .noise(.pink), volume: 0.70, tone: 0.52, warmth: 0.52, width: 0.4),
                SoundLayer(source: .ambient(.rain), volume: 0.18, tone: 0.42, warmth: 0.4, width: 0.65)
            ]
        case .quietCabin:
            [
                // Combine a centered engine bed with wide, soft airflow.
                SoundLayer(source: .noise(.brown), volume: 0.50, tone: 0.28, warmth: 0.58, width: 0.22),
                SoundLayer(source: .noise(.white), volume: 0.34, tone: 0.24, warmth: 0.66, width: 0.62)
            ]
        }
    }
}

enum ShortcutRequestStore {
    enum Request: Equatable {
        case preset(ListeningPreset)
        case savedScene(UUID)
    }

    private static let presetKey = "drift.shortcut.pendingPreset"
    private static let sceneKey = "drift.shortcut.pendingScene"

    static var hasPendingRequest: Bool {
        UserDefaults.standard.string(forKey: presetKey) != nil
            || UserDefaults.standard.string(forKey: sceneKey) != nil
    }

    static func request(_ preset: ListeningPreset) {
        UserDefaults.standard.removeObject(forKey: sceneKey)
        UserDefaults.standard.set(preset.rawValue, forKey: presetKey)
        NotificationCenter.default.post(name: .driftShortcutRequest, object: nil)
    }

    static func request(savedSceneID: UUID) {
        UserDefaults.standard.removeObject(forKey: presetKey)
        UserDefaults.standard.set(savedSceneID.uuidString, forKey: sceneKey)
        NotificationCenter.default.post(name: .driftShortcutRequest, object: nil)
    }

    static func takePendingRequest() -> Request? {
        let defaults = UserDefaults.standard
        if let rawValue = defaults.string(forKey: presetKey) {
            defaults.removeObject(forKey: presetKey)
            return ListeningPreset(rawValue: rawValue).map(Request.preset)
        }
        if let rawValue = defaults.string(forKey: sceneKey) {
            defaults.removeObject(forKey: sceneKey)
            return UUID(uuidString: rawValue).map(Request.savedScene)
        }
        return nil
    }
}

extension Notification.Name {
    static let driftShortcutRequest = Notification.Name("drift.shortcut.request")
}
