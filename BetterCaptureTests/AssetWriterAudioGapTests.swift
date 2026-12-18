//
//  AssetWriterAudioGapTests.swift
//  BetterCaptureTests
//

import AVFoundation
import Testing
@testable import BetterCapture

/// Tests for keeping audio tracks continuous when a source stops delivering mid-recording,
/// for example because the microphone changed.
extension AssetWriterTests {

    /// The writer lays audio samples back to back, so a gap left unfilled would pull
    /// everything after it earlier than the video.
    @Test(arguments: BetterCapture.AudioCodec.allCases)
    func microphoneGapIsFilledWithSilence(codec: BetterCapture.AudioCodec) async throws {
        let settings = makeStore()
        settings.captureMicrophone = true
        settings.audioCodec = codec

        let assetWriter = AssetWriter()
        try assetWriter.setup(url: makeOutputURL(), settings: settings, videoSize: videoSize)
        try assetWriter.startWriting()

        for index in 0..<5 {
            let time = CMTime(value: CMTimeValue(index * 1024), timescale: 48000)
            assetWriter.appendMicrophoneSample(try makeSilentAudioSampleBuffer(at: time))
        }

        // The microphone comes back two seconds later
        for index in 0..<5 {
            let time = CMTime(value: CMTimeValue(96000 + index * 1024), timescale: 48000)
            assetWriter.appendMicrophoneSample(try makeSilentAudioSampleBuffer(at: time))
        }

        let result = try await assetWriter.finishWriting()
        defer { try? FileManager.default.removeItem(at: result.url) }

        let track = try #require(await AVURLAsset(url: result.url).loadTracks(withMediaType: .audio).first)
        let end = try await track.load(.timeRange).end
        #expect(end == CMTime(value: 96000 + 5 * 1024, timescale: 48000))
    }

    /// A microphone that disappears and never comes back still spans the whole recording.
    @Test func microphoneThatStopsIsPaddedToTheEndOfTheVideo() async throws {
        let settings = makeStore()
        settings.captureMicrophone = true
        settings.audioCodec = .pcm
        settings.frameRate = .fps30

        let assetWriter = AssetWriter()
        try assetWriter.setup(url: makeOutputURL(), settings: settings, videoSize: videoSize)
        try assetWriter.startWriting()

        assetWriter.appendVideoSample(try makeVideoSampleBuffer(at: .zero))
        for index in 0..<5 {
            let time = CMTime(value: CMTimeValue(index * 1024), timescale: 48000)
            assetWriter.appendMicrophoneSample(try makeSilentAudioSampleBuffer(at: time))
        }
        assetWriter.appendVideoSample(try makeVideoSampleBuffer(at: CMTime(value: 3, timescale: 1)))

        let result = try await assetWriter.finishWriting()
        defer { try? FileManager.default.removeItem(at: result.url) }

        let track = try #require(await AVURLAsset(url: result.url).loadTracks(withMediaType: .audio).first)
        let end = try await track.load(.timeRange).end
        #expect(end == CMTime(value: 91, timescale: 30))
    }

    /// A new input device can deliver a different format, such as AirPods' low sample
    /// rate mono microphone. The writer must keep going rather than fail the recording.
    @Test(arguments: BetterCapture.AudioCodec.allCases)
    func microphoneFormatChangeKeepsWriting(codec: BetterCapture.AudioCodec) async throws {
        let settings = makeStore()
        settings.captureMicrophone = true
        settings.audioCodec = codec

        let assetWriter = AssetWriter()
        try assetWriter.setup(url: makeOutputURL(), settings: settings, videoSize: videoSize)
        try assetWriter.startWriting()

        for index in 0..<5 {
            let time = CMTime(value: CMTimeValue(index * 1024), timescale: 24000)
            assetWriter.appendMicrophoneSample(
                try makeSilentAudioSampleBuffer(at: time, sampleRate: 24000, channels: 1))
        }

        // The built-in microphone takes over one second later
        for index in 0..<5 {
            let time = CMTime(value: CMTimeValue(48000 + index * 1024), timescale: 48000)
            assetWriter.appendMicrophoneSample(try makeSilentAudioSampleBuffer(at: time))
        }

        let result = try await assetWriter.finishWriting()
        defer { try? FileManager.default.removeItem(at: result.url) }

        // Resampling may hold back a few frames
        let track = try #require(await AVURLAsset(url: result.url).loadTracks(withMediaType: .audio).first)
        let end = try await track.load(.timeRange).end
        let expectedEnd = CMTime(value: 48000 + 5 * 1024, timescale: 48000)
        #expect(abs((end - expectedEnd).seconds) < 0.005)
    }
}
