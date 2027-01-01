//
//  SilentAudioBuffer.swift
//  BetterCapture
//

import AVFoundation
import CoreMedia
import Foundation

/// Creates buffers of silence used to pad the start of an audio track, and to mute the microphone.
///
/// Audio devices do not begin delivering samples the instant a capture starts.
/// System audio typically arrives a few tens of milliseconds late and a
/// microphone can take several hundred milliseconds to spin up. Writing those
/// samples at their natural offset leaves the track starting after the video,
/// which QuickTime resolves through the track's edit list but tools that ignore
/// edit lists - `ffmpeg`'s concat demuxer among them - do not. Padding the head
/// of the track with silence keeps every track starting at time zero.
nonisolated enum SilentAudioBuffer {

    /// Builds a silent sample buffer matching an existing audio format.
    ///
    /// - Parameters:
    ///   - formatDescription: The format description of a real sample buffer from
    ///     the same source. The silence matches its sample rate, channel layout
    ///     and sample format so the writer can append both without a format change.
    ///   - duration: How much silence to generate. Must be positive.
    ///   - presentationTime: The presentation timestamp for the returned buffer.
    /// - Returns: A ready sample buffer of silence, or `nil` if the format is not
    ///   uncompressed PCM or the duration rounds to less than one frame.
    static func make(
        matching formatDescription: CMFormatDescription,
        duration: CMTime,
        at presentationTime: CMTime
    ) -> CMSampleBuffer? {
        // AVAudioPCMBuffer raises an exception for any other format
        guard formatDescription.audioStreamBasicDescription?.mFormatID == kAudioFormatLinearPCM else { return nil }

        let format = AVAudioFormat(cmAudioFormatDescription: formatDescription)
        guard duration.isNumeric, duration > .zero, format.sampleRate > 0 else { return nil }

        let frameCount = AVAudioFrameCount((duration.seconds * format.sampleRate).rounded())
        guard frameCount > 0,
            let pcmBuffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount)
        else {
            return nil
        }

        pcmBuffer.frameLength = frameCount
        zeroSamples(in: pcmBuffer)

        return pcmBuffer.makeSampleBuffer(at: presentationTime, formatDescription: formatDescription)
    }

    /// Builds silence with the same format, duration and timestamp as an existing buffer.
    /// - Returns: `nil` if the buffer isn't uncompressed PCM.
    static func make(replacing sampleBuffer: CMSampleBuffer) -> CMSampleBuffer? {
        guard let formatDescription = CMSampleBufferGetFormatDescription(sampleBuffer) else { return nil }

        return make(
            matching: formatDescription,
            duration: CMSampleBufferGetDuration(sampleBuffer),
            at: CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        )
    }

    /// `AVAudioPCMBuffer` does not guarantee zeroed memory, so clear it explicitly.
    private static func zeroSamples(in pcmBuffer: AVAudioPCMBuffer) {
        let bufferList = UnsafeMutableAudioBufferListPointer(pcmBuffer.mutableAudioBufferList)
        for buffer in bufferList {
            guard let data = buffer.mData else { continue }
            memset(data, 0, Int(buffer.mDataByteSize))
        }
    }
}
