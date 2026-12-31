import AVFoundation
import XCTest
@testable import DriftNoise

final class AudioReviewRegressionTests: XCTestCase {
    func testVisualizationOnlyReadsTheMixWhenEnabledAndNeverChangesAudio() {
        let layer = SoundLayer.calibrated(source: .noise(.pink))
        let reference = NoiseRenderer()
        let measured = NoiseRenderer()
        reference.update(layers: [layer], masterGain: 0.78)
        measured.update(layers: [layer], masterGain: 0.78)
        measured.setVisualizationEnabled(true)
        let expected = renderStereo(reference, frames: 24_000)
        let output = renderStereo(measured, frames: 24_000)
        XCTAssertTrue(expected.left == output.left && expected.right == output.right)
        XCTAssertEqual(reference.visualizationLevels, .zero)
        let levels = measured.visualizationLevels
        for band in 0..<3 {
            XCTAssertGreaterThan(levels[band], 0)
            XCTAssertLessThanOrEqual(levels[band], 1)
        }

        measured.setVisualizationEnabled(false)
        XCTAssertEqual(measured.visualizationLevels, .zero)
        _ = render(measured, frames: 512)
        measured.setVisualizationEnabled(true)
        XCTAssertEqual(measured.visualizationLevels, .zero)
        _ = render(measured, frames: 512)
        XCTAssertGreaterThan(measured.visualizationLevels.y, 0)
        measured.update(layers: [layer], masterGain: 0)
        _ = render(measured, frames: 48_000)
        XCTAssertEqual(measured.visualizationLevels, .zero)
    }

    func testVisualizationBandsRespondToNoiseColorAndMasterGain() {
        let id = UUID(uuidString: "00000000-0000-0000-0000-000000000031")!
        func levels(_ kind: NoiseKind, gain: Double) -> SIMD3<Float> {
            let renderer = NoiseRenderer()
            renderer.setVisualizationEnabled(true)
            renderer.update(layers: [.calibrated(id: id, source: .noise(kind))], masterGain: gain)
            _ = render(renderer, frames: 24_000)
            return renderer.visualizationLevels
        }
        let brown = levels(.brown, gain: 0.78)
        let blue = levels(.blue, gain: 0.78)
        XCTAssertGreaterThan(brown.x, brown.z)
        XCTAssertGreaterThan(blue.z, blue.x)
        XCTAssertGreaterThan(brown.x, levels(.brown, gain: 0.15).x)
    }

    func testSingleBufferPreservesBothChannelsInMonoAndInterleavedStereo() {
        let frames: AVAudioFrameCount = 4_096
        let layer = SoundLayer(source: .noise(.white), width: 1)
        let reference = NoiseRenderer()
        reference.update(layers: [layer], masterGain: 1)
        let stereo = renderStereo(reference, frames: frames)

        for channels: AVAudioChannelCount in [1, 2] {
            let format = AVAudioFormat(
                commonFormat: .pcmFormatFloat32, sampleRate: 48_000,
                channels: channels, interleaved: true
            )!
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
            buffer.frameLength = frames
            let renderer = NoiseRenderer()
            renderer.update(layers: [layer], masterGain: 1)
            renderer.render(
                frameCount: frames,
                audioBufferList: UnsafeMutableAudioBufferListPointer(buffer.mutableAudioBufferList)
            )
            let output = buffer.floatChannelData![0]
            var error: Float = 0
            for index in stereo.left.indices {
                if channels == 1 {
                    let average = (stereo.left[index] + stereo.right[index]) * 0.5
                    error = max(error, abs(output[index] - average))
                } else {
                    error = max(error, abs(output[2 * index] - stereo.left[index]))
                    error = max(error, abs(output[2 * index + 1] - stereo.right[index]))
                }
            }
            XCTAssertLessThan(error, 0.000_001, "Single buffer with \(channels) channels")
        }
    }

