import Accelerate
import AVFoundation
import Foundation

/// The controller owns this state on its main actor. A worker can install a
/// recording before the actor sees its completion, including while the user
/// briefly visits another scene. Keep that install alive until completion.
struct AmbientSamplePreparation {
    private var requested: [SoundLayer] = []
    private var inFlight: Set<AmbientKind> = []
    private(set) var playbackLayers: [SoundLayer] = []

    mutating func request(
        _ layers: [SoundLayer], on renderer: NoiseRenderer, isPlaying: Bool = false
    ) -> Set<AmbientKind> {
        requested = layers
        let kinds = NoiseRenderer.ambientKinds(in: layers)
        let installed = renderer.installedAmbientKinds
        let missing = kinds.subtracting(installed).subtracting(inFlight)
        inFlight.formUnion(missing)
        selectPlayback(on: renderer, isPlaying: isPlaying)
        return missing
    }

    mutating func finish(_ kinds: Set<AmbientKind>, on renderer: NoiseRenderer, isPlaying: Bool = false) {
        inFlight.subtract(kinds)
        selectPlayback(on: renderer, isPlaying: isPlaying)
    }

    mutating func selectPlayback(on renderer: NoiseRenderer, isPlaying: Bool) {
        // Wait for the recording before starting a voice. A failed decode
        // leaves inFlight and can then use the procedural fallback.
        let ready = requested.filter { layer in
            guard case .ambient(let kind) = layer.source else { return true }
            return !inFlight.contains(kind)
        }
        // Bridge a single-source switch with the outgoing sound. Studio edits,
        // mute and pause must still take effect while decoding.
        let bridge = isPlaying && ready.isEmpty && requested.count == 1
            && requested[0].isAudible && playbackLayers.count == 1 && playbackLayers[0].isAudible
        if !bridge { playbackLayers = ready }
        renderer.releaseUnusedAmbientSamples(keeping: NoiseRenderer.ambientKinds(in: playbackLayers).union(inFlight))
    }
}

final class NoiseRenderer: @unchecked Sendable {
    private let commandQueue = DriftAudioCommandQueueCreate()!
    private let sampleLibrary = AmbientSampleLibrary()
    private let sampleInstallLock = NSLock()
    private var preparedSamples: [AmbientKind: AmbientSample] = [:]
    // All strong sample ownership stays off the render thread. Commands and
    // runtimes borrow pointers protected by the render acknowledgment below.
    private var registeredSamples: [UInt: AmbientSample] = [:]
    private var outstandingCommands: [UInt64: Set<UInt>] = [:]
    private var latestPublishedSamples: Set<UInt> = []
    private var nextGeneration: UInt64 = 0
    private var lastRenderState = DriftAudioRenderStateMake(0)
    private let reclamationQueue = DispatchQueue(label: "drift.audio.sample-reclamation", qos: .utility)
    private var reclamationScheduled = false
    private var lastReclamationEpoch: UInt64 = 0
    private var runtimes: [RuntimeLayer] = []
    private var scratchRuntimes: [RuntimeLayer] = []
    private var alignedPairs: [(Int, Int)] = []
    private var masterGain: Float = 0.78
    private var targetMasterGain: Float = 0.78
    private var mixNormalization: Float = 1
    private(set) var renderAnomalyCount = 0
    var runtimeCountForTesting: Int { runtimes.count }
    var renderEpoch: UInt64 { DriftAudioCommandQueueRenderEpoch(commandQueue) }
    private let ambientSessionSalt: UInt64
    private var consumedGeneration: UInt64 = 0
    private(set) var appliedCommandCountForTesting = 0

    var retainedSampleCountForTesting: Int {
        sampleInstallLock.lock()
        defer { sampleInstallLock.unlock() }
        return registeredSamples.count
    }

    fileprivate var installedAmbientKinds: Set<AmbientKind> {
        sampleInstallLock.lock()
        defer { sampleInstallLock.unlock() }
        return Set(preparedSamples.keys)
    }

