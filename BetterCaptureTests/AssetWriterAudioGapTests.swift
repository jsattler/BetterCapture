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

    /// The writer can stop accepting data at any point while a gap is filled. Appending anyway
    /// raises an exception, and samples left out must not pull the later ones earlier.
    @Test(arguments: 0...4)
    func samplesRefusedAfterAGapDoNotShiftTheTrack(acceptedBuffers: Int) throws {
        let assetWriter = try makeRecordingWriter()
        defer { assetWriter.cancel() }
        let input = FakeAudioInput(mediaType: .audio, outputSettings: nil)

        try deliver(0..<5, to: input, of: assetWriter)

        // The gap is filled with two seconds of silence and 5 ms more, so of the four buffers the
        // third is that rest and the fourth the first sample
        input.acceptedBuffers = acceptedBuffers
        try deliver(193..<194, to: input, of: assetWriter)

        input.acceptedBuffers = .max
        try deliver(194..<199, to: input, of: assetWriter)

        #expect(input.isContinuous)
        #expect(input.end == Self.shortSampleTime(199))
    }

    @Test func sampleRefusedAfterALateStartDoesNotShiftTheTrack() throws {
        let assetWriter = try makeRecordingWriter()
        defer { assetWriter.cancel() }
        let input = FakeAudioInput(mediaType: .audio, outputSettings: nil)

        let first = try makeSilentAudioSampleBuffer(at: Self.shortSampleTime(50), sampleRate: 96000)
        input.acceptedBuffers = 1
        assetWriter.padWithSilence(first, before: Self.shortSampleTime(50), into: input, label: "microphone")
        assetWriter.append(first, rebasedInto: input, label: "microphone")

        input.acceptedBuffers = .max
        try deliver(51..<56, to: input, of: assetWriter)

        #expect(input.isContinuous)
        #expect(input.end == Self.shortSampleTime(56))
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

    // MARK: - Helpers

    /// A writer whose session started at zero
    private func makeRecordingWriter() throws -> AssetWriter {
        let assetWriter = AssetWriter()
        try assetWriter.setup(url: makeOutputURL(), settings: makeStore(), videoSize: videoSize)
        try assetWriter.startWriting()
        assetWriter.appendVideoSample(try makeVideoSampleBuffer(at: .zero))
        return assetWriter
    }

    /// Samples of 1024 frames at 96 kHz, short enough that one left out is below the gap tolerance
    private func deliver(_ indices: Range<Int>, to input: AVAssetWriterInput, of assetWriter: AssetWriter) throws {
        for index in indices {
            let sample = try makeSilentAudioSampleBuffer(at: Self.shortSampleTime(index), sampleRate: 96000)
            assetWriter.append(sample, rebasedInto: input, label: "microphone")
        }
    }

    private static func shortSampleTime(_ index: Int) -> CMTime {
        CMTime(value: CMTimeValue(index * 1024), timescale: 96000)
    }
}

/// Stands in for the writer's input, which decides on its own when it accepts data
private final class FakeAudioInput: AVAssetWriterInput {

    var acceptedBuffers = Int.max
    private(set) var end = CMTime.zero
    /// Whether every buffer started where the one before it ended
    private(set) var isContinuous = true

    override var isReadyForMoreMediaData: Bool { acceptedBuffers > 0 }

    override func append(_ sampleBuffer: CMSampleBuffer) -> Bool {
        #expect(isReadyForMoreMediaData, "The real input raises an exception here")
        acceptedBuffers -= 1
        isContinuous = isContinuous && sampleBuffer.presentationTimeStamp == end
        end = sampleBuffer.presentationTimeStamp + sampleBuffer.duration
        return true
    }
}
