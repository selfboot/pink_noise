import AVFoundation
import Foundation

final class NoiseRenderer: @unchecked Sendable {
    private let commandQueue = DriftAudioCommandQueueCreate()!
    private let sampleLibrary = AmbientSampleLibrary()
    private let sampleInstallLock = NSLock()
    private var preparedSamples: [AmbientKind: AmbientSample] = [:]
    private var runtimes: [RuntimeLayer] = []
    private var scratchRuntimes: [RuntimeLayer] = []
    private var masterGain: Float = 0.78
    private var targetMasterGain: Float = 0.78
    private var mixNormalization: Float = 1
    private(set) var renderAnomalyCount = 0
    var runtimeCountForTesting: Int { runtimes.count }
    var renderEpoch: UInt64 { DriftAudioCommandQueueRenderEpoch(commandQueue) }
    private let ambientSessionSalt: UInt64

    init(ambientSessionSalt: UInt64 = UInt64.random(in: 1...UInt64.max)) {
        self.ambientSessionSalt = ambientSessionSalt
        runtimes.reserveCapacity(8)
        scratchRuntimes.reserveCapacity(8)
    }

    deinit {
        var pending = DriftAudioRenderCommandMake(0)
        while DriftAudioCommandQueueDequeue(commandQueue, &pending) {
            Self.releaseRetainedSamples(in: &pending)
        }
        DriftAudioCommandQueueDestroy(commandQueue)
    }

    func update(layers: [SoundLayer], masterGain: Double) {
        let requestedLayers = Array(layers.prefix(3))
        let safeMasterGain = masterGain.isFinite ? masterGain : 0.78
        var command = DriftAudioRenderCommandMake(
            Float(max(0, min(safeMasterGain, 1)))
        )
        for (index, layer) in requestedLayers.enumerated() {
            let encoded = Self.encode(layer.source)
            let retainedSample = preparedSample(for: layer.source).map {
                UInt(bitPattern: Unmanaged.passRetained($0).toOpaque())
            } ?? 0
            DriftAudioRenderCommandSetLayer(
                &command,
                UInt32(index),
                Self.identity(for: layer.id, position: index),
                encoded.type,
                encoded.value,
                retainedSample,
                Float(layer.isMuted ? 0 : max(0, min(layer.volume, 1))),
                Float(max(0, min(layer.tone, 1))),
                Float(max(0, min(layer.warmth, 1))),
                Float(max(0, min(layer.width, 1)))
            )
        }
        if !DriftAudioCommandQueueEnqueue(commandQueue, &command) {
            Self.releaseRetainedSamples(in: &command)
        }
    }

    /// Decoding never runs in the render callback or on the UI actor. The
    /// subsequent command publication is the release/acquire hand-off that
    /// makes the installed immutable sample visible to the renderer.
    func prepareAmbientSamples(for layers: [SoundLayer]) {
        let kinds = Set(layers.prefix(3).compactMap { layer -> AmbientKind? in
            guard case .ambient(let kind) = layer.source else { return nil }
            return kind
        })
        for kind in kinds {
            sampleInstallLock.lock()
            let needsLoad = preparedSamples[kind] == nil
            sampleInstallLock.unlock()
            guard needsLoad, let sample = sampleLibrary.sample(for: kind) else { continue }
            sampleInstallLock.lock()
            if preparedSamples[kind] == nil { preparedSamples[kind] = sample }
            sampleInstallLock.unlock()
        }
    }

    /// Runtime layers retain their immutable sample until their fade completes,
    /// so unused install slots can be released immediately without interrupting
    /// audio already in flight.
    func releaseUnusedAmbientSamples(keeping kinds: Set<AmbientKind>) {
        sampleInstallLock.lock()
        preparedSamples = preparedSamples.filter { kinds.contains($0.key) }
        sampleInstallLock.unlock()
        sampleLibrary.releaseUnused(keeping: kinds)
    }

    func render(
        frameCount: AVAudioFrameCount,
        audioBufferList: UnsafeMutableAudioBufferListPointer,
        sampleRate: Double = 48_000
    ) {
        guard audioBufferList.count > 0 else { return }
        DriftAudioCommandQueueMarkRender(commandQueue)
        drainCommands()
        runtimes.removeAll { $0.canBeRemoved }
        let count = Int(frameCount)
        let left = audioBufferList[0].mData?.assumingMemoryBound(to: Float.self)
        let right = audioBufferList.count > 1
            ? audioBufferList[1].mData?.assumingMemoryBound(to: Float.self)
            : left
        guard let left, let right else { return }

        let rate = Float(max(sampleRate, 8_000))
        let masterStep = smoothingFactor(milliseconds: 50, sampleRate: rate)
        let normalizationStep = smoothingFactor(milliseconds: 120, sampleRate: rate)
        for frame in 0..<count {
            masterGain += (targetMasterGain - masterGain) * masterStep
            var leftMix: Float = 0
            var rightMix: Float = 0
            var gainEnergy: Float = 0

            for index in runtimes.indices {
                let pair = runtimes[index].nextStereoSample(sampleRate: rate)
                leftMix += pair.left
                rightMix += pair.right
                let layerGain = runtimes[index].currentGain
                gainEnergy += layerGain * layerGain
            }

            let normalizationTarget: Float = gainEnergy > 1 ? 1 / sqrt(gainEnergy) : 1
            mixNormalization += (normalizationTarget - mixNormalization) * normalizationStep
            let gain = masterGain * mixNormalization
            left[frame] = safetyLimit(leftMix * gain)
            right[frame] = safetyLimit(rightMix * gain)
        }
    }

