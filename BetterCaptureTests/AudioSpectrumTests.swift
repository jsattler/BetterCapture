//
//  AudioSpectrumTests.swift
//  BetterCaptureTests
//

import Foundation
import Testing
@testable import BetterCapture

struct AudioSpectrumTests {

    // MARK: - Normalization

    @Test func silenceNormalizesToZero() {
        #expect(AudioSpectrum.normalized(magnitude: 0) == 0)
    }

    @Test func magnitudesBelowTheRangeNormalizeToZero() {
        // -120 dB
        #expect(AudioSpectrum.normalized(magnitude: 1e-6) == 0)
    }

    @Test func magnitudesAboveTheRangeAreClamped() {
        #expect(AudioSpectrum.normalized(magnitude: 1) == 1)
    }

    @Test func midRangeNormalizesToHalf() {
        // -65 dB is halfway between -90 dB and -40 dB
        let magnitude = Float(pow(10, -65.0 / 20))
        #expect(abs(AudioSpectrum.normalized(magnitude: magnitude) - 0.5) < 0.0001)
    }

    @Test func levelsAreClamped() {
        #expect(AudioSpectrum(levels: [-1, 0.5, 2]).levels == [0, 0.5, 1])
    }

    // MARK: - Mirrored Bars

    @Test func barsMirrorLowFrequenciesToTheCenter() {
        let spectrum = AudioSpectrum(levels: [0.9, 0.6, 0.3])
        #expect(spectrum.mirroredBars(count: 6) == [0.3, 0.6, 0.9, 0.9, 0.6, 0.3])
    }

    @Test func barsShowTheLoudestLevelOfTheirSlice() {
        let spectrum = AudioSpectrum(levels: [0.1, 0.2, 0.4, 0.3])
        #expect(spectrum.mirroredBars(count: 4) == [0.4, 0.2, 0.2, 0.4])
    }

    @Test func moreBarsThanLevelsRepeatLevels() {
        let spectrum = AudioSpectrum(levels: [0.8, 0.4])
        #expect(spectrum.mirroredBars(count: 8) == [0.4, 0.4, 0.8, 0.8, 0.8, 0.8, 0.4, 0.4])
    }

    @Test func oddBarCountDropsTheLastBar() {
        let spectrum = AudioSpectrum(levels: [0.5])
        #expect(spectrum.mirroredBars(count: 5).count == 4)
    }

    @Test func quietBarsKeepAMinimumLevel() {
        let spectrum = AudioSpectrum(levels: [0, 0])
        #expect(spectrum.mirroredBars(count: 2) == [AudioSpectrum.minimumBarLevel, AudioSpectrum.minimumBarLevel])
    }

    @Test func noSpectrumHasNoBars() {
        #expect(AudioSpectrum.none.mirroredBars(count: 10).isEmpty)
        #expect(AudioSpectrum(levels: [0.5]).mirroredBars(count: 1).isEmpty)
    }

    // MARK: - Voice Level

    @Test func voiceLevelFollowsTheLoudestLevel() {
        #expect(AudioSpectrum(levels: [0.2, 1, 0.6]).voiceLevel == 1)
        #expect(AudioSpectrum(levels: [0.2, AudioSpectrum.fullVoiceLevel]).voiceLevel == 1)

        let halfway = (AudioSpectrum.noiseLevel + AudioSpectrum.fullVoiceLevel) / 2
        #expect(abs(AudioSpectrum(levels: [0.2, halfway, 0.6]).voiceLevel - 0.5) < 0.001)
    }

    @Test func backgroundNoiseHasNoVoiceLevel() {
        #expect(AudioSpectrum(levels: [0.3, AudioSpectrum.noiseLevel]).voiceLevel == 0)
        #expect(AudioSpectrum.none.voiceLevel == 0)
    }

    // MARK: - Decay

    @Test func decayScalesLevels() {
        #expect(AudioSpectrum(levels: [1, 0.5]).decayed(by: 0.5).levels == [0.5, 0.25])
    }

    @Test func decayEndsInNoSpectrum() {
        #expect(AudioSpectrum(levels: [0.01]).decayed(by: 0.5) == .none)
    }
}
