//
//  AssetWriter+AudioTrack.swift
//  BetterCapture
//

import AVFoundation
import CoreMedia
import OSLog

/// Keeps each audio track on the session's timeline: aligned to zero, joined across pauses,
/// free of gaps, and in a single format. Everything here must be called with the lock held,
/// except `padAudioTails(to:)`, which takes it itself.
extension AssetWriter {

    /// How far an audio sample may start after the end of its track before the gap is
    /// filled with silence. Smaller gaps are timestamp jitter rather than missing audio.
    private static let audioGapTolerance = CMTime(value: 20, timescale: 1000)

    /// Longest buffer of silence appended at once, so a long gap is written in pieces
    /// rather than as one huge allocation.
    private static let silenceChunkDuration = CMTime(value: 1, timescale: 1)

    /// Writes silence covering the gap between the session anchor and this track's
    /// first sample, so the track begins at time zero.
    func padWithSilence(
        _ sampleBuffer: CMSampleBuffer,
        before presentationTime: CMTime,
        into input: AVAssetWriterInput,
        label: String
    ) {
        let offset = presentationTime - sessionAnchor
        guard offset.isNumeric, offset > .zero,
            let formatDescription = CMSampleBufferGetFormatDescription(sampleBuffer),
            let silence = SilentAudioBuffer.make(
                matching: formatDescription, duration: offset, at: .zero)
        else {
            return
        }

        if input.append(silence) {
            audioTrackEnds[ObjectIdentifier(input)] = CMSampleBufferGetDuration(silence)
            logger.info("Padded \(label) with \(offset.seconds * 1000, format: .fixed(precision: 1))ms of silence")
        } else {
            logger.error("Failed to pad \(label) with silence")
        }
    }

    /// Rebases a sample buffer against the session anchor and appends it.
    func append(
        _ sampleBuffer: CMSampleBuffer, rebasedInto input: AVAssetWriterInput, label: String
    ) {
        guard var rebased = rebase(sampleBuffer) else {
            logger.error("Failed to rebase \(label) sample buffer")
            return
        }

        let track = ObjectIdentifier(input)
        if let trackFormat = audioTrackFormats[track] {
            let converter = audioConverters[track] ?? AudioBufferConverter(outputFormatDescription: trackFormat)
            audioConverters[track] = converter
            guard let converted = converter.convert(rebased) else { return }
            rebased = converted
        }

        if let end = audioTrackEnds[track] {
            // The source stopped delivering for a while, for example because the input
            // device changed. Fill the gap so the rest of the track stays in sync.
            let gap = CMSampleBufferGetPresentationTimeStamp(rebased) - end
            if gap > Self.audioGapTolerance {
                logger.info("Filling \(gap.seconds, format: .fixed(precision: 3))s \(label) gap with silence")
                tracksAwaitingResume.insert(track)
            }

            if tracksAwaitingResume.contains(track) {
                guard let continued = continueTrack(rebased, from: end, into: input, label: label) else {
                    return
                }
                rebased = continued
            }
        }

        // The silence above can use up what the input accepts for now, and appending anyway raises
        // an exception. Drop this buffer then, and join the next one exactly: a gap this short
        // could stay below the tolerance and shift the rest of the track.
        guard input.isReadyForMoreMediaData else {
            tracksAwaitingResume.insert(track)
            return
        }

        if input.append(rebased) {
            tracksAwaitingResume.remove(track)
            audioTrackEnds[track] =
                CMSampleBufferGetPresentationTimeStamp(rebased) + CMSampleBufferGetDuration(rebased)
            if audioTrackFormats[track] == nil {
                audioTrackFormats[track] = CMSampleBufferGetFormatDescription(rebased)
            }
        } else {
            logger.error("Failed to append \(label) sample buffer")
        }
    }