    func testRestartDiscardsReplacedAndNewlyMutedVoicesBeforeFirstFrame() {
        let renderer = NoiseRenderer()
        var first = SoundLayer(source: .noise(.white))
        var second = SoundLayer(source: .noise(.brown))
        renderer.update(layers: [first, second], masterGain: 1)
        _ = render(renderer, frames: 48_000)

        renderer.prepareForPlaybackStart()
        first.isMuted = true
        second.source = .noise(.green)
        second.isMuted = true
        renderer.update(layers: [first, second], masterGain: 1)
        let restart = renderStereo(renderer, frames: 512)
        XCTAssertTrue(restart.left.allSatisfy { $0 == 0 })
        XCTAssertTrue(restart.right.allSatisfy { $0 == 0 })
        XCTAssertEqual(renderer.runtimeCountForTesting, 2)
    }

    func testRestartFadesIntoCurrentVolumeWithoutRewindingTheSource() {
        let layer = SoundLayer(source: .noise(.pink))
        let renderer = NoiseRenderer()
        let uninterrupted = NoiseRenderer()
        renderer.update(layers: [layer], masterGain: 1)
        uninterrupted.update(layers: [layer], masterGain: 0.1)
        uninterrupted.prepareForPlaybackStart()
        _ = render(renderer, frames: 48_000)
        _ = render(uninterrupted, frames: 48_000)

        renderer.update(layers: [layer], masterGain: 0.1)
        renderer.prepareForPlaybackStart()
        let restarted = render(renderer, frames: 48_000)
        let reference = render(uninterrupted, frames: 48_000)
        XCTAssertLessThan(rms(restarted.prefix(128)), rms(reference.prefix(128)) * 0.05)
        XCTAssertTrue(restarted.suffix(4_096).elementsEqual(reference.suffix(4_096)))
    }

    func testCalibratedColorsStayBalancedAndMatchWeightedLoudness() {
        let id = UUID(uuidString: "00000000-0000-0000-0000-000000000031")!
        for kind in NoiseKind.allCases {
            let renderer = NoiseRenderer(ambientSessionSalt: 0)
            let layer = SoundLayer.calibrated(id: id, source: .noise(kind))
            renderer.update(layers: [layer], masterGain: 1)
            let audio = renderStereo(renderer, frames: 96_000)
            let left = audio.left.suffix(72_000)
            let right = audio.right.suffix(72_000)
            let balance = 20 * log10(rms(left) / rms(right))
            XCTAssertEqual(balance, 0, accuracy: 0.5, "\(kind) channel imbalance in dB")

            // Equal RMS would leave the brighter colors perceptually louder.
            let loudness = -0.691 + 10 * log10(weightedPower(left) + weightedPower(right))
            XCTAssertEqual(loudness, -15, accuracy: 1, "\(kind) stereo loudness")
        }
    }

    func testColorChangesKeepPowerThroughTheCrossfade() {
        let renderer = NoiseRenderer()
        var transitions = 0.0
        var stable = 0.0
        for (index, kind) in NoiseKind.allCases.enumerated() {
            // Studio can retain an ID while library selections replace it.
            let id = UUID(uuidString: "00000000-0000-0000-0000-00000000003\(max(1, index))")!
            let layer = SoundLayer.calibrated(id: id, source: .noise(kind))
            renderer.update(layers: [layer], masterGain: 1)
            let audio = renderStereo(renderer, frames: 24_000)
            if index > 0 {
                for channel in [audio.left, audio.right] {
                    transitions += weightedPower(channel[1_440..<3_840])
                    stable += weightedPower(channel.suffix(9_600))
                }
            }
        }
        XCTAssertEqual(10 * log10(transitions / stable), 0, accuracy: 1)
    }

    func testSynchronizedRecordingsShareMixHeadroom() {
        let renderer = NoiseRenderer(ambientSessionSalt: 0)
        let layers = (0..<3).map { _ in SoundLayer(source: .ambient(.thunder), volume: 1) }
        renderer.prepareAmbientSamples(for: layers)
        renderer.update(layers: layers, masterGain: 1)
        let stacked = render(renderer, frames: 144_000)

        let reference = NoiseRenderer(ambientSessionSalt: 0)
        reference.prepareAmbientSamples(for: layers)
        reference.update(layers: [layers[0]], masterGain: 1)
        let solo = render(reference, frames: 144_000)
        XCTAssertGreaterThan(rms(solo.suffix(96_000)), 0.02)
        XCTAssertEqual(rms(stacked.suffix(96_000)), rms(solo.suffix(96_000)), accuracy: 0.001)
    }

