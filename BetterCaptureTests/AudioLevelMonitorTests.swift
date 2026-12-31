//
//  AudioLevelMonitorTests.swift
//  BetterCaptureTests
//

import Foundation
import Testing
@testable import BetterCapture

@MainActor
struct AudioLevelMonitorTests {

    /// A monitor with every source turned off, so no test opens a device
    private func makeMonitor() throws -> AudioLevelMonitor {
        let suiteName = "com.sattlerjoshua.BetterCaptureTests.\(UUID().uuidString)"
        let settings = SettingsStore(defaults: try #require(UserDefaults(suiteName: suiteName)))
        settings.captureSystemAudio = false
        settings.captureMicrophone = false
        return AudioLevelMonitor(settings: settings)
    }

    @Test func recordingViewersOnlySampleWhileRecording() async throws {
        let monitor = try makeMonitor()

        monitor.beginMonitoringRecordings()
        #expect(!monitor.isSampling)

        await monitor.recordingWillStart()
        #expect(monitor.isSampling)

        monitor.recordingDidStop()
        #expect(!monitor.isSampling)
    }

    @Test func recordingViewersCanComeAndGoWhileRecording() async throws {
        let monitor = try makeMonitor()
        await monitor.recordingWillStart()
        #expect(!monitor.isSampling)

        monitor.beginMonitoringRecordings()
        #expect(monitor.isSampling)

        monitor.endMonitoringRecordings()
        #expect(!monitor.isSampling)
    }

    @Test func otherViewersKeepSampling() async throws {
        let monitor = try makeMonitor()
        monitor.beginMonitoring()
        await monitor.recordingWillStart()
        monitor.beginMonitoringRecordings()

        monitor.endMonitoringRecordings()
        #expect(monitor.isSampling)

        monitor.recordingDidStop()
        #expect(monitor.isSampling)

        monitor.endMonitoring()
        #expect(!monitor.isSampling)
    }

    @Test func recordingViewersSeeTheMicrophone() async throws {
        let monitor = try makeMonitor()
        monitor.beginMonitoringRecordings()
        await monitor.recordingWillStart()

        for buffer in try SampleBufferFixtures.audioBuffers(duration: 1) {
            monitor.meter.ingest(buffer, from: .microphone)
        }

        // The monitor picks the levels up at its own pace
        for _ in 0..<100 where monitor.microphone == .none {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(monitor.microphone.voiceLevel > 0)
        #expect(monitor.voiceLevel > 0)
    }

    @Test func voiceLevelFallsSlowlyToZero() async throws {
        let monitor = try makeMonitor()
        monitor.beginMonitoringRecordings()
        await monitor.recordingWillStart()

        for buffer in try SampleBufferFixtures.audioBuffers(duration: 1) {
            monitor.meter.ingest(buffer, from: .microphone)
        }
        for _ in 0..<100 where monitor.voiceLevel == 0 {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(monitor.voiceLevel == 1)

        // Nothing comes in anymore: the spectrum counts as noise long before the level is down
        for _ in 0..<500 where monitor.microphone.voiceLevel > 0 {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(monitor.voiceLevel > 0)

        for _ in 0..<500 where monitor.voiceLevel > 0 {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(monitor.voiceLevel == 0)
    }
}