    private func drainCommands() {
        var command = DriftAudioRenderCommandMake(targetMasterGain)
        while DriftAudioCommandQueueDequeue(commandQueue, &command) {
            apply(command)
        }
    }

    private func apply(_ command: DriftAudioRenderCommand) {
        var command = command
        targetMasterGain = max(0, min(command.masterGain, 1))
        scratchRuntimes.removeAll(keepingCapacity: true)
        var matchedMask: UInt64 = 0

        for index in 0..<Int(min(command.layerCount, UInt32(DRIFT_AUDIO_MAX_LAYERS))) {
            let layer = DriftAudioRenderCommandGetLayer(&command, UInt32(index))
            let source = Self.decode(type: layer.sourceType, value: layer.sourceValue)
            let sample = Self.takeRetainedSample(from: layer.samplePointer)
            let match = runtimes.indices.first { runtimeIndex in
                matchedMask & (1 << UInt64(runtimeIndex)) == 0
                    && runtimes[runtimeIndex].id == layer.identity
                    && !runtimes[runtimeIndex].isRetiring
            }
            if let match {
                matchedMask |= 1 << UInt64(match)
                var runtime = runtimes[match]
                if runtime.source == source,
                   runtime.hasCompatibleSample(sample) {
                    runtime.apply(layer, ambientSample: sample)
                    scratchRuntimes.append(runtime)
                } else {
                    runtime.retire()
                    scratchRuntimes.append(runtime)
                    scratchRuntimes.append(RuntimeLayer(
                        command: layer,
                        source: source,
                        ambientSample: sample,
                        ambientStartSeed: ambientStartSeed(for: layer.identity),
                        startsSilent: true
                    ))
                }
            } else {
                scratchRuntimes.append(RuntimeLayer(
                    command: layer,
                    source: source,
                    ambientSample: sample,
                    ambientStartSeed: ambientStartSeed(for: layer.identity),
                    // A cold start can begin at any point in a long recording.
                    // Always ramp a newly-created layer so a non-zero first
                    // sample cannot become an audible click.
                    startsSilent: true
                ))
            }
        }

        for index in runtimes.indices where matchedMask & (1 << UInt64(index)) == 0 {
            var runtime = runtimes[index]
            runtime.retire()
            scratchRuntimes.append(runtime)
        }
        while scratchRuntimes.count > 8 {
            var removable: Int?
            for index in scratchRuntimes.indices where scratchRuntimes[index].isRetiring {
                if removable == nil
                    || scratchRuntimes[index].currentGain < scratchRuntimes[removable!].currentGain {
                    removable = index
                }
            }
            guard let removable else { break }
            scratchRuntimes.remove(at: removable)
        }
        swap(&runtimes, &scratchRuntimes)
    }

    private func preparedSample(for source: SoundSource) -> AmbientSample? {
        guard case .ambient(let kind) = source else { return nil }
        sampleInstallLock.lock()
        let sample = preparedSamples[kind]
        sampleInstallLock.unlock()
        return sample
    }

    private func ambientStartSeed(for identity: UInt64) -> UInt64 {
        ambientSessionSalt == 0 ? 0 : identity ^ ambientSessionSalt
    }

    private static func takeRetainedSample(from pointer: UInt) -> AmbientSample? {
        guard pointer != 0, let rawPointer = UnsafeRawPointer(bitPattern: pointer) else { return nil }
        return Unmanaged<AmbientSample>.fromOpaque(rawPointer).takeRetainedValue()
    }

    private static func releaseRetainedSamples(in command: inout DriftAudioRenderCommand) {
        for index in 0..<Int(min(command.layerCount, UInt32(DRIFT_AUDIO_MAX_LAYERS))) {
            let layer = DriftAudioRenderCommandGetLayer(&command, UInt32(index))
            _ = takeRetainedSample(from: layer.samplePointer)
        }
    }

    private static func encode(_ source: SoundSource) -> (type: Int32, value: Int32) {
        switch source {
        case .noise(let kind):
            return (0, Int32(NoiseKind.allCases.firstIndex(of: kind) ?? 0))
        case .ambient(let kind):
            return (1, Int32(AmbientKind.allCases.firstIndex(of: kind) ?? 0))
        case .unavailable:
            return (2, 0)
        }
    }

    private static func decode(type: Int32, value: Int32) -> SoundSource {
        if type == 0, NoiseKind.allCases.indices.contains(Int(value)) {
            return .noise(NoiseKind.allCases[Int(value)])
        }
        if type == 1, AmbientKind.allCases.indices.contains(Int(value)) {
            return .ambient(AmbientKind.allCases[Int(value)])
        }
        return .unavailable("render.invalid")
    }

    private static func identity(for id: UUID, position: Int) -> UInt64 {
        var uuid = id.uuid
        let hash = withUnsafeBytes(of: &uuid) { bytes in
            bytes.reduce(UInt64(0xcbf29ce484222325)) { partial, byte in
                (partial ^ UInt64(byte)) &* 0x100000001b3
            }
        }
        return hash ^ (UInt64(position) &* 0x9E3779B97F4A7C15)
    }

    private func smoothingFactor(milliseconds: Float, sampleRate: Float) -> Float {
        1 - exp(-1 / max(milliseconds * 0.001 * sampleRate, 1))
    }

    /// Stays exactly linear through the normal listening range. A short safety
    /// knee catches malformed scenes; the graph's peak limiter handles final
    /// inter-sample peaks on device.
    private func safetyLimit(_ value: Float) -> Float {
        guard value.isFinite else {
            renderAnomalyCount += 1
            return 0
        }
        let magnitude = abs(value)
        guard magnitude > 0.82 else { return value }
        let limited = 0.82 + 0.179 * tanh((magnitude - 0.82) / 0.179)
        return value.sign == .minus ? -limited : limited
    }
}

