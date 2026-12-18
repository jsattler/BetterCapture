//
//  AudioLevelMeterPerformanceTests.swift
//  BetterCaptureTests
//

import XCTest
@testable import BetterCapture

/// Measures the sound indicator work done for every audio buffer on the capture queue.
/// Part of the Performance test plan, see docs/architecture/PERFORMANCE.md.
final class AudioLevelMeterPerformanceTests: XCTestCase {

    /// Ten seconds of 48 kHz stereo, the work the meter does per source during a recording
    func testIngestTenSecondsOfAudio() throws {
        let buffers = try SampleBufferFixtures.audioBuffers(duration: 10)
        let meter = AudioLevelMeter()

        measure(metrics: [XCTClockMetric(), XCTCPUMetric()]) {
            for buffer in buffers {
                meter.ingest(buffer, from: .systemAudio)
            }
            _ = meter.drain()
        }
    }
}