    func testNoiseWidthPreservesLevelAndFoldsDownToMono() {
        let id = UUID(uuidString: "00000000-0000-0000-0000-000000000031")!
        for kind in NoiseKind.allCases {
            var layer = SoundLayer.calibrated(id: id, source: .noise(kind))
            let renderer = NoiseRenderer(ambientSessionSalt: 0)
            layer.width = 0
            renderer.update(layers: [layer], masterGain: 1)
            let mono = renderStereo(renderer, frames: 96_000)
            XCTAssertTrue(mono.left == mono.right, "\(kind) should be mono at zero width")
            let reference = rms(mono.left.suffix(48_000))

            layer.width = 1
            renderer.update(layers: [layer], masterGain: 1)
            let wide = renderStereo(renderer, frames: 96_000)
            let left = wide.left.suffix(48_000)
            let right = wide.right.suffix(48_000)
            let side = zip(left, right).map { ($0 - $1) * 0.5 }
            XCTAssertGreaterThan(rms(side[...]), reference * 0.25, "\(kind) lacks stereo separation")
            for channel in [left, right] {
                let change = 20 * log10(rms(channel) / reference)
                XCTAssertEqual(change, 0, accuracy: 1, "\(kind) width changed level in dB")
            }
        }
    }

    func testSceneMastersDecodeAndFoldDownAtZeroWidth() {
        for kind in AmbientKind.allCases {
            let renderer = NoiseRenderer(ambientSessionSalt: 0)
            var layer = SoundLayer.calibrated(source: .ambient(kind))
            layer.width = 0
            renderer.prepareAmbientSamples(for: [layer])
            renderer.update(layers: [layer], masterGain: 1)
            XCTAssertEqual(renderer.retainedSampleCountForTesting, 1, "Missing master for \(kind)")
            let audio = renderStereo(renderer, frames: 48_000)
            XCTAssertTrue(audio.left == audio.right, "Zero width must sum to mono for \(kind)")
            XCTAssertGreaterThan(rms(audio.left.suffix(24_000)), 0.02, "Weak mono mix for \(kind)")
        }
    }

    func testLatestMuteSurvivesThousandsOfUpdatesWhileRenderingIsPaused() {
        let renderer = NoiseRenderer(ambientSessionSalt: 0)
        var layer = SoundLayer(source: .noise(.white), volume: 1)
        renderer.update(layers: [layer], masterGain: 1)
        XCTAssertGreaterThan(rms(render(renderer, frames: 48_000).suffix(24_000)), 0.01)

        for index in 0..<2_000 {
            layer.tone = Double(index % 100) / 100
            renderer.update(layers: [layer], masterGain: 1)
        }
        layer.isMuted = true
        renderer.update(layers: [layer], masterGain: 1)
        let appliedBeforeResume = renderer.appliedCommandCountForTesting
        let resumed = render(renderer, frames: 96_000)

        XCTAssertEqual(renderer.appliedCommandCountForTesting - appliedBeforeResume, 1)
        XCTAssertLessThan(rms(resumed.suffix(24_000)), 0.000_01)
        XCTAssertEqual(renderer.runtimeCountForTesting, 1)
    }

    func testLatestSceneReplacesUnheardSceneHistoryInOneCallback() {
        let renderer = NoiseRenderer(ambientSessionSalt: 0)
        for _ in 0..<1_000 {
            renderer.update(layers: [SoundLayer(source: .noise(.brown))], masterGain: 1)
        }
        renderer.update(layers: [SoundLayer(source: .noise(.white))], masterGain: 0)
        let output = render(renderer, frames: 96_000)

        XCTAssertEqual(renderer.appliedCommandCountForTesting, 1)
        XCTAssertEqual(renderer.runtimeCountForTesting, 1)
        XCTAssertLessThan(rms(output.suffix(24_000)), 0.000_01)
    }

    func testSupersededUnheardSampleIsReclaimedWithoutARenderCallback() {
        let renderer = NoiseRenderer(ambientSessionSalt: 0)
        let rain = SoundLayer(source: .ambient(.rain))
        renderer.prepareAmbientSamples(for: [rain])
        renderer.update(layers: [rain], masterGain: 1)
        XCTAssertEqual(renderer.retainedSampleCountForTesting, 1)

        renderer.update(layers: [SoundLayer(source: .noise(.white))], masterGain: 1)
        renderer.releaseUnusedAmbientSamples(keeping: [])
        renderer.reclaimUnusedAmbientSamples()

        XCTAssertEqual(renderer.retainedSampleCountForTesting, 0)
        XCTAssertEqual(renderer.appliedCommandCountForTesting, 0)
        XCTAssertGreaterThan(rms(render(renderer, frames: 48_000).suffix(24_000)), 0.01)
    }

