//
//  SpectrumAnalyzerTests.swift
//  BetterCaptureTests
//

import Foundation
import Testing
@testable import BetterCapture

struct SpectrumAnalyzerTests {

    /// A sine wave whose frequency falls exactly on the given FFT bin
    private func sine(bin: Int, amplitude: Float = 0.5) -> [Float] {
        let count = SpectrumAnalyzer.fftSize
        return (0..<count).map { index in
            amplitude * sin(2 * .pi * Float(bin) * Float(index) / Float(count))
        }
    }

    @Test func returnsOneLevelPerShownBin() throws {
        let spectrum = try SpectrumAnalyzer().analyze(sine(bin: 20))
        #expect(spectrum.levels.count == SpectrumAnalyzer.shownBins.count)
    }

    @Test func silenceIsEmpty() throws {
        let silence = [Float](repeating: 0, count: SpectrumAnalyzer.fftSize)
        let spectrum = try SpectrumAnalyzer().analyze(silence)
        #expect(spectrum.levels.allSatisfy { $0 == 0 })
    }

    @Test func sinePeaksAtItsFrequency() throws {
        let bin = 20
        let analyzer = try SpectrumAnalyzer()
        var spectrum = AudioSpectrum.none
        // Let the smoothing settle. Quiet, so neighboring bins don't all clamp to a full bar
        for _ in 0..<30 {
            spectrum = analyzer.analyze(sine(bin: bin, amplitude: 0.001))
        }

        let peakIndex = try #require(spectrum.levels.indices.max { spectrum.levels[$0] < spectrum.levels[$1] })
        #expect(SpectrumAnalyzer.shownBins.lowerBound + peakIndex == bin)
    }

    @Test func smoothingRisesGradually() throws {
        let analyzer = try SpectrumAnalyzer()
        let first = analyzer.analyze(sine(bin: 20, amplitude: 0.001))
        let second = analyzer.analyze(sine(bin: 20, amplitude: 0.001))
        let index = 20 - SpectrumAnalyzer.shownBins.lowerBound

        #expect(first.levels[index] > 0)
        #expect(second.levels[index] > first.levels[index])
    }
}