    /// Joins the first buffer after a resume, a gap or a dropped buffer onto the end of the track.
    ///
    /// The writer lays audio samples back to back and ignores gaps and overlaps in their
    /// timestamps, so a mismatch at that point would shift the rest of the track
    /// against the video. A gap is filled with silence; an overlap is trimmed off the
    /// buffer. Returns `nil` when the whole buffer falls before the end of the track, or
    /// when the input doesn't accept all of the silence yet.
    private func continueTrack(
        _ sampleBuffer: CMSampleBuffer, from end: CMTime, into input: AVAssetWriterInput, label: String
    ) -> CMSampleBuffer? {
        let start = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        guard let formatDescription = CMSampleBufferGetFormatDescription(sampleBuffer) else {
            return sampleBuffer
        }

        if start > end {
            let isFilled = fillWithSilence(input, upTo: start, matching: formatDescription, label: label)
            return isFilled ? sampleBuffer : nil
        }

        guard let sampleRate = CMAudioFormatDescriptionGetStreamBasicDescription(
            formatDescription)?.pointee.mSampleRate
        else {
            return sampleBuffer
        }

        let overlapFrames = Int(((end - start).seconds * sampleRate).rounded())
        let frameCount = CMSampleBufferGetNumSamples(sampleBuffer)
        guard overlapFrames > 0 else { return sampleBuffer }
        guard overlapFrames < frameCount else { return nil }

        var trimmed: CMSampleBuffer?
        let status = CMSampleBufferCopySampleBufferForRange(
            allocator: kCFAllocatorDefault,
            sampleBuffer: sampleBuffer,
            sampleRange: CFRange(location: overlapFrames, length: frameCount - overlapFrames),
            sampleBufferOut: &trimmed
        )
        guard status == noErr else {
            logger.error("Failed to trim \(label) pause overlap: \(status)")
            return nil
        }
        return trimmed
    }

    /// Appends silence from the end of the track up to `time`, in chunks, for as long as
    /// the input accepts data.
    /// - Returns: Whether the track now reaches `time`.
    private func fillWithSilence(
        _ input: AVAssetWriterInput, upTo time: CMTime, matching formatDescription: CMFormatDescription, label: String
    ) -> Bool {
        let track = ObjectIdentifier(input)
        guard var end = audioTrackEnds[track] else { return true }

        while end < time {
            guard input.isReadyForMoreMediaData else { return false }

            // A remainder shorter than one frame yields no buffer and counts as reached
            guard let silence = SilentAudioBuffer.make(
                matching: formatDescription, duration: min(time - end, Self.silenceChunkDuration), at: end)
            else {
                return true
            }

            guard input.append(silence) else {
                logger.error("Failed to fill \(label) gap with silence")
                return false
            }

            end = CMTimeAdd(end, CMSampleBufferGetDuration(silence))
            audioTrackEnds[track] = end
        }

        return true
    }

    /// Pads every audio track that ends before `time` with silence, so a source that
    /// stopped early, such as a disconnected microphone, still spans the whole recording.
    ///
    /// The writer interleaves tracks and only accepts a little data at a time, so this
    /// keeps going until every track is filled, the writer stops accepting data, or a
    /// time limit passes.
    func padAudioTails(to time: CMTime) async {
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(5)

        while clock.now < deadline {
            let isDone = lock.withLockUnchecked { () -> Bool in
                guard assetWriter?.status == .writing else { return true }

                var isDone = true
                for (input, label) in [(audioInput, "system audio"), (microphoneInput, "microphone")] {
                    guard let input,
                        let formatDescription = audioTrackFormats[ObjectIdentifier(input)]
                    else { continue }
                    if !fillWithSilence(input, upTo: time, matching: formatDescription, label: label) {
                        isDone = false
                    }
                }
                return isDone
            }

            if isDone { return }
            try? await Task.sleep(for: .milliseconds(10))
        }

        logger.warning("Timed out padding audio tracks to the end of the recording")
    }

    /// Returns a copy of `sampleBuffer` with its timestamps shifted so the session
    /// anchor maps to zero.
    private func rebase(_ sampleBuffer: CMSampleBuffer) -> CMSampleBuffer? {
        guard var timings = try? sampleBuffer.sampleTimingInfos() else { return nil }

        let origin = CMTimeAdd(sessionAnchor, totalPausedDuration)
        for index in timings.indices {
            timings[index].presentationTimeStamp = CMTimeSubtract(
                timings[index].presentationTimeStamp, origin)
            if timings[index].decodeTimeStamp.isNumeric {
                timings[index].decodeTimeStamp = CMTimeSubtract(
                    timings[index].decodeTimeStamp, origin)
            }
        }

        var copy: CMSampleBuffer?
        let status = CMSampleBufferCreateCopyWithNewTiming(
            allocator: kCFAllocatorDefault,
            sampleBuffer: sampleBuffer,
            sampleTimingEntryCount: CMItemCount(timings.count),
            sampleTimingArray: &timings,
            sampleBufferOut: &copy
        )

        guard status == noErr else { return nil }
        return copy
    }
}