    init(ambientSessionSalt: UInt64 = UInt64.random(in: 1...UInt64.max)) {
        self.ambientSessionSalt = ambientSessionSalt
        // Eight existing voices plus three replacements coexist briefly while
        // selecting the quietest retiring voices. Reserve that peak up front.
        let transitionCapacity = Int(DRIFT_AUDIO_MAX_RUNTIMES + DRIFT_AUDIO_MAX_LAYERS)
        runtimes.reserveCapacity(transitionCapacity)
        scratchRuntimes.reserveCapacity(transitionCapacity)
        let maxVoices = Int(DRIFT_AUDIO_MAX_RUNTIMES)
        alignedPairs.reserveCapacity(maxVoices * (maxVoices - 1) / 2)
    }

    deinit {
        DriftAudioCommandQueueDestroy(commandQueue)
    }

    var visualizationLevels: SIMD3<Float> {
        let levels = DriftAudioCommandQueueVisualizationLevels(commandQueue)
        return SIMD3(levels.low, levels.mid, levels.high)
    }

    func setVisualizationEnabled(_ enabled: Bool) {
        DriftAudioCommandQueueSetVisualizationEnabled(commandQueue, enabled)
    }

    func update(layers: [SoundLayer], masterGain: Double) {
        // Serialize the mailbox producer and its ownership registry. Rendering
        // never acquires this lock; decoding uses it only to install a sample.
        sampleInstallLock.lock()
        defer { sampleInstallLock.unlock() }
        reclaimAcknowledgedSamplesLocked()
        nextGeneration &+= 1
        let requestedLayers = Array(layers.prefix(3))
        let safeMasterGain = masterGain.isFinite ? masterGain : 0.78
        var command = DriftAudioRenderCommandMake(
            Float(max(0, min(safeMasterGain, 1)))
        )
        command.generation = nextGeneration
        latestPublishedSamples.removeAll(keepingCapacity: true)
        for (index, layer) in requestedLayers.enumerated() {
            // Only duplicate IDs need disambiguation. Removing an unrelated
            // layer must preserve the surviving voice's timeline and filters.
            let occurrence = requestedLayers.prefix(index).reduce(0) {
                $0 + ($1.id == layer.id ? 1 : 0)
            }
            let encoded = Self.encode(layer.source)
            let sample: AmbientSample?
            if case .ambient(let kind) = layer.source { sample = preparedSamples[kind] }
            else { sample = nil }
            let samplePointer: UInt = sample.map { sample in
                let pointer = UInt(bitPattern: Unmanaged.passUnretained(sample).toOpaque())
                registeredSamples[pointer] = sample
                latestPublishedSamples.insert(pointer)
                return pointer
            } ?? 0
            DriftAudioRenderCommandSetLayer(
                &command,
                UInt32(index),
                Self.identity(for: layer.id, occurrence: occurrence),
                encoded.type,
                encoded.value,
                samplePointer,
                Float(layer.isAudible ? min(layer.volume, 1) : 0),
                Float(max(0, min(layer.tone, 1))),
                Float(max(0, min(layer.warmth, 1))),
                Float(max(0, min(layer.width, 1)))
            )
        }
        outstandingCommands[nextGeneration] = latestPublishedSamples
        let superseded = DriftAudioCommandQueuePublish(commandQueue, &command)
        outstandingCommands.removeValue(forKey: superseded)
        reclaimAcknowledgedSamplesLocked()
        scheduleSampleReclamationLocked()
    }

    fileprivate static func ambientKinds(in layers: [SoundLayer]) -> Set<AmbientKind> {
        Set(layers.prefix(3).compactMap { layer -> AmbientKind? in
            guard case .ambient(let kind) = layer.source else { return nil }
            return kind
        })
    }

    func prepareAmbientSamples(for layers: [SoundLayer]) {
        prepareAmbientSamples(kinds: Self.ambientKinds(in: layers))
    }