private struct StereoSample {
    let left: Float
    let right: Float
}

private struct RuntimeLayer {
    let id: UInt64
    var source: SoundSource
    var gain: Float
    var tone: Float
    var warmth: Float
    var width: Float
    var targetGain: Float
    var targetTone: Float
    var targetWarmth: Float
    var targetWidth: Float
    private(set) var isRetiring = false

    private var randomState: UInt64
    private var pinkB0: Float = 0
    private var pinkB1: Float = 0
    private var pinkB2: Float = 0
    private var pinkB3: Float = 0
    private var pinkB4: Float = 0
    private var pinkB5: Float = 0
    private var pinkB6: Float = 0
    private var brown: Float = 0
    private var lowPass: Float = 0
    private var midPass: Float = 0
    private var sourceLowPass: Float = 0
    private var sourceLowPass2: Float = 0
    private var sourceMidPass: Float = 0
    private var previousWhite: Float = 0
    private var allPassState1: Float = 0
    private var allPassState2: Float = 0
    private var recordedLowPassLeft: Float = 0
    private var recordedLowPassRight: Float = 0
    private var recordedMidPassLeft: Float = 0
    private var recordedMidPassRight: Float = 0
    private var ambientSample: AmbientSample?
    private var ambientFrame: Double = 0
    private var phase: Float = 0
    private var phase2: Float = 0
    private var phase3: Float = 0
    private var rainEnvelope: Float = 0
    private var eventEnvelope: Float = 0
    private var eventEnvelope2: Float = 0
    private var railSecondaryEnvelope: Float = 0
    private var railSecondaryCountdown = 0

    init(
        command: DriftAudioLayerCommand,
        source: SoundSource,
        ambientSample: AmbientSample?,
        ambientStartSeed: UInt64,
        startsSilent: Bool
    ) {
        id = command.identity
        self.source = source
        gain = startsSilent ? 0 : command.gain
        tone = command.tone
        warmth = command.warmth
        width = command.width
        targetGain = command.gain
        targetTone = command.tone
        targetWarmth = command.warmth
        targetWidth = command.width
        self.ambientSample = ambientSample
        randomState = command.identity ^ 0x9E3779B97F4A7C15
        if randomState == 0 { randomState = 0xA4093822299F31D0 }
        if let ambientSample,
           case .ambient(let kind) = source,
           AmbientLoopPolicy.supportsRandomStart(kind) {
            let crossfadeFrames = AmbientLoopPolicy.crossfadeFrames(
                for: kind,
                sampleRate: ambientSample.sampleRate,
                frameCount: ambientSample.frameCount
            )
            ambientFrame = AmbientLoopPolicy.startFrame(
                seed: ambientStartSeed,
                frameCount: ambientSample.frameCount,
                crossfadeFrames: crossfadeFrames
            )
        }
        if source == .ambient(.thunder) { eventEnvelope = 0.92 }
    }

    var currentGain: Float { gain }
    var canBeRemoved: Bool { isRetiring && gain < 0.000_05 }

    func hasCompatibleSample(_ sample: AmbientSample?) -> Bool {
        (ambientSample == nil) == (sample == nil)
    }

    mutating func apply(_ command: DriftAudioLayerCommand, ambientSample: AmbientSample?) {
        targetGain = command.gain
        targetTone = command.tone
        targetWarmth = command.warmth
        targetWidth = command.width
        if self.ambientSample == nil {
            self.ambientSample = ambientSample
        }
    }

    mutating func retire() {
        isRetiring = true
        targetGain = 0
    }

    mutating func nextStereoSample(sampleRate: Float) -> StereoSample {
        // Time constants stay stable even if a route renders at a non-canonical
        // rate. Layer topology changes use a slightly longer, click-free fade.
        let safeRate = max(sampleRate, 8_000)
        let gainStep = 1 - exp(-1 / (0.075 * safeRate))
        let shapeStep = 1 - exp(-1 / (0.095 * safeRate))
        gain += (targetGain - gain) * gainStep
        tone += (targetTone - tone) * shapeStep
        warmth += (targetWarmth - warmth) * shapeStep
        width += (targetWidth - width) * shapeStep

        if case .ambient(let kind) = source, let ambientSample {
            let recorded = nextRecordedSample(
                ambientSample,
                outputSampleRate: sampleRate,
                kind: kind
            )
            let recordedLowStep = 1 - exp(-2 * Float.pi * 280 / max(sampleRate, 8_000))
            let recordedMidStep = 1 - exp(-2 * Float.pi * 2_200 / max(sampleRate, 8_000))
            recordedLowPassLeft += (recorded.left - recordedLowPassLeft) * recordedLowStep
            recordedLowPassRight += (recorded.right - recordedLowPassRight) * recordedLowStep
            recordedMidPassLeft += (recorded.left - recordedMidPassLeft) * recordedMidStep
            recordedMidPassRight += (recorded.right - recordedMidPassRight) * recordedMidStep
            let shapedLeft = shapeRecorded(
                recorded.left,
                lowPass: recordedLowPassLeft,
                midPass: recordedMidPassLeft,
                kind: kind
            )
            let shapedRight = shapeRecorded(
                recorded.right,
                lowPass: recordedLowPassRight,
                midPass: recordedMidPassRight,
                kind: kind
            )

            // Field recordings provide the scene identity. Their source crest
            // factors and stereo layouts differ considerably, so the recording
            // gain is calibrated after scene voicing against the same rendered
            // RMS reference as procedural noise colours. A very quiet identity
            // signature reinforces selected Places scenes on small
            // speakers; it never replaces the real recording.
            let blend = recordedPlaceBlend(for: kind)
            let signature = blend.signature > 0
                ? nextAmbient(kind, sampleRate: sampleRate) * blend.signature
                : 0
            let recordedLeft = shapedLeft * blend.recording
            let recordedRight = shapedRight * blend.recording
            let middle = (recordedLeft + recordedRight) * 0.5 + signature
            let nativeSide = (recordedLeft - recordedRight) * (0.18 + width * 0.82) * 0.5
            return StereoSample(left: (middle + nativeSide) * gain, right: (middle - nativeSide) * gain)
        }

        let raw = nextSourceSample(sampleRate: sampleRate)
        let lowStep = 1 - exp(-2 * Float.pi * 280 / max(sampleRate, 8_000))
        lowPass += (raw - lowPass) * lowStep
        let high = raw - lowPass
        let toneShaped = lowPass * (1.25 - tone * 0.55) + high * (0.42 + tone * 0.90)
        let warmShaped = toneShaped + lowPass * warmth * 0.38

        let decorrelated = nextDecorrelatedSample(warmShaped)
        let rightSignal = warmShaped * (1 - width) + decorrelated * width
        return StereoSample(left: warmShaped * gain, right: rightSignal * gain)
    }

