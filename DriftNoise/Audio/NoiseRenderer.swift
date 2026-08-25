import AVFoundation
import Foundation

final class NoiseRenderer: @unchecked Sendable {
    private let lock = NSLock()
    private let sampleLibrary = AmbientSampleLibrary()
    private var runtimes: [RuntimeLayer] = []
    private var masterGain: Float = 0.78
    private var targetMasterGain: Float = 0.78
    private let sampleRate: Float = 48_000
    private(set) var renderAnomalyCount = 0

    func update(layers: [SoundLayer], masterGain: Double) {
        let requestedLayers = Array(layers.prefix(3))
        var samples: [AmbientKind: AmbientSample] = [:]
        for layer in requestedLayers {
            guard case .ambient(let kind) = layer.source,
                  samples[kind] == nil,
                  let sample = sampleLibrary.sample(for: kind) else { continue }
            samples[kind] = sample
        }

        lock.lock()
        defer { lock.unlock() }

        var previous: [UUID: RuntimeLayer] = [:]
        for runtime in runtimes {
            previous[runtime.id] = runtime
        }
        runtimes = requestedLayers.map { layer in
            let sample: AmbientSample?
            if case .ambient(let kind) = layer.source { sample = samples[kind] } else { sample = nil }
            var runtime = previous.removeValue(forKey: layer.id) ?? RuntimeLayer(layer: layer, ambientSample: sample)
            runtime.apply(layer, ambientSample: sample)
            return runtime
        }
        let safeMasterGain = masterGain.isFinite ? masterGain : 0.78
        targetMasterGain = Float(max(0, min(safeMasterGain, 1)))
    }

    func render(
        frameCount: AVAudioFrameCount,
        audioBufferList: UnsafeMutableAudioBufferListPointer,
        sampleRate: Double = 48_000
    ) {
        lock.lock()
        defer { lock.unlock() }

        guard audioBufferList.count > 0 else { return }
        let count = Int(frameCount)
        let left = audioBufferList[0].mData?.assumingMemoryBound(to: Float.self)
        let right = audioBufferList.count > 1
            ? audioBufferList[1].mData?.assumingMemoryBound(to: Float.self)
            : left
        guard let left, let right else { return }

        let normalization = runtimes.isEmpty ? 0 : 1 / sqrt(Float(runtimes.count))
        for frame in 0..<count {
            masterGain += (targetMasterGain - masterGain) * 0.00042
            var leftMix: Float = 0
            var rightMix: Float = 0

            for index in runtimes.indices {
                let pair = runtimes[index].nextStereoSample(sampleRate: Float(sampleRate))
                leftMix += pair.left
                rightMix += pair.right
            }

            let gain = masterGain * normalization
            left[frame] = softClip(leftMix * gain)
            right[frame] = softClip(rightMix * gain)
        }
    }

    private func softClip(_ value: Float) -> Float {
        guard value.isFinite else {
            renderAnomalyCount += 1
            return 0
        }
        let shaped = value / (1 + abs(value))
        return max(-0.891, min(shaped, 0.891))
    }
}

private struct StereoSample {
    let left: Float
    let right: Float
}

private struct RuntimeLayer {
    let id: UUID
    var source: SoundSource
    var gain: Float
    var tone: Float
    var warmth: Float
    var width: Float
    var targetGain: Float
    var targetTone: Float
    var targetWarmth: Float
    var targetWidth: Float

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
    private var sideDelay: Float = 0
    private var recordedLowPassLeft: Float = 0
    private var recordedLowPassRight: Float = 0
    private var ambientSample: AmbientSample?
    private var ambientFrame: Double = 0
    private var phase: Float = 0
    private var phase2: Float = 0
    private var phase3: Float = 0
    private var rainEnvelope: Float = 0
    private var eventEnvelope: Float = 0
    private var eventEnvelope2: Float = 0