    /// Decoding never runs in the render callback or on the UI actor. The
    /// subsequent command publication is the release/acquire hand-off that
    /// makes the installed immutable sample visible to the renderer.
    func prepareAmbientSamples(kinds: Set<AmbientKind>) {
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

    /// The ownership registry protects samples still referenced by a pending
    /// command or a fading runtime after their install/cache slots are removed.
    @discardableResult
    func releaseUnusedAmbientSamples(keeping kinds: Set<AmbientKind>) -> Set<AmbientKind> {
        sampleInstallLock.lock()
        preparedSamples = preparedSamples.filter { kinds.contains($0.key) }
        let installed = Set(preparedSamples.keys)
        reclaimAcknowledgedSamplesLocked()
        scheduleSampleReclamationLocked()
        sampleInstallLock.unlock()
        sampleLibrary.releaseUnused(keeping: kinds)
        return installed
    }

    /// Called when playback resumes as well as by deferred utility work. If the
    /// engine was paused, retirement stops polling until playback makes progress.
    func reclaimUnusedAmbientSamples() {
        sampleInstallLock.lock()
        reclaimAcknowledgedSamplesLocked()
        scheduleSampleReclamationLocked()
        sampleInstallLock.unlock()
    }

    private func reclaimAcknowledgedSamplesLocked() {
        _ = DriftAudioCommandQueueReadRenderState(commandQueue, &lastRenderState)
        var livePointers: Set<UInt> = []
        for index in 0..<lastRenderState.sampleCount {
            livePointers.insert(DriftAudioRenderStateGetSample(&lastRenderState, index))
        }
        outstandingCommands = outstandingCommands.filter { generation, _ in
            generation > lastRenderState.generation
        }
        for pointers in outstandingCommands.values { livePointers.formUnion(pointers) }
        registeredSamples = registeredSamples.filter { pointer, _ in
            latestPublishedSamples.contains(pointer) || livePointers.contains(pointer)
        }
    }

    private func scheduleSampleReclamationLocked() {
        guard !reclamationScheduled,
              registeredSamples.keys.contains(where: { !latestPublishedSamples.contains($0) }) else { return }
        reclamationScheduled = true
        reclamationQueue.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self else { return }
            self.sampleInstallLock.lock()
            self.reclamationScheduled = false
            self.reclaimAcknowledgedSamplesLocked()
            let epoch = self.renderEpoch
            if epoch != self.lastReclamationEpoch {
                self.lastReclamationEpoch = epoch
                self.scheduleSampleReclamationLocked()
            }
            self.sampleInstallLock.unlock()
        }
    }

    /// Call only before starting a stopped engine. The render thread keeps
    /// ownership of filter histories, sample positions, and gain envelopes.
    func prepareForPlaybackStart() {
        DriftAudioCommandQueueRequestFadeIn(commandQueue)
    }