    private mutating func nextDecorrelatedSample(_ input: Float) -> Float {
        let first = -0.67 * input + allPassState1
        allPassState1 = input + 0.67 * first
        let second = 0.41 * first + allPassState2
        allPassState2 = first - 0.41 * second
        return second
    }

    private func shapeRecorded(
        _ raw: Float,
        lowPass: Float,
        midPass: Float,
        kind: AmbientKind
    ) -> Float {
        let low = lowPass
        let middle = midPass - lowPass
        let high = raw - midPass

        // Places need different playback voicing, not just three recordings
        // passed through the same noise-colour filter. These broad, gentle
        // bands preserve the field recording while keeping each semantic cue
        // audible on an iPhone speaker.
        switch kind {
        case .fan:
            return low * (1.18 + warmth * 0.18)
                + middle * (0.68 + tone * 0.30)
                + high * (0.16 + tone * 0.22)
        case .train:
            return low * (0.94 + warmth * 0.16)
                + middle * (0.92 + tone * 0.34)
                + high * (0.46 + tone * 0.42)
        case .cabin:
            return low * (1.02 + warmth * 0.16)
                + middle * (0.60 + tone * 0.24)
                + high * (0.70 + tone * 0.48)
        case .airConditioner:
            return low * (1.24 + warmth * 0.20)
                + middle * (0.58 + tone * 0.24)
                + high * (0.14 + tone * 0.18)
        case .quietCafe:
            return low * (0.78 + warmth * 0.12)
                + middle * (0.98 + tone * 0.34)
                + high * (0.48 + tone * 0.40)
        case .warmLaundry:
            return low * (1.12 + warmth * 0.18)
                + middle * (0.78 + tone * 0.28)
                + high * (0.22 + tone * 0.24)
        case .summerNight, .forestMorning:
            return low * (0.72 + warmth * 0.12)
                + middle * (0.88 + tone * 0.24)
                + high * (0.72 + tone * 0.48)
        case .campfire:
            return low * (1.08 + warmth * 0.20)
                + middle * (0.88 + tone * 0.28)
                + high * (0.56 + tone * 0.42)
        case .rain, .thunder, .ocean, .wind, .forestStream:
            let upper = middle + high
            let toneShaped = low * (1.18 - tone * 0.38) + upper * (0.62 + tone * 0.62)
            return toneShaped + low * warmth * 0.20
        }
    }

    private func recordedPlaceBlend(for kind: AmbientKind) -> (recording: Float, signature: Float) {
        switch kind {
        case .rain: (2.28, 0)
        case .thunder: (1.38, 0)
        case .ocean: (1.92, 0)
        case .wind: (2.40, 0)
        case .summerNight: (3.60, 0)
        case .forestStream: (3.24, 0)
        case .campfire: (1.78, 0)
        case .forestMorning: (3.24, 0)
        case .fan: (1.18, 0.10)
        case .train: (1.62, 0.10)
        case .cabin: (1.80, 0.10)
        case .airConditioner: (1.14, 0.07)
        case .quietCafe: (2.25, 0)
        case .warmLaundry: (1.95, 0.07)
        }
    }

    private mutating func nextRecordedSample(
        _ sample: AmbientSample,
        outputSampleRate: Float,
        kind: AmbientKind
    ) -> StereoSample {
        let count = sample.frameCount
        guard count > 1 else { return StereoSample(left: 0, right: 0) }
        if !ambientFrame.isFinite { ambientFrame = 0 }

        let index = min(Int(ambientFrame), count - 1)
        let nextIndex = (index + 1) % count
        let fraction = Float(ambientFrame - Double(index))
        var left = sample.value(channel: sample.left, at: index, next: nextIndex, fraction: fraction)
        var right = sample.value(channel: sample.right, at: index, next: nextIndex, fraction: fraction)

        let crossfadeFrames = AmbientLoopPolicy.crossfadeFrames(
            for: kind,
            sampleRate: sample.sampleRate,
            frameCount: count
        )
        if index >= count - crossfadeFrames {
            let headIndex = index - (count - crossfadeFrames)
            let headNext = min(headIndex + 1, crossfadeFrames - 1)
            let progress = Float(headIndex) / Float(max(crossfadeFrames - 1, 1))
            let headLeft = sample.value(channel: sample.left, at: headIndex, next: headNext, fraction: fraction)
            let headRight = sample.value(channel: sample.right, at: headIndex, next: headNext, fraction: fraction)
            let gains = AmbientLoopPolicy.overlapGains(progress: progress)
            let tailGain = gains.tail
            let headGain = gains.head
            left = left * tailGain + headLeft * headGain
            right = right * tailGain + headRight * headGain
        }

        ambientFrame += sample.sampleRate / Double(max(outputSampleRate, 1))
        if ambientFrame >= Double(count) {
            // The head was already heard during the overlap, so resume after
            // it instead of replaying it and creating a periodic double beat.
            ambientFrame = AmbientLoopPolicy.wrappedFrame(
                ambientFrame,
                frameCount: count,
                crossfadeFrames: crossfadeFrames
            )
        }
        return StereoSample(left: left, right: right)
    }

