//
//  SampleBufferFixtures.swift
//  BetterCaptureTests
//

import AVFoundation
import ScreenCaptureKit

/// Sample buffers shaped like the ones ScreenCaptureKit delivers, for performance tests.
enum SampleBufferFixtures {

    struct FixtureError: Error {
        let message: String
    }

    /// Complete BGRA video frames on a constant frame rate, all sharing one pixel buffer.
    static func videoFrames(count: Int, frameRate: Int32, size: CGSize) throws -> [CMSampleBuffer] {
        var pixelBuffer: CVPixelBuffer?
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault,
            Int(size.width),
            Int(size.height),
            kCVPixelFormatType_32BGRA,
            [kCVPixelBufferIOSurfacePropertiesKey as String: [:] as CFDictionary] as CFDictionary,
            &pixelBuffer
        )
        guard status == kCVReturnSuccess, let pixelBuffer else {
            throw FixtureError(message: "CVPixelBufferCreate failed: \(status)")
        }

        let formatDescription = try CMVideoFormatDescription(imageBuffer: pixelBuffer)

        return try (0..<count).map { index -> CMSampleBuffer in
            let timing = CMSampleTimingInfo(
                duration: CMTime(value: 1, timescale: frameRate),
                presentationTimeStamp: CMTime(value: CMTimeValue(index), timescale: frameRate),
                decodeTimeStamp: .invalid
            )
            let sampleBuffer = try CMSampleBuffer(
                imageBuffer: pixelBuffer,
                formatDescription: formatDescription,
                sampleTiming: timing
            )

            guard let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: true)
                    as? [NSMutableDictionary],
                  let attachment = attachments.first else {
                throw FixtureError(message: "Missing sample attachments")
            }
            attachment[SCStreamFrameInfo.status.rawValue] = SCFrameStatus.complete.rawValue

            return sampleBuffer
        }
    }

    /// 48 kHz stereo float audio in buffers of 1024 frames, non-interleaved like
    /// ScreenCaptureKit's system audio, carrying a 440 Hz tone.
    static func audioBuffers(duration: Double) throws -> [CMSampleBuffer] {
        let sampleRate = 48000.0
        let frameCount: AVAudioFrameCount = 1024
        let bufferCount = Int(duration * sampleRate) / Int(frameCount)

        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2) else {
            throw FixtureError(message: "Unsupported audio format")
        }

        let phaseIncrement = 2 * Float.pi * 440 / Float(sampleRate)

        return try (0..<bufferCount).map { index -> CMSampleBuffer in
            guard let pcmBuffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount),
                  let channels = pcmBuffer.floatChannelData else {
                throw FixtureError(message: "AVAudioPCMBuffer allocation failed")
            }
            pcmBuffer.frameLength = frameCount

            let firstFrame = index * Int(frameCount)
            for frame in 0..<Int(frameCount) {
                let phase: Float = phaseIncrement * Float(firstFrame + frame)
                let sample: Float = 0.5 * sin(phase)
                channels[0][frame] = sample
                channels[1][frame] = sample
            }

            return try sampleBuffer(
                from: pcmBuffer,
                at: CMTime(value: CMTimeValue(firstFrame), timescale: CMTimeScale(sampleRate))
            )
        }
    }

    private static func sampleBuffer(from pcmBuffer: AVAudioPCMBuffer, at presentationTime: CMTime) throws -> CMSampleBuffer {
        var timing = CMSampleTimingInfo(
            duration: CMTime(value: 1, timescale: CMTimeScale(pcmBuffer.format.sampleRate)),
            presentationTimeStamp: presentationTime,
            decodeTimeStamp: .invalid
        )

        var sampleBuffer: CMSampleBuffer?
        let createStatus = CMSampleBufferCreate(
            allocator: kCFAllocatorDefault,
            dataBuffer: nil,
            dataReady: false,
            makeDataReadyCallback: nil,
            refcon: nil,
            formatDescription: pcmBuffer.format.formatDescription,
            sampleCount: CMItemCount(pcmBuffer.frameLength),
            sampleTimingEntryCount: 1,
            sampleTimingArray: &timing,
            sampleSizeEntryCount: 0,
            sampleSizeArray: nil,
            sampleBufferOut: &sampleBuffer
        )
        guard createStatus == noErr, let sampleBuffer else {
            throw FixtureError(message: "CMSampleBufferCreate failed: \(createStatus)")
        }

        let attachStatus = CMSampleBufferSetDataBufferFromAudioBufferList(
            sampleBuffer,
            blockBufferAllocator: kCFAllocatorDefault,
            blockBufferMemoryAllocator: kCFAllocatorDefault,
            flags: 0,
            bufferList: pcmBuffer.audioBufferList
        )
        guard attachStatus == noErr else {
            throw FixtureError(message: "Attaching audio data failed: \(attachStatus)")
        }

        return sampleBuffer
    }
}
