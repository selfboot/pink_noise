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
    var toastMessage: String?
    var pendingPremiumAction: PremiumAction?
    private(set) var previewingSource: SoundSource?
    private(set) var shortcutRequestGeneration = 0
    var appearance: AppAppearance {
        didSet { UserDefaults.standard.set(appearance.rawValue, forKey: Keys.appearance) }
    }
    var appLanguage: AppLanguage {
        didSet {
            UserDefaults.standard.set(appLanguage.rawValue, forKey: Keys.language)
            audio.setSceneTitle(previewingSource.map(previewTitle) ?? currentTitle)
        }
    }
    var hasCompletedOnboarding: Bool {
        didSet { UserDefaults.standard.set(hasCompletedOnboarding, forKey: Keys.onboarding) }
    }
    var hapticsEnabled: Bool {
        didSet { UserDefaults.standard.set(hapticsEnabled, forKey: Keys.haptics) }
    }
    var volumeReminderEnabled: Bool {
        didSet { UserDefaults.standard.set(volumeReminderEnabled, forKey: Keys.volumeReminder) }
    }
    var autoPlayOnLaunch: Bool {
        didSet { UserDefaults.standard.set(autoPlayOnLaunch, forKey: Keys.autoPlayOnLaunch) }
    }

    let audio = AudioEngineController()
    let sleepTimer = SleepTimerController()
    @ObservationIgnored private var previewTask: Task<Void, Never>?
    @ObservationIgnored private var shortcutObserver: NSObjectProtocol?
    @ObservationIgnored private var previewRestoreWasPlaying = false
    @ObservationIgnored private var previewRestoreGain = 1.0
    @ObservationIgnored private var previewTimerWasActive = false
    @ObservationIgnored private var previewTimerCompletionCount = 0
    @ObservationIgnored private var remoteScenes: [SoundSceneSnapshot] = []
    private var activeSceneID: UUID?
    private var activeSceneName: String?
    private(set) var lastTimerRoutine: TimerRoutine?

    init() {
        let arguments = ProcessInfo.processInfo.arguments
        hasCompletedOnboarding = arguments.contains("-driftForceOnboarding")
            ? false
            : arguments.contains("-driftSkipOnboarding")
                || UserDefaults.standard.bool(forKey: Keys.onboarding)
        let appearanceOverride = arguments.firstIndex(of: "-driftAppearance").flatMap { index in
            arguments.indices.contains(index + 1) ? arguments[index + 1] : nil
        }
        appearance = AppAppearance(
            rawValue: appearanceOverride
                ?? UserDefaults.standard.string(forKey: Keys.appearance)
                ?? "system"
        ) ?? .system
        let languageOverride = arguments.firstIndex(of: "-driftLanguage").flatMap { index in
            arguments.indices.contains(index + 1) ? arguments[index + 1] : nil
        }
        appLanguage = AppLanguage(
            rawValue: languageOverride
                ?? UserDefaults.standard.string(forKey: Keys.language)
                ?? "system"
        ) ?? .system
        if let languageOverride {
            UserDefaults.standard.set(languageOverride, forKey: Keys.language)
        }
        hapticsEnabled = UserDefaults.standard.object(forKey: Keys.haptics) == nil
            ? true
            : UserDefaults.standard.bool(forKey: Keys.haptics)
        volumeReminderEnabled = UserDefaults.standard.object(forKey: Keys.volumeReminder) == nil
            ? true
            : UserDefaults.standard.bool(forKey: Keys.volumeReminder)
        autoPlayOnLaunch = arguments.contains("-driftDisableAutoPlay")
            ? false
            : UserDefaults.standard.bool(forKey: Keys.autoPlayOnLaunch)
        if arguments.contains("-driftResetTimerRoutine") {
            UserDefaults.standard.removeObject(forKey: Keys.lastTimerRoutine)
        }
        lastTimerRoutine = UserDefaults.standard.data(forKey: Keys.lastTimerRoutine).flatMap {
            try? JSONDecoder().decode(TimerRoutine.self, from: $0)
        }
        activeSceneID = UserDefaults.standard.string(forKey: Keys.activeSceneID).flatMap(UUID.init(uuidString:))
        activeSceneName = UserDefaults.standard.string(forKey: Keys.activeSceneName)
        let defaultLayers = [
            SoundLayer(source: .noise(.pink), volume: 0.72, tone: 0.48, warmth: 0.62, width: 0.38),
            SoundLayer(source: .ambient(.rain), volume: 0.28, tone: 0.5, warmth: 0.45, width: 0.7)
        ]
        let shouldResetMix = arguments.contains("-driftResetMix")
        if shouldResetMix {
            UserDefaults.standard.removeObject(forKey: Keys.layers)
        }
        if !shouldResetMix,
           let data = UserDefaults.standard.data(forKey: Keys.layers),
           let restored = try? JSONDecoder().decode([SoundLayer].self, from: data),
           !restored.isEmpty {
            layers = SoundSceneSafety.normalizedLayers(restored)
        } else {
            layers = defaultLayers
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
        _ = sleepTimer.restoreIfNeeded { [weak self] progress in
            guard let self else { return }
            audio.setRuntimeGain(progress)
            audio.setTimerPresentation(
                remainingText: sleepTimer.remainingText,
                endDate: sleepTimer.endDate,
                fadeMinutes: sleepTimer.fadeMinutes
            )
        } onFinish: { [weak self] in
            guard let self else { return }
            audio.pause()
            audio.resetRuntimeGain()
            audio.setTimerPresentation(remainingText: nil)
            DiagnosticLog.shared.record("timer.ended_after_restore")
        }
        let timerExpiredWhileAppWasNotRunning = sleepTimer.didExpireWhileAppWasNotRunning
        if timerExpiredWhileAppWasNotRunning {
            DiagnosticLog.shared.record("timer.expired_while_app_not_running")
        }
        if arguments.contains("-driftAutoPlay")
            || (hasCompletedOnboarding
                && autoPlayOnLaunch
                && !timerExpiredWhileAppWasNotRunning) {
            audio.play()
        }
    }

    var currentTitle: String {
        if let activeSceneName, !activeSceneName.isEmpty { return activeSceneName }
        let noise = layers.compactMap { layer -> NoiseKind? in
            guard case .noise(let kind) = layer.source else { return nil }
            return kind
        }.first
        let ambient = layers.compactMap { layer -> AmbientKind? in
            guard case .ambient(let kind) = layer.source else { return nil }
            return kind
        }.first
        switch (noise, ambient) {
        case let (.some(noise), .some(ambient)):
            return "\(noise.name) · \(ambient.name)"
        case let (.some(noise), .none):
            return noise.displayName
        case let (.none, .some(ambient)):
            return ambient.name
        case (.none, .none):
            return selectedNoise.displayName
        }
    }

    var activeSceneIdentifier: UUID? { activeSceneID }

    /// The Sounds library is a single-source player. Multi-layer scenes are
    /// intentionally edited in Studio, so they do not make several library
    /// cards look like the primary playing item at the same time.
    var activeLibrarySource: SoundSource? {
        guard previewingSource == nil, layers.count == 1 else { return nil }
        return layers.first?.source
    }

    var activeAmbient: AmbientKind? {
        layers.compactMap { layer -> AmbientKind? in
            guard case .ambient(let kind) = layer.source else { return nil }
            return kind
        }.last
    }

    /// The preview layer temporarily replaces the engine mix without mutating
    /// the saved scene. Drive visual effects from it so previewing thunder,
    /// ocean, fan, etc. never leaves the previous rain effect on screen.
    var visualAmbient: AmbientKind? {
        if case .ambient(let kind) = previewingSource { return kind }
        return activeAmbient
    }

    var currentSubtitle: String {
        let sources = layers.map(\.source.title).joined(separator: " · ")
        return String(format: AppLocalization.string("%@ · Available offline"), sources)
    }

    func previewOnboarding(intent: ListeningIntent, preferredNoise: NoiseKind?) {
        let preset: ListeningPreset = switch intent {
        case .sleep: .deepRest
        case .focus: .softFocus
        case .travel: .quietCabin
        }
        var mix = preset.layers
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
        presentVolumeReminderIfNeeded()
        notifySuccess()
    }

    func togglePlayback() {
        if previewingSource != nil {
            stopPreview()
            return
        }
        let willPlay = !audio.isPlaying
        audio.toggle()
        if willPlay { presentVolumeReminderIfNeeded() }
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

    func completePendingPremiumAction() {
        guard let action = pendingPremiumAction else { return }
        pendingPremiumAction = nil
        switch action {
        case .selectNoise(let kind): applyNoise(kind)
        case .selectAmbient(let kind): applyAmbient(kind)
        case .selectLibrarySource(let source): applyLibrarySource(source)
        case .addLayer(let source): addLayer(source)
        case .replaceLayer(let id, let source): replaceLayer(id: id, source: source)
        case .startTimer(let minutes, let fadeMinutes):
            startTimer(minutes: minutes, fadeMinutes: fadeMinutes)
        case .startTimerAt(let endDate, let fadeMinutes):
            startTimer(endingAt: endDate, fadeMinutes: fadeMinutes)
        case .applyPreset(let preset):
            applyPreset(preset)
            audio.play()
        case .applySoundCharacter(let preset):
            applySoundCharacter(preset)
        case .playScene(let snapshot):
            playScene(snapshot)
        }
    }

    func cancelPendingPremiumAction() {
        pendingPremiumAction = nil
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
        syncAudio(playIfNeeded: true)
    }

    private func replaceLayer(id: UUID, source: SoundSource) {
        guard let index = layers.firstIndex(where: { $0.id == id }) else { return }
        layers[index].replaceSourceWithCalibration(source)
        if case .noise(let kind) = source { selectedNoise = kind }
        syncAudio(playIfNeeded: true)
    }

    func updateLayers(_ updated: [SoundLayer]) {
        stopPreview()
        layers = SoundSceneSafety.normalizedLayers(updated)
        if case .noise(let kind) = layers.first(where: {
            if case .noise = $0.source { true } else { false }
        })?.source {
            selectedNoise = kind
        }
        syncAudio(playIfNeeded: false)
    }

    func playScene(_ snapshot: SoundSceneSnapshot) {
        stopPreview()
        activeSceneID = snapshot.id
        activeSceneName = snapshot.name
        persistActiveSceneIdentity()
        updateLayers(snapshot.layers)
        audio.masterVolume = SoundSceneSafety.normalizedMasterVolume(snapshot.masterVolume)
        audio.setSceneTitle(snapshot.name)
        syncRemoteSceneQueue()
        selectedTab = .listen
        audio.play()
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
        var normalized = Array(layers.prefix(2)).map { layer -> SoundLayer in
            var result = layer
            switch result.source {
            case .noise(let kind) where kind.isPro:
                result.source = .noise(.pink)
            case .ambient(let kind) where kind.isPro:
                result.source = .ambient(.rain)
            default:
                break
            }
            return result
        }
        if normalized.isEmpty {
            normalized = ListeningPreset.deepRest.layers
        }
        guard normalized != layers else { return }
        activeSceneID = nil
        activeSceneName = nil
        persistActiveSceneIdentity()
        updateLayers(normalized)
        toastMessage = AppLocalization.string("Pro sounds were replaced with free sounds because Drift Pro is not active.")
    }

    func markSceneActive(id: UUID, name: String) {
        activeSceneID = id
        activeSceneName = name
        persistActiveSceneIdentity()
        audio.setSceneTitle(name)
        syncRemoteSceneQueue()
    }

    func sceneWasDeleted(id: UUID) {
        guard activeSceneID == id else { return }
        activeSceneID = nil
        activeSceneName = nil
        persistActiveSceneIdentity()
        audio.setSceneTitle(currentTitle)
        syncRemoteSceneQueue()
    }

    func applyPreset(_ preset: ListeningPreset) {
        stopPreview()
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

    var currentSoundCharacter: SoundCharacterPreset {
        SoundCharacterPreset.closest(to: layers)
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
        audio.play()
    }

    private func previewTitle(_ source: SoundSource) -> String {
        String(format: AppLocalization.string("%@ preview"), source.title)
    }

    func previewLockedSource(_ source: SoundSource, durationSeconds: Double = 30) {
        guard source.isPro else { return }
        if previewingSource == source {
            stopPreview()
            return
        }
        stopPreview()
        previewRestoreWasPlaying = audio.isPlaying
        previewRestoreGain = audio.currentRuntimeGain
        previewTimerWasActive = sleepTimer.isActive
        previewTimerCompletionCount = sleepTimer.completionCount
        previewingSource = source
        let previewLayer: SoundLayer
        if case .ambient(let kind) = source {
            previewLayer = SoundLayer(
                source: source,
                volume: kind.previewVolume,
                tone: kind.defaultTone,
                warmth: kind.defaultWarmth,
                width: 0.74
            )
        } else if case .noise(let kind) = source {
            previewLayer = SoundLayer(
                source: source,
                volume: kind.mixVolume,
                tone: kind.defaultTone,
                warmth: kind.defaultWarmth,
                width: kind.defaultWidth
            )
        } else {
            previewLayer = SoundLayer(source: source, volume: 0.56, tone: 0.5, warmth: 0.5, width: 0.62)
        }
        audio.setScene(
            title: previewTitle(source),
            layers: [previewLayer]
        )
        audio.play()

        let duration = max(0.1, durationSeconds)
        let fadeDuration = min(1, duration * 0.3)
        previewTask = Task { @MainActor [weak self] in
            let preFade = max(0, duration - fadeDuration)
            try? await Task.sleep(nanoseconds: UInt64(preFade * 1_000_000_000))
            guard let self, !Task.isCancelled else { return }
            let steps = 12
            for step in 1...steps {
                guard !Task.isCancelled else { return }
                audio.setRuntimeGain(previewRestoreGain * (1 - Double(step) / Double(steps)))
                try? await Task.sleep(
                    nanoseconds: UInt64((fadeDuration / Double(steps)) * 1_000_000_000)
                )
            }
            guard !Task.isCancelled else { return }
            finishPreview()
        }
    }

    func stopPreview() {
        guard previewingSource != nil else { return }
        previewTask?.cancel()
        finishPreview()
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
        let action: PremiumAction
        let displayName: String
        switch request {
        case .preset(let preset):
            action = .applyPreset(preset)
            displayName = preset.name
        case .savedScene(let id):
            guard let snapshot = availableScenes.first(where: { $0.id == id }) else {
                toastMessage = AppLocalization.string("That saved scene is no longer available.")
                return
            }
            action = .playScene(snapshot)
            displayName = snapshot.name
        }
        guard isPro else {
            pendingPremiumAction = action
            showPaywall = true
            return
        }
        pendingPremiumAction = action
        completePendingPremiumAction()
        toastMessage = String(format: AppLocalization.string("Playing %@"), displayName)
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
        toastMessage = String(format: AppLocalization.string("Playing %@"), preset.name)
    }

    private func finishPreview() {
        previewTask = nil
        previewingSource = nil
        audio.setScene(title: currentTitle, layers: layers)
        if sleepTimer.completionCount > previewTimerCompletionCount {
            // The timer owns the final stop. A preview that outlives it must
            // never resurrect playback after its own fade completes.
            audio.resetRuntimeGain()
            audio.pause()
            return
        }
        if sleepTimer.isActive {
            // Timer progress may have changed throughout the preview. Restore
            // its current gain rather than the stale value captured at start.
            audio.setRuntimeGain(sleepTimer.currentFadeGain)
        } else if previewTimerWasActive {
            // The listener cancelled the timer while previewing.
            audio.resetRuntimeGain()
        } else {
            audio.setRuntimeGain(previewRestoreGain)
        }
        if previewRestoreWasPlaying { audio.play() } else { audio.pause() }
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
            UserDefaults.standard.set(activeSceneID.uuidString, forKey: Keys.activeSceneID)
            UserDefaults.standard.set(activeSceneName, forKey: Keys.activeSceneName)
        } else {
            UserDefaults.standard.removeObject(forKey: Keys.activeSceneID)
            UserDefaults.standard.removeObject(forKey: Keys.activeSceneName)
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
        sleepTimer.start(minutes: minutes, fadeMinutes: fadeMinutes) { [weak self] progress in
            guard let self else { return }
            audio.setRuntimeGain(progress)
            audio.setTimerPresentation(
                remainingText: sleepTimer.remainingText,
                endDate: sleepTimer.endDate,
                fadeMinutes: sleepTimer.fadeMinutes
            )
        } onFinish: { [weak self] in
            guard let self else { return }
            audio.pause()
            audio.resetRuntimeGain()
            audio.setTimerPresentation(remainingText: nil)
            DiagnosticLog.shared.record("timer.ended")
        }
        showTimer = false
        toastMessage = String(
            format: AppLocalization.string("Timer set for %d minutes"),
            minutes
        )
        notifySuccess()
    }

    func startTimer(endingAt endDate: Date, fadeMinutes: Int) {
        guard startPlaybackForTimerIfNeeded() else { return }
        rememberTimerRoutine(.clockTime(endDate, fadeMinutes: fadeMinutes))
        DiagnosticLog.shared.record(
            "timer.started target=\(endDate.timeIntervalSince1970) fade=\(fadeMinutes)"
        )
        sleepTimer.start(until: endDate, fadeMinutes: fadeMinutes) { [weak self] progress in
            guard let self else { return }
            audio.setRuntimeGain(progress)
            audio.setTimerPresentation(
                remainingText: sleepTimer.remainingText,
                endDate: sleepTimer.endDate,
                fadeMinutes: sleepTimer.fadeMinutes
            )
        } onFinish: { [weak self] in
            guard let self else { return }
            audio.pause()
            audio.resetRuntimeGain()
            audio.setTimerPresentation(remainingText: nil)
            DiagnosticLog.shared.record("timer.ended")
        }
        showTimer = false
        toastMessage = String(
            format: AppLocalization.string("Timer set for %@"),
            appLanguage.shortTime(endDate)
        )
        notifySuccess()
    }

    func cancelTimer() {
        DiagnosticLog.shared.record("timer.cancelled")
        sleepTimer.cancel { [weak self] in
            self?.audio.resetRuntimeGain()
            self?.audio.setTimerPresentation(remainingText: nil)
        }
    }

    private func startPlaybackForTimerIfNeeded() -> Bool {
        guard !audio.isPlaying else { return true }
        audio.play()
        guard audio.isPlaying else {
            toastMessage = audio.lastError
                ?? AppLocalization.string("Unable to start audio. Please try again.")
            return false
        }
        presentVolumeReminderIfNeeded()
        return true
    }

    private func rememberTimerRoutine(_ routine: TimerRoutine) {
        lastTimerRoutine = routine
        if let data = try? JSONEncoder().encode(routine) {
            UserDefaults.standard.set(data, forKey: Keys.lastTimerRoutine)
        }
    }

    private func syncAudio(playIfNeeded: Bool) {
        if let data = try? JSONEncoder().encode(layers) {
            UserDefaults.standard.set(data, forKey: Keys.layers)
        }
        audio.setScene(title: currentTitle, layers: layers)
        syncRemoteSceneQueue()
        if playIfNeeded || audio.isPlaying { audio.play() }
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
        guard volumeReminderEnabled,
              !UserDefaults.standard.bool(forKey: Keys.didShowVolumeReminder) else { return }
        UserDefaults.standard.set(true, forKey: Keys.didShowVolumeReminder)
        toastMessage = AppLocalization.string("Keep the volume at a comfortable level")
    }

    private enum Keys {
        static let onboarding = "drift.onboarding.completed"
        static let appearance = "drift.appearance"
        static let language = "drift.language"
        static let layers = "drift.layers"
        static let haptics = "drift.experience.haptics"
        static let volumeReminder = "drift.experience.volumeReminder"
        static let didShowVolumeReminder = "drift.experience.didShowVolumeReminder"
        static let autoPlayOnLaunch = "drift.playback.autoPlayOnLaunch"
        static let activeSceneID = "drift.scene.activeID"
        static let activeSceneName = "drift.scene.activeName"
        static let lastTimerRoutine = "drift.timer.lastRoutine"
    }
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
    case replaceLayer(UUID, SoundSource)
    case startTimer(minutes: Int, fadeMinutes: Int)
    case startTimerAt(endDate: Date, fadeMinutes: Int)
    case applyPreset(ListeningPreset)
    case applySoundCharacter(SoundCharacterPreset)
    case playScene(SoundSceneSnapshot)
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
        case .quietCabin: AppLocalization.string("White Noise")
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
                SoundLayer(source: .noise(.white), volume: 0.58, tone: 0.38, warmth: 0.62, width: 0.34)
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
