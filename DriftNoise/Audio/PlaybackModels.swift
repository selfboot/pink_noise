import AVFoundation
import Foundation

enum PlaybackOutput: Equatable {
    case local, headphones, bluetooth, airPlay

    init(ports: [AVAudioSession.Port]) {
        if ports.contains(.airPlay) { self = .airPlay }
        else if ports.contains(.builtInSpeaker) { self = .local }
        else if ports.contains(where: AudioRoutePolicy.isBluetoothOutput) {
            self = .bluetooth
        } else if ports.contains(where: AudioRoutePolicy.isPersonalAudioOutput) {
            self = .headphones
        } else {
            self = .local
        }
    }

    var isPersonal: Bool { self == .headphones || self == .bluetooth }

    func symbol(volume: Double) -> String {
        switch self {
        case .local: volume < 0.5 ? "speaker.wave.1.fill" : "speaker.wave.2.fill"
        case .headphones, .bluetooth: "headphones"
        case .airPlay: "airplayaudio"
        }
    }
}

enum AudioRoutePolicy {
    /// Ambient sound is commonly expected to keep a sleep/focus session alive
    /// when Bluetooth disappears. Privacy-conscious listeners can still opt in
    /// to pausing from Playback settings.
    static let pauseOnDisconnectByDefault = false

    static func isBluetoothOutput(_ port: AVAudioSession.Port) -> Bool {
        switch port {
        case .bluetoothA2DP, .bluetoothHFP, .bluetoothLE:
            true
        default:
            false
        }
    }

    static func isPersonalAudioOutput(_ port: AVAudioSession.Port) -> Bool {
        port == .headphones || port == .usbAudio || isBluetoothOutput(port)
    }

    static func removedPersonalAudioOutput(_ outputs: [AVAudioSession.Port]) -> Bool {
        outputs.contains(where: isPersonalAudioOutput)
    }
}

enum PlaybackHealthEvent: String, Codable, Equatable {
    case ready
    case playing
    case userPaused
    case userStopped
    case interrupted
    case resumedAfterInterruption
    case pausedForRouteChange
    case recoveringConfiguration
    case recoveringMediaServices
    case recoveringForeground
    case recoverySucceeded
    case failed

    var title: String {
        switch self {
        case .ready: AppLocalization.string("Ready")
        case .playing: AppLocalization.string("Playing normally")
        case .userPaused: AppLocalization.string("Paused by you")
        case .userStopped: AppLocalization.string("Stopped by you")
        case .interrupted: AppLocalization.string("Paused for an interruption")
        case .resumedAfterInterruption: AppLocalization.string("Resuming after interruption")
        case .pausedForRouteChange: AppLocalization.string("Paused after audio device disconnected")
        case .recoveringConfiguration: AppLocalization.string("Recovering after route change")
        case .recoveringMediaServices: AppLocalization.string("Recovering audio services")
        case .recoveringForeground: AppLocalization.string("Checking playback")
        case .recoverySucceeded: AppLocalization.string("Playback recovered")
        case .failed: AppLocalization.string("Playback needs attention")
        }
    }
}

struct PlaybackHealthSnapshot: Equatable {
    var lastEvent: PlaybackHealthEvent = .ready
    var recoveryCount = 0
    var failureCount = 0
    var lastSuccessfulStart: Date?
}

enum PlaybackRecoveryPolicy {
    static func shouldResumeAfterInterruption(
        wasPlayingBeforeInterruption: Bool,
        userStillWantsPlayback: Bool,
        resumeEnabled: Bool,
        systemShouldResume: Bool
    ) -> Bool {
        wasPlayingBeforeInterruption
            && userStillWantsPlayback
            && resumeEnabled
            && systemShouldResume
    }
}

struct NowPlayingPresentation: Equatable {
    let title: String
    let sourceSummary: String
    let timerSummary: String?
    let artworkSource: SoundSource
    let queueCount: Int
    let queueIndex: Int?

    // Drift renders local, repeatable audio. It is continuous, but it is not a
    // live broadcast. Marking it as live causes iOS to retire the Now Playing
    // item aggressively when the user pauses it.
    var isLiveStream: Bool { false }

    /// The Lock Screen reliably renders the artist line, while album metadata
    /// is often omitted. Put an active sleep timer on that visible line so the
    /// remaining time is glanceable without opening Drift.
    var lockScreenSubtitle: String { timerSummary ?? sourceSummary }

    static func coverSource(for layers: [SoundLayer]) -> SoundSource? {
        let audible = layers.lazy.filter(\.isAudible)
        return audible.first { layer in
            if case .ambient = layer.source { return true }
            return false
        }?.source ?? audible.first?.source
    }

    static func make(
        sceneTitle: String,
        layers: [SoundLayer],
        timerSummary: String?,
        queueCount: Int,
        queueIndex: Int?
    ) -> NowPlayingPresentation? {
        guard let artworkSource = coverSource(for: layers) else { return nil }

        return NowPlayingPresentation(
            title: sceneTitle,
            sourceSummary: layers.lazy.filter(\.isAudible).prefix(3).map(\.source.title).joined(separator: " · "),
            timerSummary: timerSummary,
            artworkSource: artworkSource,
            queueCount: max(0, queueCount),
            queueIndex: queueIndex.flatMap { index in
                guard queueCount > 0 else { return nil }
                return min(max(index, 0), queueCount - 1)
            }
        )
    }
}

enum SoundCharacterPreset: String, CaseIterable, Identifiable {
    case deep
    case natural
    case clear

    var id: String { rawValue }

    var title: String {
        switch self {
        case .deep: AppLocalization.string("Deep")
        case .natural: AppLocalization.string("Natural")
        case .clear: AppLocalization.string("Clear")
        }
    }

    var symbol: String {
        switch self {
        case .deep: "waveform.path.ecg.rectangle"
        case .natural: "leaf"
        case .clear: "sparkles"
        }
    }

    func apply(to layers: [SoundLayer]) -> [SoundLayer] {
        layers.map { layer in
            var result = layer
            let natural = Self.naturalToneAndWarmth(for: layer.source)
            switch self {
            case .deep:
                result.tone = Self.clamp(natural.tone - 0.18)
                result.warmth = Self.clamp(natural.warmth + 0.18)
            case .natural:
                result.tone = natural.tone
                result.warmth = natural.warmth
            case .clear:
                result.tone = Self.clamp(natural.tone + 0.18)
                result.warmth = Self.clamp(natural.warmth - 0.14)
            }
            return result
        }
    }

    static func closest(to layers: [SoundLayer]) -> SoundCharacterPreset {
        guard !layers.isEmpty else { return .natural }
        return allCases.min { lhs, rhs in
            distance(of: lhs, from: layers) < distance(of: rhs, from: layers)
        } ?? .natural
    }

    private static func distance(
        of preset: SoundCharacterPreset,
        from layers: [SoundLayer]
    ) -> Double {
        let transformed = preset.apply(to: layers)
        return zip(layers, transformed).reduce(0) { result, pair in
            result + abs(pair.0.tone - pair.1.tone) + abs(pair.0.warmth - pair.1.warmth)
        }
    }

    private static func naturalToneAndWarmth(for source: SoundSource) -> (tone: Double, warmth: Double) {
        switch source {
        case .noise(let kind): (kind.defaultTone, kind.defaultWarmth)
        case .ambient(let kind): (kind.defaultTone, kind.defaultWarmth)
        case .unavailable: (0.5, 0.5)
        }
    }

    private static func clamp(_ value: Double) -> Double {
        min(max(value, 0), 1)
    }
}