    init(layer: SoundLayer, ambientSample: AmbientSample?) {
        id = layer.id
        source = layer.source
        gain = Float(layer.isMuted ? 0 : layer.volume)
        tone = Float(layer.tone)
        warmth = Float(layer.warmth)
        width = Float(layer.width)
        targetGain = gain
        targetTone = tone
        targetWarmth = warmth
        targetWidth = width
        self.ambientSample = ambientSample
        var uuid = layer.id.uuid
        randomState = withUnsafeBytes(of: &uuid) { bytes in
            bytes.reduce(UInt64(0xcbf29ce484222325)) { hash, byte in
                (hash ^ UInt64(byte)) &* 0x100000001b3
            }
        } ^ 0x9E3779B97F4A7C15
        if randomState == 0 { randomState = 0xA4093822299F31D0 }
        if source == .ambient(.thunder) { eventEnvelope = 0.92 }
    }

    mutating func apply(_ layer: SoundLayer, ambientSample: AmbientSample?) {
        let sourceChanged = source != layer.source
        source = layer.source
        targetGain = Float(layer.isMuted ? 0 : max(0, min(layer.volume, 1)))
        targetTone = Float(max(0, min(layer.tone, 1)))
        targetWarmth = Float(max(0, min(layer.warmth, 1)))
        targetWidth = Float(max(0, min(layer.width, 1)))
        if sourceChanged {
            self.ambientSample = ambientSample
            ambientFrame = 0
            recordedLowPassLeft = 0
            recordedLowPassRight = 0
            eventEnvelope = source == .ambient(.thunder) ? 0.92 : 0
            rainEnvelope = 0
            phase = 0
            phase2 = 0
            phase3 = 0
            sourceLowPass = 0
            sourceLowPass2 = 0
            sourceMidPass = 0
            eventEnvelope2 = 0
        } else if self.ambientSample == nil {
            self.ambientSample = ambientSample
        }
    }

