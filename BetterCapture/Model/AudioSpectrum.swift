//
//  AudioSpectrum.swift
//  BetterCapture
//

import Foundation

/// The frequency spectrum of one audio source, drawn as the bars of a sound indicator.
nonisolated struct AudioSpectrum: Equatable {

    /// The magnitude shown as an empty bar, in dB
    static let minimumDecibels: Float = -90
    /// The magnitude shown as a full bar, in dB
    static let maximumDecibels: Float = -40
    /// The smallest level a bar shows while there is a spectrum, so silence still reads as live
    static let minimumBarLevel: Float = 0.05
    /// The level up to which sound counts as background noise in ``voiceLevel``, -60 dB
    static let noiseLevel: Float = 0.6
    /// The level from which on ``voiceLevel`` is at its maximum, -54 dB. A quiet voice far from
    /// the microphone still reaches it.
    static let fullVoiceLevel: Float = 0.72

    /// Levels in `0...1`, from low to high frequencies. Empty when nothing is coming in.
    private(set) var levels: [Float]

    /// No spectrum at all, shown as a dotted line
    static let none = AudioSpectrum(levels: [])

    init(levels: [Float]) {
        self.levels = levels.map { min(max($0, 0), 1) }
    }

    /// Maps a linear FFT magnitude to `0...1` between ``minimumDecibels`` and ``maximumDecibels``
    static func normalized(magnitude: Float) -> Float {
        guard magnitude > 0 else { return 0 }
        let decibels = 20 * log10(magnitude)
        return min(max((decibels - minimumDecibels) / (maximumDecibels - minimumDecibels), 0), 1)
    }

    /// How strongly a voice comes in, in `0...1`. Background noise counts as silence.
    var voiceLevel: Float {
        guard let loudest = levels.max() else { return 0 }
        return min(max((loudest - Self.noiseLevel) / (Self.fullVoiceLevel - Self.noiseLevel), 0), 1)
    }

    /// The spectrum faded towards silence, used while no new audio arrives.
    /// Becomes ``none`` once every level is close to zero.
    func decayed(by factor: Float) -> AudioSpectrum {
        let decayed = levels.map { $0 * factor }
        return decayed.allSatisfy { $0 < 0.01 } ? .none : AudioSpectrum(levels: decayed)
    }

    /// The levels of `count` bars, mirrored so the lowest frequencies sit in the center.
    ///
    /// Each bar covers a slice of the spectrum and shows its loudest level, so no peak is
    /// skipped when there are fewer bars than levels. An odd count drops the last bar,
    /// keeping both halves the same size.
    func mirroredBars(count: Int) -> [Float] {
        let halfCount = count / 2
        guard halfCount > 0, !levels.isEmpty else { return [] }

        let half = (0..<halfCount).map { index in
            let start = index * levels.count / halfCount
            let end = max(start + 1, (index + 1) * levels.count / halfCount)
            let loudest = levels[start..<end].max() ?? 0
            return max(Self.minimumBarLevel, loudest)
        }
        return half.reversed() + half
    }
}
