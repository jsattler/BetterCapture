//
//  AssetWriterMicrophoneMuteTests.swift
//  BetterCaptureTests
//

import AVFoundation
import Testing
@testable import BetterCapture

/// Records a tone with the microphone and checks which parts of it end up in the file, and where
extension AssetWriterTests {

    /// Whether the microphone keeps delivering samples while muted, or has been released
    @Test(arguments: [true, false])
    func mutedMicrophoneIsSilentAndStaysInSync(deliversWhileMuted: Bool) async throws {
        let url = try await recordMicrophoneTone(seconds: 4, deliversWhileMuted: deliversWhileMuted) { writer in
            [
                (1, { writer.muteMicrophone() }),
                (3, { writer.unmuteMicrophone(at: Self.time(3)) })
            ]
        }
        defer { try? FileManager.default.removeItem(at: url) }

        let samples = try await microphoneSamples(of: url)
        #expect(Self.isTone(samples, from: 0, to: 0.99))
        #expect(Self.isSilent(samples, from: 1.03, to: 3))
        #expect(Self.isTone(samples, from: 3.03, to: 3.9))
        try await expectEqualTrackLengths(of: url)
    }

    @Test func mutedMicrophoneStaysInSyncAcrossAPause() async throws {
        let url = try await recordMicrophoneTone(seconds: 6) { writer in
            [
                (1, { writer.muteMicrophone() }),
                (2, { writer.pause(at: Self.time(2)) }),
                (4, { writer.resume(at: Self.time(4)) }),
                (5, { writer.unmuteMicrophone(at: Self.time(5)) })
            ]
        }
        defer { try? FileManager.default.removeItem(at: url) }

        // The two paused seconds are gone, so what was captured at 5s is at 3s
        let samples = try await microphoneSamples(of: url)
        #expect(Self.isTone(samples, from: 0, to: 0.99))
        #expect(Self.isSilent(samples, from: 1.03, to: 3))
        #expect(Self.isTone(samples, from: 3.03, to: 3.9, capturedLaterBy: 2))
        try await expectEqualTrackLengths(of: url)
    }

    @Test func microphoneCanBeUnmutedWhilePaused() async throws {
        let url = try await recordMicrophoneTone(seconds: 6) { writer in
            [
                (1, { writer.muteMicrophone() }),
                (2, { writer.pause(at: Self.time(2)) }),
                (3, { writer.unmuteMicrophone(at: Self.time(3)) }),
                (4, { writer.resume(at: Self.time(4)) })
            ]
        }
        defer { try? FileManager.default.removeItem(at: url) }

        let samples = try await microphoneSamples(of: url)
        #expect(Self.isSilent(samples, from: 1.03, to: 2))
        #expect(Self.isTone(samples, from: 2.03, to: 3.9, capturedLaterBy: 2))
        try await expectEqualTrackLengths(of: url)
    }

    /// Samples captured while muted can still be on their way when the microphone is unmuted
    @Test func soundFromBeforeUnmutingIsDropped() async throws {
        let url = try await recordMicrophoneTone(seconds: 3) { writer in
            [
                (1, { writer.muteMicrophone() }),
                (2, { writer.unmuteMicrophone(at: Self.time(2.2)) })
            ]
        }
        defer { try? FileManager.default.removeItem(at: url) }

        let samples = try await microphoneSamples(of: url)
        #expect(Self.isSilent(samples, from: 1.03, to: 2.2))
        #expect(Self.isTone(samples, from: 2.23, to: 2.9))
    }

    @Test func microphoneMutedFromTheStartStillHasATrack() async throws {
        let url = try await recordMicrophoneTone(seconds: 2) { writer in
            [(0, { writer.muteMicrophone() })]
        }
        defer { try? FileManager.default.removeItem(at: url) }

        let samples = try await microphoneSamples(of: url)
        #expect(Self.isSilent(samples, from: 0, to: 1.9))
        try await expectEqualTrackLengths(of: url)
    }

    // MARK: - Recording

    private typealias TimedAction = (seconds: Double, run: () -> Void)