    func render(
        frameCount: AVAudioFrameCount,
        audioBufferList: UnsafeMutableAudioBufferListPointer,
        sampleRate: Double = 48_000
    ) {
        let count = Int(frameCount)
        let bytes = count * MemoryLayout<Float>.stride
        guard count > 0, !audioBufferList.isEmpty,
              let left = audioBufferList[0].mData?.assumingMemoryBound(to: Float.self) else { return }
        let stride = Int(audioBufferList[0].mNumberChannels)
        guard (stride == 1 || stride == 2), audioBufferList[0].mDataByteSize >= bytes * stride else { return }
        let right: UnsafeMutablePointer<Float>?
        if audioBufferList.count == 2 {
            // The source node requests planar stereo regardless of route.
            guard stride == 1, audioBufferList[1].mNumberChannels == 1,
                  audioBufferList[1].mDataByteSize >= bytes,
                  let channel = audioBufferList[1].mData else { return }
            right = channel.assumingMemoryBound(to: Float.self)
        } else {
            guard audioBufferList.count == 1 else { return }
            right = stride == 2 ? left.advanced(by: 1) : nil
        }

        DriftAudioCommandQueueMarkRender(commandQueue)
        let fadeIn = DriftAudioCommandQueueTakeFadeIn(commandQueue)
        consumeLatestCommand()
        if fadeIn {
            // A paused edit may mute or replace an audible voice. Discard its
            // old tail and ramp only the latest mix from silence.
            runtimes.removeAll { $0.isRetiring }
            for index in runtimes.indices {
                runtimes[index].restartFade()
            }
            masterGain = targetMasterGain
            mixNormalization = 1
        } else {
            runtimes.removeAll { $0.canBeRemoved }
        }

        // Copies of the same recording at the same frame add coherently.
        // Find pairs once per buffer, outside the sample loop.
        alignedPairs.removeAll(keepingCapacity: true)
        for i in runtimes.indices where runtimes[i].ambientSamplePointer != 0 {
            for j in 0..<i where runtimes[i].isAligned(with: runtimes[j]) {
                alignedPairs.append((i, j))
            }
        }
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

            for (i, j) in alignedPairs {
                gainEnergy += 2 * runtimes[i].currentGain * runtimes[j].currentGain
            }
            let normalizationTarget: Float = gainEnergy > 1 ? 1 / sqrt(gainEnergy) : 1
            mixNormalization += (normalizationTarget - mixNormalization) * normalizationStep
            // Layer gains already ramp. Waiting another 120 ms here would
            // let stacked, in-phase transients overshoot on entry.
            if !alignedPairs.isEmpty { mixNormalization = min(mixNormalization, normalizationTarget) }
            let gain = masterGain * mixNormalization
            if let right {
                left[frame * stride] = safetyLimit(leftMix * gain)
                right[frame * stride] = safetyLimit(rightMix * gain)
            } else {
                left[frame] = safetyLimit((leftMix + rightMix) * 0.5 * gain)
            }
        }
        DriftAudioCommandQueueMeasureOutput(commandQueue, left, right, frameCount, UInt32(stride), rate)
        var state = DriftAudioRenderStateMake(consumedGeneration)
        for runtime in runtimes {
            DriftAudioRenderStateAddSample(&state, runtime.ambientSamplePointer)
        }
        DriftAudioCommandQueuePublishRenderState(commandQueue, &state)
    }

    private func consumeLatestCommand() {
        var command = DriftAudioRenderCommandMake(targetMasterGain)
        if DriftAudioCommandQueueDequeue(commandQueue, &command) {
            apply(command)
            consumedGeneration = command.generation
            appliedCommandCountForTesting += 1
        }
    }

    private func apply(_ command: DriftAudioRenderCommand) {
        var command = command
        targetMasterGain = max(0, min(command.masterGain, 1))
        scratchRuntimes.removeAll(keepingCapacity: true)
        var matchedMask: UInt64 = 0
        let switchingNoise = command.layerCount == 1 && runtimes.contains { $0.isPlayingNoise }

        for index in 0..<Int(min(command.layerCount, UInt32(DRIFT_AUDIO_MAX_LAYERS))) {
            let layer = DriftAudioRenderCommandGetLayer(&command, UInt32(index))
            let source = Self.decode(type: layer.sourceType, value: layer.sourceValue)
            let match = runtimes.indices.first { runtimeIndex in
                matchedMask & (1 << UInt64(runtimeIndex)) == 0
                    && runtimes[runtimeIndex].id == layer.identity
                    && !runtimes[runtimeIndex].isRetiring
            }
            if let match {
                matchedMask |= 1 << UInt64(match)
                var runtime = runtimes[match]
                if runtime.source == source,
                   runtime.hasCompatibleSample(layer.samplePointer) {
                    runtime.apply(layer)
                    scratchRuntimes.append(runtime)
                } else {
                    let replacingNoise = runtime.isPlayingNoise
                    runtime.retire()
                    scratchRuntimes.append(runtime)
                    scratchRuntimes.append(RuntimeLayer(
                        command: layer,
                        source: source,
                        samplePointer: layer.samplePointer,
                        ambientStartSeed: ambientStartSeed(for: layer.identity),
                        replacingNoise: replacingNoise
                    ))
                }
            } else {
                scratchRuntimes.append(RuntimeLayer(
                    command: layer,
                    source: source,
                    samplePointer: layer.samplePointer,
                    ambientStartSeed: ambientStartSeed(for: layer.identity),
                    replacingNoise: switchingNoise
                ))
            }
        }

        for index in runtimes.indices where matchedMask & (1 << UInt64(index)) == 0 {
            var runtime = runtimes[index]
            runtime.retire()
            scratchRuntimes.append(runtime)
        }
        while scratchRuntimes.count > Int(DRIFT_AUDIO_MAX_RUNTIMES) {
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
        scratchRuntimes.removeAll(keepingCapacity: true)
    }

    private func ambientStartSeed(for identity: UInt64) -> UInt64 {
        ambientSessionSalt == 0 ? 0 : identity ^ ambientSessionSalt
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

    private static func identity(for id: UUID, occurrence: Int) -> UInt64 {
        var uuid = id.uuid
        let hash = withUnsafeBytes(of: &uuid) { bytes in
            bytes.reduce(UInt64(0xcbf29ce484222325)) { partial, byte in
                (partial ^ UInt64(byte)) &* 0x100000001b3
            }
        }
        return hash ^ (UInt64(occurrence) &* 0x9E3779B97F4A7C15)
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

/// Two independent streams run through identical filters at the graph's fixed
/// 48 kHz. Keeping both filters active even in mono avoids a cold filter when
/// the listener widens the sound. No delay lines or dynamic storage.
private struct NoiseColorFilter {
    private var b0 = Float.zero
    private var b1 = Float.zero
    private var b2 = Float.zero
    private var b3 = Float.zero
    private var b4 = Float.zero
    private var b5 = Float.zero
    private var b6 = Float.zero
    private var low = Float.zero
    private var high = Float.zero
    private var previous = Float.zero
    private var dc = Float.zero
    private var body = Float.zero
    private var bass = Float.zero

    mutating func process(
        _ white: Float, kind: NoiseKind, tone: Float, warmth: Float
    ) -> (bass: Float, upper: Float) {
        let raw = color(white, kind: kind)
        // A common 25 Hz DC blocker also keeps rumble out of brown noise.
        dc += (raw - dc) * 0.003267
        let input = raw - dc

        // Pivot the tone shelf higher on bright colors where a bass-only
        // adjustment would mostly sound like a change in volume.
        let airy = kind == .white || kind == .grey || kind == .blue
        body += (input - body) * (airy ? 0.32 : 0.052)
        let lowGain = 1 + (0.5 - tone) * 0.85 + warmth * 0.36
        let highGain = 1 + (tone - 0.5) * 0.85 - warmth * 0.10
        let shaped = body * lowGain + (input - body) * highGain

        // Power-complementary crossover at 95 Hz. Keep the lowest frequencies
        // centered and normalize the two independent upper bands together.
        let step = (shaped - bass) * 0.00618
        let monoBass = bass + step
        bass = monoBass + step
        return (monoBass, shaped - monoBass)
    }

    // Gains are calibrated on stereo output with each color’s default mix,
    // targeting roughly -15 LUFS with the master at unity.
    private mutating func color(_ white: Float, kind: NoiseKind) -> Float {
        switch kind {
        case .white:
            return white * 0.26
        case .pink:
            return pink(white) * 0.116
        case .brown:
            low += (white - low) * 0.0117
            return low * 4.05
        case .blue:
            // A first difference of pink gives +3 dB/octave. Differencing
            // white directly would give +6 and overemphasize the top octave.
            let input = pink(white)
            let difference = input - previous
            previous = input
            high += (difference - high) * 0.74
            return high * 0.21
        case .green:
            // A broad pink band emphasizing rustling, midrange textures.
            let input = pink(white)
            low += (input - low) * 0.05
            high += (input - high) * 0.22
            return (high - low) * 0.31
        case .grey:
            // Gentle bass lift and an airy upper shelf around a recessed
            // midrange approximate a relaxed equal-loudness profile.
            low += (white - low) * 0.021
            high += (white - high) * 0.48
            return white * 0.103 + low + (white - high) * 0.215
        }
    }

    private mutating func pink(_ white: Float) -> Float {
        b0 = 0.99886 * b0 + white * 0.0555179
        b1 = 0.99332 * b1 + white * 0.0750759
        b2 = 0.96900 * b2 + white * 0.1538520
        b3 = 0.86650 * b3 + white * 0.3104856
        b4 = 0.55000 * b4 + white * 0.5329522
        b5 = -0.7616 * b5 - white * 0.0168980
        let pink = b0 + b1 + b2 + b3 + b4 + b5 + b6 + white * 0.5362
        b6 = white * 0.115926
        return pink
    }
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
    private var noiseMid = NoiseColorFilter()
    private var noiseSide = NoiseColorFilter()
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
    private(set) var ambientSamplePointer: UInt = 0
    private var ambientFrame: Double = 0
    private var powerFade = false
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
        samplePointer: UInt,
        ambientStartSeed: UInt64,
        replacingNoise: Bool
    ) {
        id = command.identity
        self.source = source
        gain = 0
        if case .noise = source { powerFade = replacingNoise }
        tone = command.tone
        warmth = command.warmth
        width = command.width
        targetGain = command.gain
        targetTone = command.tone
        targetWarmth = command.warmth
        targetWidth = command.width
        ambientSamplePointer = samplePointer
        randomState = command.identity ^ 0x9E3779B97F4A7C15
        if randomState == 0 { randomState = 0xA4093822299F31D0 }
        if let ambientSample = borrowedSample(),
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
    var isPlayingNoise: Bool {
        if case .noise = source { return !isRetiring && gain > 0 }
        return false
    }

    func isAligned(with other: RuntimeLayer) -> Bool {
        ambientSamplePointer == other.ambientSamplePointer && ambientFrame == other.ambientFrame
    }

    mutating func restartFade() {
        gain = 0
        powerFade = false
    }

    func hasCompatibleSample(_ samplePointer: UInt) -> Bool {
        (ambientSamplePointer == 0) == (samplePointer == 0)
    }

    mutating func apply(_ command: DriftAudioLayerCommand) {
        if command.gain != targetGain { powerFade = false }
        targetGain = command.gain
        targetTone = command.tone
        targetWarmth = command.warmth
        targetWidth = command.width
    }

    private func borrowedSample() -> AmbientSample? {
        guard let pointer = UnsafeRawPointer(bitPattern: ambientSamplePointer) else { return nil }
        return Unmanaged<AmbientSample>.fromOpaque(pointer).takeUnretainedValue()
    }

    mutating func retire() {
        isRetiring = true
        powerFade = false
        targetGain = 0
    }

    mutating func nextStereoSample(sampleRate: Float) -> StereoSample {
        // Time constants stay stable even if a route renders at a non-canonical
        // rate. Layer topology changes use a slightly longer, click-free fade.
        let safeRate = max(sampleRate, 8_000)
        let gainStep = 1 - exp(-1 / (0.075 * safeRate))
        let shapeStep = 1 - exp(-1 / (0.095 * safeRate))
        if powerFade {
            // The retiring voice retains (1 - gainStep)² of its power per
            // sample. Bring the independent noise up by the complement.
            let power = gain * gain
            gain = sqrt(power + (targetGain * targetGain - power) * gainStep * (2 - gainStep))
            if gain >= targetGain * 0.999 { powerFade = false }
        } else {
            gain += (targetGain - gain) * gainStep
        }
        tone += (targetTone - tone) * shapeStep
        warmth += (targetWarmth - warmth) * shapeStep
        width += (targetWidth - width) * shapeStep

        if case .ambient(let kind) = source, let ambientSample = borrowedSample() {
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

            // The long field + Sound mix is mastered offline. These trims
            // account for the default controls and the spectrum after EQ.
            // A quiet motor or wheel rhythm reinforces small-speaker cues.
            let blend = sceneBlend(for: kind)
            let signature = blend.signature > 0
                ? nextAmbient(kind, sampleRate: sampleRate) * blend.signature
                : 0
            // The passing wheelsets gently modulate the carriage bed.
            // Use the existing rail clock so the motion follows the joints.
            let motion: Float = kind == .train ? 1 + 0.075 * cos(2 * .pi * (phase - 0.095)) : 1
            let recordedLeft = shapedLeft * blend.recording * motion
            let recordedRight = shapedRight * blend.recording * motion
            let middle = (recordedLeft + recordedRight) * 0.5 + signature
            let nativeSide = (recordedLeft - recordedRight) * width * 0.5
            return StereoSample(left: (middle + nativeSide) * gain, right: (middle - nativeSide) * gain)
        }

        if case .noise(let kind) = source {
            let midNoise = nextWhite()
            let sideNoise = nextWhite()
            let mid = noiseMid.process(midNoise, kind: kind, tone: tone, warmth: warmth)
            let side = noiseSide.process(sideNoise, kind: kind, tone: tone, warmth: warmth)
            let normalization = 1 / sqrt(1 + width * width)
            let center = mid.bass + mid.upper * normalization
            let stereo = side.upper * width * normalization
            return StereoSample(left: (center + stereo) * gain, right: (center - stereo) * gain)
        }

        guard case .ambient(let kind) = source else { return StereoSample(left: 0, right: 0) }
        let raw = nextAmbient(kind, sampleRate: sampleRate)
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
            return low * (1.05 + warmth * 0.18)
                + middle * (0.85 + tone * 0.30)
                + high * (0.31 + tone * 0.22)
        case .train:
            return low * (0.94 + warmth * 0.16)
                + middle * (0.92 + tone * 0.34)
                + high * (0.46 + tone * 0.42)
        case .cabin:
            return low * (1.02 + warmth * 0.16)
                + middle * (0.60 + tone * 0.24)
                + high * (0.70 + tone * 0.48)
        case .airConditioner:
            return low * (1.04 + warmth * 0.20)
                + middle * (0.80 + tone * 0.24)
                + high * (0.28 + tone * 0.18)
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
        case .thunder:
            return low * (0.96 + warmth * 0.20)
                + middle * (0.86 + tone * 0.34)
                + high * (0.42 + tone * 0.38)
        case .forestStream:
            return low * (1.14 + warmth * 0.24)
                + middle * (0.78 + tone * 0.36)
                + high * (0.42 + tone * 0.46)
        case .rain, .ocean, .wind:
            let upper = middle + high
            let toneShaped = low * (1.18 - tone * 0.38) + upper * (0.62 + tone * 0.62)
            return toneShaped + low * warmth * 0.20
        }
    }

    private func sceneBlend(for kind: AmbientKind) -> (recording: Float, signature: Float) {
        switch kind {
        case .rain: (2.10, 0)
        case .thunder: (1.43, 0)
        case .ocean: (1.98, 0)
        case .wind: (2.52, 0)
        case .summerNight: (2.88, 0)
        case .forestStream: (2.74, 0)
        case .campfire: (1.61, 0)
        case .forestMorning: (2.73, 0)
        case .fan: (1.66, 0.10)
        case .train: (1.94, 0.10)
        case .cabin: (1.95, 0.24)
        case .airConditioner: (1.68, 0.07)
        case .quietCafe: (2.40, 0)
        case .warmLaundry: (2.12, 0.07)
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
            phase2 += 0.071 / sampleRate
            if phase2 >= 1 { phase2 -= 1 }
            phase3 += 42 / sampleRate
            if phase3 >= 1 { phase3 -= 1 }
            eventEnvelope *= 0.99925
            eventEnvelope2 *= 0.99965
            railSecondaryEnvelope *= 0.9992
            let carriage = brown * 1.24
                + sourceLowPass * 0.68
                + sin(phase3 * .pi * 2) * 0.020
                + sin(phase3 * .pi * 4) * 0.013
            // A carriage muffles the wheel impacts. Filter the paired pulses
            // before adding them to the bed so they don't tick like a clock.
            let axle = eventEnvelope + railSecondaryEnvelope
            let weight = 0.82 + 0.18 * sin(phase2 * .pi * 2)
            sourceMidPass += (white2 * axle - sourceMidPass) * 0.105
            sourceLowPass2 += (sourceMidPass - sourceLowPass2) * 0.085
            let railJoint = (sourceLowPass2 * 2.6 + sourceLowPass * eventEnvelope2 * 1.1) * weight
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
        // At two seconds the motor hum cancels in the left channel.
        case .fan: 1.165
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

        // Vectorize conversion on the decode queue. A four-minute scene
        // otherwise takes 23 million scalar appends before playback.
        var scaled = [Float](repeating: 0, count: Int(decodeChunkFrames))
        var compact = [Int16](repeating: 0, count: Int(decodeChunkFrames))
        var scale: Float = 32_767
        func append(_ channel: UnsafePointer<Float>, count: Int, to samples: inout [Int16]) {
            vDSP_vsmul(channel, 1, &scale, &scaled, 1, vDSP_Length(count))
            vDSP_vfix16(scaled, 1, &compact, 1, vDSP_Length(count))
            samples.append(contentsOf: compact.prefix(count))
        }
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
            append(channels[0], count: frameCount, to: &left)
            append(rightChannel, count: frameCount, to: &right)
        }
        guard left.count > 1, left.count == right.count else { return nil }
        return AmbientSample(left: left, right: right, sampleRate: buffer.format.sampleRate)
    }
}