    mutating func nextStereoSample(sampleRate: Float) -> StereoSample {
        // Roughly 50–100 ms smoothing at 48 kHz. Updating targets never jumps
        // the render output, which avoids clicks while sliders are moving.
        gain += (targetGain - gain) * 0.00042
        tone += (targetTone - tone) * 0.00024
        warmth += (targetWarmth - warmth) * 0.00024
        width += (targetWidth - width) * 0.00024

        if case .ambient(let kind) = source, let ambientSample {
            let recorded = nextRecordedSample(ambientSample, outputSampleRate: sampleRate)
            recordedLowPassLeft = recordedLowPassLeft * 0.985 + recorded.left * 0.015
            recordedLowPassRight = recordedLowPassRight * 0.985 + recorded.right * 0.015
            let shapedLeft = shapeRecorded(recorded.left, lowPass: recordedLowPassLeft)
            let shapedRight = shapeRecorded(recorded.right, lowPass: recordedLowPassRight)

            // Fan, train and aircraft interiors are all dominated by steady
            // low-frequency air and machinery in field recordings. Preserve
            // the recording as the bed, then add a quiet deterministic scene
            // signature so the three Places remain recognizable on phone
            // speakers and underneath a user-created mix.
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
        lowPass = lowPass * 0.985 + raw * 0.015
        let high = raw - lowPass
        let toneShaped = lowPass * (1.25 - tone * 0.55) + high * (0.42 + tone * 0.90)
        let warmShaped = toneShaped + lowPass * warmth * 0.38

        let delayed = sideDelay
        sideDelay = warmShaped
        let side = (warmShaped - delayed) * width * 0.32 * gain
        let center = warmShaped * gain
        return StereoSample(left: center + side, right: center - side)
    }

    private func shapeRecorded(_ raw: Float, lowPass: Float) -> Float {
        let high = raw - lowPass
        let toneShaped = lowPass * (1.18 - tone * 0.38) + high * (0.62 + tone * 0.62)
        return toneShaped + lowPass * warmth * 0.20
    }

    private func recordedPlaceBlend(for kind: AmbientKind) -> (recording: Float, signature: Float) {
        switch kind {
        case .fan: (0.80, 0.52)
        case .train: (0.74, 0.48)
        case .cabin: (0.82, 0.52)
        case .rain, .thunder, .ocean, .wind: (1, 0)
        }
    }

    private mutating func nextRecordedSample(
        _ sample: AmbientSample,
        outputSampleRate: Float
    ) -> StereoSample {
        let count = sample.frameCount
        guard count > 1 else { return StereoSample(left: 0, right: 0) }
        if !ambientFrame.isFinite { ambientFrame = 0 }

        let index = min(Int(ambientFrame), count - 1)
        let nextIndex = (index + 1) % count
        let fraction = Float(ambientFrame - Double(index))
        var left = sample.value(channel: sample.left, at: index, next: nextIndex, fraction: fraction)
        var right = sample.value(channel: sample.right, at: index, next: nextIndex, fraction: fraction)

        let crossfadeFrames = min(max(Int(sample.sampleRate * 0.55), 1), count / 4)
        if index >= count - crossfadeFrames {
            let headIndex = index - (count - crossfadeFrames)
            let headNext = min(headIndex + 1, crossfadeFrames - 1)
            let progress = Float(headIndex) / Float(max(crossfadeFrames - 1, 1))
            let headLeft = sample.value(channel: sample.left, at: headIndex, next: headNext, fraction: fraction)
            let headRight = sample.value(channel: sample.right, at: headIndex, next: headNext, fraction: fraction)
            left = left * (1 - progress) + headLeft * progress
            right = right * (1 - progress) + headRight * progress
        }

        ambientFrame += sample.sampleRate / Double(max(outputSampleRate, 1))
        if ambientFrame >= Double(count) { ambientFrame.formTruncatingRemainder(dividingBy: Double(count)) }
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
                + sin(phase * .pi * 4) * 0.038
                + sin(phase * .pi * 6) * 0.024
                + sin(phase * .pi * 8) * 0.012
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
            }
            phase2 += 730 / sampleRate
            if phase2 >= 1 { phase2 -= 1 }
            phase3 += 42 / sampleRate
            if phase3 >= 1 { phase3 -= 1 }
            eventEnvelope *= 0.9965
            eventEnvelope2 *= 0.99955
            let carriage = brown * 1.24
                + sourceLowPass * 0.68
                + sin(phase3 * .pi * 2) * 0.020
                + sin(phase3 * .pi * 4) * 0.013
            let railJoint = white2 * eventEnvelope * 0.38
                + sin(phase2 * .pi * 2) * eventEnvelope2 * 0.085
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
            let engine = sin(phase * .pi * 2) * 0.024
                + sin(phase2 * .pi * 2) * 0.020
                + sin(phase * .pi * 4) * 0.012
                + sin(phase2 * .pi * 4) * 0.010
            let ventilation = sourceLowPass * 2.05 + (sourceMidPass - sourceLowPass) * 0.16 + white2 * 0.018
            return (ventilation + engine) * pressureDrift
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
    private var cache: [AmbientKind: AmbientSample] = [:]

    func sample(for kind: AmbientKind) -> AmbientSample? {
        lock.lock()
        if let cached = cache[kind] {
            lock.unlock()
            return cached
        }
        lock.unlock()

        guard let loaded = load(kind) else { return nil }
        lock.lock()
        cache[kind] = loaded
        lock.unlock()
        return loaded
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
                frameCapacity: AVAudioFrameCount(file.length)
              ),
              (try? file.read(into: buffer)) != nil,
              let channels = buffer.floatChannelData,
              buffer.frameLength > 1,
              buffer.format.channelCount > 0,
              buffer.format.sampleRate.isFinite,
              buffer.format.sampleRate > 0 else { return nil }

        let frameCount = Int(buffer.frameLength)
        let channelCount = Int(buffer.format.channelCount)
        let left = (0..<frameCount).map { sampleToInt16(channels[0][$0]) }
        let rightChannel = channelCount > 1 ? channels[1] : channels[0]
        let right = (0..<frameCount).map { sampleToInt16(rightChannel[$0]) }
        return AmbientSample(left: left, right: right, sampleRate: buffer.format.sampleRate)
    }

    private func sampleToInt16(_ value: Float) -> Int16 {
        guard value.isFinite else { return 0 }
        return Int16(max(Float(Int16.min), min(value * 32_767, Float(Int16.max))))
    }
}