    private static func time(_ seconds: Double) -> CMTime {
        CMTime(seconds: seconds, preferredTimescale: 48000)
    }

    /// Records picture, system audio and a microphone tone in capture order
    /// - Parameter actions: What to do to the writer, and when
    private func recordMicrophoneTone(
        seconds: Double,
        deliversWhileMuted: Bool = true,
        actions: (AssetWriter) -> [TimedAction]
    ) async throws -> URL {
        let settings = makeStore()
        settings.captureSystemAudio = true
        settings.captureMicrophone = true
        settings.audioCodec = .pcm
        settings.frameRate = .fps30

        let writer = AssetWriter()
        try writer.setup(url: makeOutputURL(), settings: settings, videoSize: videoSize)
        try writer.startWriting()

        var pendingActions = actions(writer)
        var frame = 0

        for tone in try SampleBufferFixtures.audioBuffers(duration: seconds) {
            let time = CMSampleBufferGetPresentationTimeStamp(tone)
            while Double(frame) / 30 <= time.seconds {
                writer.appendVideoSample(
                    try makeVideoSampleBuffer(at: CMTime(value: CMTimeValue(frame), timescale: 30)))
                frame += 1
            }
            while let next = pendingActions.first, next.seconds <= time.seconds {
                next.run()
                pendingActions.removeFirst()
            }

            writer.fillMutedMicrophone(upTo: time)
            await waitUntilReady(writer.audioInput)
            writer.appendAudioSample(tone)
            if deliversWhileMuted || !writer.isMicrophoneMuted {
                await waitUntilReady(writer.microphoneInput)
                writer.appendMicrophoneSample(tone)
            }
        }

        return try await writer.finishWriting().url
    }

    /// The fixtures arrive faster than real time, so the writer can need a moment
    private func waitUntilReady(_ input: AVAssetWriterInput?) async {
        for _ in 0..<1000 where input?.isReadyForMoreMediaData == false {
            try? await Task.sleep(for: .milliseconds(1))
        }
    }

    // MARK: - Reading Back

    /// The left channel of the microphone track, which is the last audio track
    private func microphoneSamples(of url: URL) async throws -> [Float] {
        let asset = AVURLAsset(url: url)
        let track = try #require(await asset.loadTracks(withMediaType: .audio).last)
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false
        ])
        reader.add(output)
        #expect(reader.startReading())

        var samples: [Float] = []
        while let sampleBuffer = output.copyNextSampleBuffer() {
            let data = try #require(CMSampleBufferGetDataBuffer(sampleBuffer)).dataBytes()
            let interleaved = data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
            samples += stride(from: 0, to: interleaved.count, by: 2).map { interleaved[$0] }
        }
        return samples
    }

    private func expectEqualTrackLengths(of url: URL) async throws {
        let asset = AVURLAsset(url: url)
        let video = try #require(await asset.loadTracks(withMediaType: .video).first)
        let videoEnd = try await video.load(.timeRange).end
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        #expect(audioTracks.count == 2)
        for track in audioTracks {
            let end = try await track.load(.timeRange).end
            #expect(abs((end - videoEnd).seconds) < 0.001)
        }
    }

    private static func isSilent(_ samples: [Float], from start: Double, to end: Double) -> Bool {
        let range = Int(start * 48000)..<Int(end * 48000)
        guard range.upperBound <= samples.count else { return false }
        return samples[range].allSatisfy { $0 == 0 }
    }

    /// Whether the samples are exactly the part of the fixture's tone captured at that time
    private static func isTone(
        _ samples: [Float], from start: Double, to end: Double, capturedLaterBy offset: Double = 0
    ) -> Bool {
        let range = Int(start * 48000)..<Int(end * 48000)
        guard range.upperBound <= samples.count else { return false }
        let phaseIncrement = 2 * Float.pi * 440 / 48000
        return range.allSatisfy { index in
            abs(samples[index] - 0.5 * sin(phaseIncrement * Float(index + Int(offset * 48000)))) < 0.01
        }
    }
}