    func testRenderedSampleStaysAliveUntilItsRetiringVoiceFinishes() {
        let renderer = NoiseRenderer(ambientSessionSalt: 0)
        let rain = SoundLayer(source: .ambient(.rain))
        renderer.prepareAmbientSamples(for: [rain])
        renderer.update(layers: [rain], masterGain: 1)
        _ = render(renderer, frames: 48_000)
        XCTAssertEqual(renderer.retainedSampleCountForTesting, 1)

        renderer.releaseUnusedAmbientSamples(keeping: [])
        renderer.update(layers: [SoundLayer(source: .noise(.white))], masterGain: 1)
        _ = render(renderer, frames: 256)
        renderer.reclaimUnusedAmbientSamples()
        XCTAssertEqual(renderer.retainedSampleCountForTesting, 1)

        _ = render(renderer, frames: 48_000)
        _ = render(renderer, frames: 1) // Remove the voice after its gain reaches silence.
        renderer.reclaimUnusedAmbientSamples()
        XCTAssertEqual(renderer.retainedSampleCountForTesting, 0)
        XCTAssertEqual(renderer.runtimeCountForTesting, 1)
        XCTAssertTrue(render(renderer, frames: 4_096).allSatisfy(\.isFinite))
    }

    @MainActor
    func testRepeatedPlayDoesNotRewriteSuccessfulStartHealth() {
        let domain = "DriftNoiseTests.AudioReview.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: domain)!
        defer { defaults.removePersistentDomain(forName: domain) }
        let audio = AudioEngineController(defaults: defaults)
        defer { audio.stop() }
        audio.setLayers([SoundLayer(source: .noise(.white))])
        audio.play()
        XCTAssertTrue(audio.isPlaying)
        let firstStart = audio.playbackHealth.lastSuccessfulStart
        XCTAssertNotNil(firstStart)

        for _ in 0..<10 { audio.play() }

        XCTAssertEqual(audio.playbackHealth.lastSuccessfulStart, firstStart)
        XCTAssertTrue(audio.isPlaying)
    }

    private func render(_ renderer: NoiseRenderer, frames: AVAudioFrameCount) -> [Float] {
        renderStereo(renderer, frames: frames).left
    }

    private func renderStereo(_ renderer: NoiseRenderer, frames: AVAudioFrameCount) -> (left: [Float], right: [Float]) {
        let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buffer.frameLength = frames
        renderer.render(
            frameCount: frames,
            audioBufferList: UnsafeMutableAudioBufferListPointer(buffer.mutableAudioBufferList)
        )
        let channels = buffer.floatChannelData!
        return (
            Array(UnsafeBufferPointer(start: channels[0], count: Int(frames))),
            Array(UnsafeBufferPointer(start: channels[1], count: Int(frames)))
        )
    }

    // ITU-R BS.1770, Annex 1, Tables 1–2. These 48 kHz K-weighting stages
    // measure continuous steady-state noise, so no silence gating is needed.
    private func weightedPower(_ samples: ArraySlice<Float>) -> Double {
        var shelf1 = 0.0, shelf2 = 0.0
        var highPass1 = 0.0, highPass2 = 0.0
        var power = 0.0
        for sample in samples {
            let input = Double(sample)
            let shelf = 1.53512485958697 * input + shelf1
            shelf1 = -2.69169618940638 * input + 1.69065929318241 * shelf + shelf2
            shelf2 = 1.19839281085285 * input - 0.73248077421585 * shelf
            let weighted = shelf + highPass1
            highPass1 = -2 * shelf + 1.99004745483398 * weighted + highPass2
            highPass2 = shelf - 0.99007225036621 * weighted
            power += weighted * weighted
        }
        return power / Double(samples.count)
    }

    private func rms(_ samples: ArraySlice<Float>) -> Double {
        sqrt(samples.reduce(0.0) { $0 + Double($1) * Double($1) } / Double(samples.count))
    }
}
