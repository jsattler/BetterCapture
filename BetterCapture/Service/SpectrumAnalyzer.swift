//
//  SpectrumAnalyzer.swift
//  BetterCapture
//

import Accelerate

/// Turns audio samples into a smoothed frequency spectrum, like the Web Audio `AnalyserNode`.
///
/// Keeps the smoothing state of one source, so each source needs its own analyzer.
nonisolated final class SpectrumAnalyzer {

    /// The number of samples analyzed at a time
    static let fftSize = 512

    /// How much of the previous spectrum carries over, smoothing out flicker
    static let smoothing: Float = 0.8

    /// The frequency bins shown: roughly 90 Hz to 4 kHz at 48 kHz, where most of a voice's energy is
    static let shownBins = 1..<43

    private let transform: vDSP.DiscreteFourierTransform<Float>
    private let window = vDSP.window(ofType: Float.self, usingSequence: .blackman, count: fftSize, isHalfWindow: false)
    private let imaginaryInput = [Float](repeating: 0, count: fftSize)
    private var smoothedMagnitudes = [Float](repeating: 0, count: fftSize / 2)

    init() throws {
        transform = try vDSP.DiscreteFourierTransform(
            count: Self.fftSize,
            direction: .forward,
            transformType: .complexComplex,
            ofType: Float.self
        )
    }

    /// Analyzes the most recent samples.
    /// - Parameter samples: Exactly ``fftSize`` mono samples in `-1...1`.
    /// - Returns: The levels of the ``shownBins``, from low to high frequencies.
    func analyze(_ samples: [Float]) -> AudioSpectrum {
        precondition(samples.count == Self.fftSize, "Expected \(Self.fftSize) samples")

        let windowed = vDSP.multiply(samples, window)
        var outputReal = [Float](repeating: 0, count: Self.fftSize)
        var outputImaginary = [Float](repeating: 0, count: Self.fftSize)
        transform.transform(
            inputReal: windowed,
            inputImaginary: imaginaryInput,
            outputReal: &outputReal,
            outputImaginary: &outputImaginary
        )

        for bin in smoothedMagnitudes.indices {
            let magnitude = hypot(outputReal[bin], outputImaginary[bin]) / Float(Self.fftSize)
            smoothedMagnitudes[bin] = Self.smoothing * smoothedMagnitudes[bin] + (1 - Self.smoothing) * magnitude
        }

        return AudioSpectrum(levels: Self.shownBins.map { AudioSpectrum.normalized(magnitude: smoothedMagnitudes[$0]) })
    }
}
