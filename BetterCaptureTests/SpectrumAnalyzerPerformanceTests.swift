//
//  SpectrumAnalyzerPerformanceTests.swift
//  BetterCaptureTests
//

import XCTest
@testable import BetterCapture

/// Measures the FFT behind the sound indicators on its own. Part of the Performance
/// test plan, see docs/architecture/PERFORMANCE.md.
final class SpectrumAnalyzerPerformanceTests: XCTestCase {

    /// As many analyses as ten seconds of 48 kHz audio in 1024-frame buffers produce
    func testAnalyzeTenSecondsOfBuffers() throws {
        let samples = (0..<SpectrumAnalyzer.fftSize).map { index in
            0.5 * sin(2 * .pi * 20 * Float(index) / Float(SpectrumAnalyzer.fftSize))
        }
        let analyzer = try SpectrumAnalyzer()

        measure(metrics: [XCTClockMetric(), XCTCPUMetric()]) {
            for _ in 0..<468 {
                _ = analyzer.analyze(samples)
            }
        }
    }
}