    private mutating func nextSourceSample(sampleRate: Float) -> Float {
        switch source {
        case .noise(let kind):
            return nextNoise(kind)
        case .ambient(let kind):
            return nextAmbient(kind, sampleRate: sampleRate)
        case .unavailable:
            return 0
        }
    }

    private mutating func nextNoise(_ kind: NoiseKind) -> Float {
        let white = nextWhite()
        switch kind {
        case .white:
            return white * 0.58
        case .pink:
            pinkB0 = 0.99886 * pinkB0 + white * 0.0555179
            pinkB1 = 0.99332 * pinkB1 + white * 0.0750759
            pinkB2 = 0.96900 * pinkB2 + white * 0.1538520
            pinkB3 = 0.86650 * pinkB3 + white * 0.3104856
            pinkB4 = 0.55000 * pinkB4 + white * 0.5329522
            pinkB5 = -0.7616 * pinkB5 - white * 0.0168980
            let pink = pinkB0 + pinkB1 + pinkB2 + pinkB3 + pinkB4 + pinkB5 + pinkB6 + white * 0.5362
            pinkB6 = white * 0.115926
            return pink * 0.105
        case .brown:
            brown = (brown + 0.021 * white) / 1.021
            return brown * 2.6
        case .blue:
            let blue = (white - previousWhite) * 0.46
            previousWhite = white
            return blue
        case .green:
            // "Green" is not a formal IEC color. The useful convention is a
            // nature-like, mid-focused band: remove sub-bass drift and the
            // brittle top octave while leaving a broad 70–1,000 Hz body.
            sourceLowPass = sourceLowPass * 0.992 + white * 0.008
            sourceMidPass = sourceMidPass * 0.89 + white * 0.11
            return (sourceMidPass - sourceLowPass) * 1.85
        case .grey:
            // Grey noise approximates equal perceived loudness, so it has a
            // gentle mid dip with more low- and high-frequency energy than
            // white noise. It should sound broad, not like a second white.
            brown = (brown + 0.018 * white) / 1.018
            let blue = white - previousWhite
            previousWhite = white
            sourceMidPass = sourceMidPass * 0.94 + white * 0.06
            return white * 0.12 + brown * 1.34 + blue * 0.30 - sourceMidPass * 0.10
        }
    }

