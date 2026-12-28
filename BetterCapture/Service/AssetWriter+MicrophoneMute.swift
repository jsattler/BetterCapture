//
//  AssetWriter+MicrophoneMute.swift
//  BetterCapture
//

import AVFoundation
import CoreMedia
import os

extension AssetWriter {

    /// The format of the microphone track when it's muted before the first sample arrived.
    /// Later samples are converted to it, like after a change of the input device.
    private static let defaultMicrophoneFormat = AVAudioFormat(
        standardFormatWithSampleRate: 48000, channels: 2)?.formatDescription

    /// Keeps everything the microphone hears from now on out of the recording.
    ///
    /// The track goes on with silence, see ``fillMutedMicrophone(upTo:)``.
    func muteMicrophone() {
        lock.withLockUnchecked { isMicrophoneMuted = true }
    }

    /// Records the microphone again, from the given capture time on.
    func unmuteMicrophone(at time: CMTime = CMClockGetTime(CMClockGetHostTimeClock())) {
        fillMutedMicrophone(upTo: time)

        lock.withLockUnchecked {
            guard isMicrophoneMuted else { return }
            isMicrophoneMuted = false
            microphoneUnmutedAt = time

            // The next sample has to join the silence exactly, like after a pause
            if let microphoneInput {
                tracksAwaitingResume.insert(ObjectIdentifier(microphoneInput))
            }
        }
    }

    /// Writes silence to the muted microphone's track up to the given capture time.
    ///
    /// To be called regularly while muted. The writer interleaves its tracks, so one that falls
    /// behind by minutes would hold back the others, and would have to be caught up at once.
    func fillMutedMicrophone(upTo time: CMTime = CMClockGetTime(CMClockGetHostTimeClock())) {
        lock.withLockUnchecked {
            guard isMicrophoneMuted, hasStartedSession, assetWriter?.status == .writing,
                let microphoneInput,
                let presentationTime = adjustedPresentationTime(time)
            else { return }

            let track = ObjectIdentifier(microphoneInput)
            if audioTrackFormats[track] == nil {
                audioTrackFormats[track] = Self.defaultMicrophoneFormat
                audioTrackEnds[track] = .zero
                hasPaddedMicrophone = true
            }

            guard let format = audioTrackFormats[track] else { return }
            _ = fillWithSilence(
                microphoneInput, upTo: presentationTime - sessionAnchor, matching: format, label: "microphone")
        }
    }

    /// Whether a microphone sample captured at the given time belongs in the recording. A sample
    /// from before the microphone was unmuted can still arrive afterwards. Must be called with
    /// the lock held.
    func isMicrophoneAudible(at time: CMTime) -> Bool {
        guard !isMicrophoneMuted else { return false }
        return !microphoneUnmutedAt.isNumeric || time >= microphoneUnmutedAt
    }
}
