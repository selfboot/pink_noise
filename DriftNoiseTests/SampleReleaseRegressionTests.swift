import AVFoundation
import XCTest
@testable import DriftNoise

final class SampleReleaseRegressionTests: XCTestCase {
    func testRecordingSwitchBridgesDecodeWithoutPlayingTheSyntheticFallback() {
        let renderer = NoiseRenderer()
        var preparation = AmbientSamplePreparation()
        let rain = SoundLayer(source: .ambient(.rain))
        let fan = SoundLayer(source: .ambient(.fan))
        let first = preparation.request([rain], on: renderer)
        XCTAssertTrue(preparation.playbackLayers.isEmpty)
        renderer.prepareAmbientSamples(kinds: first)
        preparation.finish(first, on: renderer)
        let next = preparation.request([fan], on: renderer, isPlaying: true)
        XCTAssertEqual(preparation.playbackLayers, [rain])
        renderer.prepareAmbientSamples(kinds: next)
        preparation.finish(next, on: renderer, isPlaying: true)
        XCTAssertEqual(preparation.playbackLayers, [fan])
    }

    func testPendingRecordingDoesNotBlockMutePauseOrOtherLayers() {
        let renderer = NoiseRenderer()
        var preparation = AmbientSamplePreparation()
        let pink = SoundLayer(source: .noise(.pink))
        var rain = SoundLayer(source: .ambient(.rain))
        let missing = preparation.request([pink, rain], on: renderer, isPlaying: true)
        XCTAssertEqual(preparation.playbackLayers, [pink])
        _ = preparation.request([rain], on: renderer, isPlaying: true)
        preparation.selectPlayback(on: renderer, isPlaying: false)
        XCTAssertTrue(preparation.playbackLayers.isEmpty)
        _ = preparation.request([pink], on: renderer, isPlaying: true)
        rain.isMuted = true
        _ = preparation.request([rain], on: renderer, isPlaying: true)
        XCTAssertTrue(preparation.playbackLayers.isEmpty)
        preparation.finish(missing, on: renderer, isPlaying: true)
        XCTAssertEqual(preparation.playbackLayers, [rain])
    }

    func testReturningBeforeDecodeCompletionPreservesInstalledRecording() {
        let renderer = NoiseRenderer()
        var preparation = AmbientSamplePreparation()
        let rain = SoundLayer(source: .ambient(.rain))
        let ocean = SoundLayer(source: .ambient(.ocean))

        // Drive the worker and its main-actor completion separately. This
        // reproduces the exact ordering without racing a timer or decoder.
        let first = preparation.request([rain], on: renderer)
        XCTAssertEqual(first, [.rain])
        renderer.prepareAmbientSamples(kinds: first)
        let second = preparation.request([ocean], on: renderer)
        XCTAssertEqual(second, [.ocean])
        preparation.finish(second, on: renderer)
        XCTAssertTrue(preparation.request([rain], on: renderer).isEmpty)
        preparation.finish(first, on: renderer)

        renderer.update(layers: [rain], masterGain: 1)
        XCTAssertEqual(renderer.retainedSampleCountForTesting, 1)
        XCTAssertTrue(preparation.request([rain], on: renderer).isEmpty)
        XCTAssertTrue(preparation.request([], on: renderer).isEmpty)
        renderer.update(layers: [], masterGain: 1)
        XCTAssertEqual(renderer.retainedSampleCountForTesting, 0)
    }

    func testFailedDecodeCanRetryWithoutRepeatingSuccessfulLoads() {
        let renderer = NoiseRenderer()
        var preparation = AmbientSamplePreparation()
        let mix = [SoundLayer(source: .ambient(.rain)), SoundLayer(source: .ambient(.ocean))]
        let first = preparation.request(mix, on: renderer)
        XCTAssertEqual(first, [.rain, .ocean])
        XCTAssertTrue(preparation.request(mix, on: renderer).isEmpty)
        // A partial decode installs only rain. Finishing the batch must not
        // mark ocean ready or keep it permanently in flight.
        renderer.prepareAmbientSamples(kinds: [.rain])
        preparation.finish(first, on: renderer)
        XCTAssertEqual(preparation.playbackLayers, mix, "Failed recordings still need their fallback")
        XCTAssertEqual(preparation.request(mix, on: renderer), [.ocean])
    }

    func testDeletingAndUndoingMutedLayerPreservesRecordingInBothChannels() {
        let muted = SoundLayer(source: .noise(.white), isMuted: true)
        let rain = SoundLayer(
            id: UUID(uuidString: "00000000-0000-0000-0000-000000000057")!,
            source: .ambient(.rain)
        )
        let reference = NoiseRenderer(ambientSessionSalt: 7)
        let edited = NoiseRenderer(ambientSessionSalt: 7)
        for renderer in [reference, edited] {
            renderer.prepareAmbientSamples(for: [rain])
            renderer.update(layers: [muted, rain], masterGain: 1)
            XCTAssertEqual(renderer.retainedSampleCountForTesting, 1)
        }
        let before = render(reference)
        XCTAssertTrue(before.contains { abs($0) > 0.001 })
        XCTAssertTrue(before == render(edited))

        edited.update(layers: [rain], masterGain: 1)
        XCTAssertTrue(render(reference) == render(edited), "Removing a muted layer changed the recording")
        edited.update(layers: [muted, rain], masterGain: 1)
        XCTAssertTrue(render(reference) == render(edited), "Undo restarted the recording")
    }

    func testUnavailableLayerCannotAttenuateAnotherSource() {
        let sound = SoundLayer(source: .noise(.white), volume: 1)
        let missing = SoundLayer(source: .unavailable("archived_source"), volume: 1)
        let solo = NoiseRenderer()
        let mixed = NoiseRenderer()
        solo.update(layers: [sound], masterGain: 1)
        mixed.update(layers: [sound, missing], masterGain: 1)
        let expected = render(solo)
        XCTAssertTrue(expected.contains { abs($0) > 0.001 })
        XCTAssertTrue(expected == render(mixed))
    }

    private func render(_ renderer: NoiseRenderer) -> [Float] {
        let frames: AVAudioFrameCount = 24_000
        let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buffer.frameLength = frames
        renderer.render(
            frameCount: frames,
            audioBufferList: UnsafeMutableAudioBufferListPointer(buffer.mutableAudioBufferList)
        )
        let channels = buffer.floatChannelData!
        return Array(UnsafeBufferPointer(start: channels[0], count: Int(frames)))
            + Array(UnsafeBufferPointer(start: channels[1], count: Int(frames)))
    }
}