    private mutating func nextAmbient(_ kind: AmbientKind, sampleRate: Float) -> Float {
        let white = nextWhite()
        let white2 = nextWhite()
        switch kind {
        case .rain:
            sourceLowPass = sourceLowPass * 0.996 + white * 0.004
            sourceMidPass = sourceMidPass * 0.88 + white * 0.12
            let fineRain = white2 - previousWhite * 0.72
            previousWhite = white2

            phase += 0.075 / sampleRate
            if phase >= 1 { phase -= 1 }
            let showerDrift = 0.72 + 0.18 * sin(phase * .pi * 2)

            if randomState & 0x1FFF == 0 {
                rainEnvelope = 1
                phase2 = 0
            }
            phase2 += 1_450 / sampleRate
            if phase2 >= 1 { phase2 -= 1 }
            let droplet = rainEnvelope * (sin(phase2 * .pi * 2) * 0.20 + fineRain * 0.16)
            rainEnvelope *= 0.9915

            let broadShower = (sourceMidPass - sourceLowPass) * 0.62 + fineRain * 0.055
            return broadShower * showerDrift + droplet
        case .thunder:
            brown = (brown + white * 0.0045) / 1.0045
            sourceLowPass = sourceLowPass * 0.9991 + white2 * 0.0009
            sourceLowPass2 = sourceLowPass2 * 0.996 + white * 0.004
            if randomState & 0x3FFFF == 0 {
                eventEnvelope = 1
                eventEnvelope2 = 1
                phase = 0
                phase2 = 0
            }
            phase += 36 / sampleRate
            if phase >= 1 { phase -= 1 }
            phase2 += 49 / sampleRate
            if phase2 >= 1 { phase2 -= 1 }
            eventEnvelope *= 0.99991
            eventEnvelope2 *= 0.999965
            let distantRain = (sourceLowPass2 - sourceLowPass) * 0.34
            let impact = eventEnvelope * (brown * 4.1 + sin(phase * .pi * 2) * 0.34)
            let rollingTail = eventEnvelope2 * (sourceLowPass * 4.8 + sin(phase2 * .pi * 2) * 0.10)
            return distantRain + brown * 0.54 + impact + rollingTail
        case .ocean:
            brown = (brown + white * 0.007) / 1.007
            sourceLowPass = sourceLowPass * 0.994 + white2 * 0.006
            sourceMidPass = sourceMidPass * 0.82 + white2 * 0.18
            phase += 0.086 / sampleRate
            if phase >= 1 { phase -= 1 }
            phase2 += 0.037 / sampleRate
            if phase2 >= 1 { phase2 -= 1 }
            let primary = (sin(phase * .pi * 2 - .pi / 2) + 1) * 0.5
            let secondary = (sin(phase2 * .pi * 2 + 0.8) + 1) * 0.5
            let swell = 0.13 + 0.64 * primary + 0.20 * secondary
            let foam = (white2 - sourceMidPass) * pow(primary, 2.2) * 0.20
            let undertow = (brown * 1.72 + sourceLowPass * 0.82) * swell
            return undertow + foam
        case .wind:
            sourceLowPass = sourceLowPass * 0.996 + white * 0.004
            sourceMidPass = sourceMidPass * 0.91 + white2 * 0.09
            phase += 0.052 / sampleRate
            if phase >= 1 { phase -= 1 }
            phase2 += 0.013 / sampleRate
            if phase2 >= 1 { phase2 -= 1 }
            let gustWave = 0.62 * sin(phase * .pi * 2) + 0.38 * sin(phase2 * .pi * 2 + 1.2)
            let gust = 0.20 + 0.80 * pow(max(0, (gustWave + 1) * 0.5), 1.55)
            phase3 += (390 + 95 * sin(phase2 * .pi * 2)) / sampleRate
            if phase3 >= 1 { phase3 -= 1 }
            let movingAir = (sourceMidPass - sourceLowPass) * 0.66 + sourceLowPass * 2.7
            let whistle = max(0, gust - 0.62) * sin(phase3 * .pi * 2) * 0.055
            return movingAir * gust + whistle
        case .summerNight:
            sourceLowPass = sourceLowPass * 0.997 + white * 0.003
            sourceMidPass = sourceMidPass * 0.84 + white2 * 0.16
            if randomState & 0x7FFF == 0 {
                eventEnvelope = 1
                phase = 0
            }
            phase += 4_100 / sampleRate
            if phase >= 1 { phase -= 1 }
            eventEnvelope *= 0.99970
            let foliage = (sourceMidPass - sourceLowPass) * 0.12 + sourceLowPass * 0.45
            let insect = sin(phase * .pi * 2) * eventEnvelope * 0.17
            return foliage + insect
        case .forestStream:
            sourceLowPass = sourceLowPass * 0.993 + white * 0.007
            sourceMidPass = sourceMidPass * 0.80 + white2 * 0.20
            phase += 0.21 / sampleRate
            if phase >= 1 { phase -= 1 }
            let current = 0.78 + sin(phase * .pi * 2) * 0.16
            let waterBody = (sourceMidPass - sourceLowPass) * 0.44 + sourceLowPass * 1.42
            let bubbles = (white2 - sourceMidPass) * 0.08
            return waterBody * current + bubbles
        case .campfire:
            sourceLowPass = sourceLowPass * 0.985 + white * 0.015
            sourceMidPass = sourceMidPass * 0.76 + white2 * 0.24
            if randomState & 0x3FFF == 0 { eventEnvelope = 1 }
            eventEnvelope *= 0.987
            let emberBed = sourceLowPass * 0.92 + (sourceMidPass - sourceLowPass) * 0.16
            let crackle = white2 * eventEnvelope * 0.82
            return emberBed + crackle
        case .forestMorning:
            sourceLowPass = sourceLowPass * 0.996 + white * 0.004
            sourceMidPass = sourceMidPass * 0.88 + white2 * 0.12
            if randomState & 0xFFFF == 0 {
                eventEnvelope = 1
                phase = 0
                phase2 = 0
            }
            phase += (2_100 + 700 * sin(phase2 * .pi * 2)) / sampleRate
            if phase >= 1 { phase -= 1 }
            phase2 += 7.5 / sampleRate
            if phase2 >= 1 { phase2 -= 1 }
            eventEnvelope *= 0.99955
            let forestBed = sourceLowPass * 0.72 + (sourceMidPass - sourceLowPass) * 0.10
            let bird = sin(phase * .pi * 2) * eventEnvelope * 0.19
            return forestBed + bird
        case .fan:
            sourceLowPass = sourceLowPass * 0.955 + white * 0.045
            sourceMidPass = sourceMidPass * 0.78 + white2 * 0.22
            phase += 57.4 / sampleRate
            if phase >= 1 { phase -= 1 }
            phase2 += 0.31 / sampleRate
            if phase2 >= 1 { phase2 -= 1 }
            phase3 += 0.047 / sampleRate
            if phase3 >= 1 { phase3 -= 1 }
            let bladeWobble = 0.91 + 0.055 * sin(phase2 * .pi * 2) + 0.035 * sin(phase3 * .pi * 2)
            // Upper blade harmonics keep the fan recognizable on small
            // speakers that reproduce little of the 57 Hz fundamental.
            let hum = sin(phase * .pi * 2) * 0.055
                + sin(phase * .pi * 4) * 0.050
                + sin(phase * .pi * 6) * 0.032
                + sin(phase * .pi * 8) * 0.018
            let airflow = sourceLowPass * 0.57 + (sourceMidPass - sourceLowPass) * 0.22
            return (airflow + hum) * bladeWobble
        case .train:
            brown = (brown + white * 0.008) / 1.008
            sourceLowPass = sourceLowPass * 0.988 + white2 * 0.012
            phase += 1.65 / sampleRate
            if phase >= 1 {
                phase -= 1
                eventEnvelope = 1
                eventEnvelope2 = 1
                railSecondaryCountdown = max(Int(sampleRate * 0.115), 1)
            }
            if railSecondaryCountdown > 0 {
                railSecondaryCountdown -= 1
                if railSecondaryCountdown == 0 { railSecondaryEnvelope = 0.78 }
            }
            phase2 += 730 / sampleRate
            if phase2 >= 1 { phase2 -= 1 }
            phase3 += 42 / sampleRate
            if phase3 >= 1 { phase3 -= 1 }
            eventEnvelope *= 0.9965
            eventEnvelope2 *= 0.99955
            railSecondaryEnvelope *= 0.9962
            let carriage = brown * 1.24
                + sourceLowPass * 0.68
                + sin(phase3 * .pi * 2) * 0.020
                + sin(phase3 * .pi * 4) * 0.013
            let axleClicks = eventEnvelope + railSecondaryEnvelope
            let railJoint = white2 * axleClicks * 0.92
                + sin(phase2 * .pi * 2) * (eventEnvelope2 + railSecondaryEnvelope * 0.45) * 0.18
            return carriage + railJoint
        case .cabin:
            sourceLowPass = sourceLowPass * 0.992 + white * 0.008
            sourceMidPass = sourceMidPass * 0.90 + white2 * 0.10
            phase += 91.2 / sampleRate
            if phase >= 1 { phase -= 1 }
            phase2 += 94.1 / sampleRate
            if phase2 >= 1 { phase2 -= 1 }
            phase3 += 0.061 / sampleRate
            if phase3 >= 1 { phase3 -= 1 }
            let pressureDrift = 0.94 + 0.06 * sin(phase3 * .pi * 2)
            // Closely spaced engine tones create the slow beating heard in a
            // pressurized cabin; harmonics carry that identity on iPhone.
            let engine = sin(phase * .pi * 2) * 0.040
                + sin(phase2 * .pi * 2) * 0.034
                + sin(phase * .pi * 4) * 0.020
                + sin(phase2 * .pi * 4) * 0.017
            let ventilation = sourceLowPass * 2.18
                + (sourceMidPass - sourceLowPass) * 0.22
                + white2 * 0.026
            return (ventilation + engine) * pressureDrift
        case .airConditioner:
            sourceLowPass = sourceLowPass * 0.989 + white * 0.011
            sourceMidPass = sourceMidPass * 0.88 + white2 * 0.12
            phase += 59.7 / sampleRate
            if phase >= 1 { phase -= 1 }
            phase2 += 119.4 / sampleRate
            if phase2 >= 1 { phase2 -= 1 }
            phase3 += 0.038 / sampleRate
            if phase3 >= 1 { phase3 -= 1 }
            let compressorDrift = 0.94 + 0.06 * sin(phase3 * .pi * 2)
            let compressor = sin(phase * .pi * 2) * 0.038
                + sin(phase2 * .pi * 2) * 0.026
            let ductAir = sourceLowPass * 1.42
                + (sourceMidPass - sourceLowPass) * 0.18
            return (ductAir + compressor) * compressorDrift
        case .quietCafe:
            sourceLowPass = sourceLowPass * 0.996 + white * 0.004
            sourceMidPass = sourceMidPass * 0.86 + white2 * 0.14
            if randomState & 0x1FFFF == 0 {
                eventEnvelope = 1
                phase = 0
            }
            phase += 1_240 / sampleRate
            if phase >= 1 { phase -= 1 }
            eventEnvelope *= 0.994
            let roomTone = sourceLowPass * 0.76
            let distantMurmur = (sourceMidPass - sourceLowPass) * 0.24
            let cupTouch = sin(phase * .pi * 2) * eventEnvelope * 0.035
            return roomTone + distantMurmur + cupTouch
        case .warmLaundry:
            sourceLowPass = sourceLowPass * 0.987 + white * 0.013
            sourceMidPass = sourceMidPass * 0.84 + white2 * 0.16
            phase += 46.8 / sampleRate
            if phase >= 1 { phase -= 1 }
            phase2 += 0.72 / sampleRate
            if phase2 >= 1 { phase2 -= 1 }
            phase3 += 0.043 / sampleRate
            if phase3 >= 1 { phase3 -= 1 }
            let drumMotion = 0.86
                + 0.10 * sin(phase2 * .pi * 2)
                + 0.04 * sin(phase3 * .pi * 2)
            let motor = sin(phase * .pi * 2) * 0.034
                + sin(phase * .pi * 4) * 0.019
            let tumbling = sourceLowPass * 1.08
                + (sourceMidPass - sourceLowPass) * 0.20
            return (tumbling + motor) * drumMotion
        }
    }

