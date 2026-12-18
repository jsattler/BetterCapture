//
//  AssetWriterPerformanceTests.swift
//  BetterCaptureTests
//

import AVFoundation
import XCTest
@testable import BetterCapture

/// Measures the writer path every captured buffer goes through. Part of the
/// Performance test plan, see docs/architecture/PERFORMANCE.md.
@MainActor
final class AssetWriterPerformanceTests: XCTestCase {

    /// Ten seconds of 1080p60 HEVC with system audio and microphone, fed as fast as
    /// the writer takes it. The frames are identical, so the hardware encoder has
    /// little to do and the numbers are dominated by BetterCapture's own work.
    func testRecordingTenSeconds1080p60WithAudio() throws {
        let videoFrames = try SampleBufferFixtures.videoFrames(count: 600, frameRate: 60, size: CGSize(width: 1920, height: 1080))
        let audioBuffers = try SampleBufferFixtures.audioBuffers(duration: 10)

        let settings = SettingsStore(defaults: try XCTUnwrap(UserDefaults(suiteName: "AssetWriterPerformanceTests.\(UUID())")))
        settings.videoCodec = .hevc
        settings.containerFormat = .mov
        settings.frameRate = .fps60
        settings.captureSystemAudio = true
        settings.captureMicrophone = true

        measure(metrics: [XCTClockMetric(), XCTCPUMetric(), XCTMemoryMetric()]) {
            record(videoFrames: videoFrames, audioBuffers: audioBuffers, settings: settings)
        }
    }

    private func record(videoFrames: [CMSampleBuffer], audioBuffers: [CMSampleBuffer], settings: SettingsStore) {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).mov")
        defer { try? FileManager.default.removeItem(at: url) }

        let writer = AssetWriter()
        do {
            try writer.setup(url: url, settings: settings, videoSize: CGSize(width: 1920, height: 1080))
            try writer.startWriting()
        } catch {
            XCTFail("Writer setup failed: \(error)")
            return
        }

        // Interleave audio and video by presentation time, as the capture queues would
        var audioIndex = 0
        for frame in videoFrames {
            let frameTime = frame.presentationTimeStamp
            while audioIndex < audioBuffers.count, audioBuffers[audioIndex].presentationTimeStamp <= frameTime {
                writer.appendAudioSample(audioBuffers[audioIndex])
                writer.appendMicrophoneSample(audioBuffers[audioIndex])
                audioIndex += 1
            }
            writer.appendVideoSample(frame)
        }

        let finished = expectation(description: "Writer finished")
        Task {
            do {
                _ = try await writer.finishWriting()
            } catch {
                XCTFail("Finishing failed: \(error)")
            }
            finished.fulfill()
        }
        wait(for: [finished], timeout: 60)
    }
}