    private mutating func nextWhite() -> Float {
        randomState ^= randomState << 13
        randomState ^= randomState >> 7
        randomState ^= randomState << 17
        let normalized = Float(randomState & 0x00FF_FFFF) / Float(0x00FF_FFFF)
        return normalized * 2 - 1
    }
}

enum AmbientLoopPolicy {
    static func supportsRandomStart(_ kind: AmbientKind) -> Bool {
        switch kind {
        case .rain, .wind, .summerNight, .forestStream, .campfire, .forestMorning,
             .airConditioner, .quietCafe, .warmLaundry:
            true
        case .thunder, .ocean, .fan, .train, .cabin:
            false
        }
    }

    static func crossfadeSeconds(for kind: AmbientKind) -> Double {
        switch kind {
        case .fan: 2.0
        case .train: 1.25
        case .cabin: 2.5
        case .airConditioner: 3.0
        case .quietCafe: 2.5
        case .warmLaundry: 3.0
        case .summerNight: 1.5
        case .forestStream: 1.0
        case .campfire: 2.5
        case .forestMorning: 1.5
        case .thunder: 2.0
        case .rain, .ocean, .wind: 0.55
        }
    }

    static func crossfadeFrames(
        for kind: AmbientKind,
        sampleRate: Double,
        frameCount: Int
    ) -> Int {
        min(max(Int(sampleRate * crossfadeSeconds(for: kind)), 1), max(frameCount / 4, 1))
    }

    static func overlapGains(progress: Float) -> (tail: Float, head: Float) {
        let clamped = max(0, min(progress, 1))
        return (cos(clamped * .pi / 2), sin(clamped * .pi / 2))
    }

    /// Starts each app playback session at a stable-but-different point in a
    /// long recording. Keeping clear of the overlap tail avoids beginning in
    /// the middle of a loop crossfade.
    static func startFrame(
        seed: UInt64,
        frameCount: Int,
        crossfadeFrames: Int
    ) -> Double {
        guard frameCount > 1 else { return 0 }
        let playableFrames = max(frameCount - max(0, crossfadeFrames), 1)
        return Double(seed % UInt64(playableFrames))
    }

    static func wrappedFrame(
        _ frame: Double,
        frameCount: Int,
        crossfadeFrames: Int
    ) -> Double {
        guard frameCount > 0 else { return 0 }
        var wrapped = Double(max(0, crossfadeFrames)) + frame - Double(frameCount)
        if wrapped >= Double(frameCount) {
            wrapped.formTruncatingRemainder(dividingBy: Double(frameCount))
        }
        return max(0, wrapped)
    }
}

private final class AmbientSample: @unchecked Sendable {
    let left: [Int16]
    let right: [Int16]
    let sampleRate: Double
    var frameCount: Int { min(left.count, right.count) }

    init(left: [Int16], right: [Int16], sampleRate: Double) {
        self.left = left
        self.right = right
        self.sampleRate = sampleRate
    }

    func value(channel: [Int16], at index: Int, next: Int, fraction: Float) -> Float {
        let first = Float(channel[index]) / 32_768
        let second = Float(channel[next]) / 32_768
        return first + (second - first) * fraction
    }
}

private final class AmbientSampleLibrary: @unchecked Sendable {
    private let lock = NSLock()
    /// AVAudioFile decoding is intentionally serialized. Rapid scene changes
    /// must not inflate memory by decoding several multi-minute recordings at
    /// the same time.
    private let decodeLock = NSLock()
    private var cache: [AmbientKind: AmbientSample] = [:]
    private var recency: [AmbientKind] = []
    private let capacity = 3
    private let decodeChunkFrames: AVAudioFrameCount = 65_536

    func sample(for kind: AmbientKind) -> AmbientSample? {
        lock.lock()
        if let cached = cache[kind] {
            touch(kind)
            lock.unlock()
            return cached
        }
        lock.unlock()

        decodeLock.lock()
        defer { decodeLock.unlock() }

        // Another request may have populated this entry while this caller was
        // waiting for the serialized decoder.
        lock.lock()
        if let cached = cache[kind] {
            touch(kind)
            lock.unlock()
            return cached
        }
        lock.unlock()

        guard let loaded = load(kind) else { return nil }
        lock.lock()
        cache[kind] = loaded
        touch(kind)
        while recency.count > capacity {
            cache.removeValue(forKey: recency.removeFirst())
        }
        lock.unlock()
        return loaded
    }

    func releaseUnused(keeping kinds: Set<AmbientKind>) {
        lock.lock()
        cache = cache.filter { kinds.contains($0.key) }
        recency.removeAll { !kinds.contains($0) }
        lock.unlock()
    }

    private func touch(_ kind: AmbientKind) {
        recency.removeAll { $0 == kind }
        recency.append(kind)
    }

    private func load(_ kind: AmbientKind) -> AmbientSample? {
        let url = Bundle.main.url(
            forResource: kind.audioAssetName,
            withExtension: "m4a",
            subdirectory: "AudioSamples"
        ) ?? Bundle.main.url(forResource: kind.audioAssetName, withExtension: "m4a")
        guard let url,
              let file = try? AVAudioFile(forReading: url),
              file.length > 1,
              file.length <= AVAudioFramePosition(UInt32.max),
              let buffer = AVAudioPCMBuffer(
                pcmFormat: file.processingFormat,
                frameCapacity: min(decodeChunkFrames, AVAudioFrameCount(file.length))
              ),
              buffer.format.commonFormat == .pcmFormatFloat32,
              !buffer.format.isInterleaved,
              buffer.format.channelCount > 0,
              buffer.format.sampleRate.isFinite,
              buffer.format.sampleRate > 0 else { return nil }

        // Keep only the compact Int16 playback representation resident. The
        // previous whole-file Float buffer used twice the memory of the final
        // stereo Int16 arrays and existed alongside them during conversion.
        var left: [Int16] = []
        var right: [Int16] = []
        left.reserveCapacity(Int(file.length))
        right.reserveCapacity(Int(file.length))
        while file.framePosition < file.length {
            if Task.isCancelled { return nil }
            let remaining = AVAudioFrameCount(file.length - file.framePosition)
            let requested = min(decodeChunkFrames, remaining)
            buffer.frameLength = 0
            do {
                try file.read(into: buffer, frameCount: requested)
            } catch {
                return nil
            }
            guard buffer.frameLength > 0, let channels = buffer.floatChannelData else { break }
            let frameCount = Int(buffer.frameLength)
            let rightChannel = buffer.format.channelCount > 1 ? channels[1] : channels[0]
            for frame in 0..<frameCount {
                left.append(sampleToInt16(channels[0][frame]))
                right.append(sampleToInt16(rightChannel[frame]))
            }
        }
        guard left.count > 1, left.count == right.count else { return nil }
        return AmbientSample(left: left, right: right, sampleRate: buffer.format.sampleRate)
    }

    private func sampleToInt16(_ value: Float) -> Int16 {
        guard value.isFinite else { return 0 }
        return Int16(max(Float(Int16.min), min(value * 32_767, Float(Int16.max))))
    }
}
