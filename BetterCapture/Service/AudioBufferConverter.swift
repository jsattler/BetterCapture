//
//  AudioBufferConverter.swift
//  BetterCapture
//

import AVFoundation
import CoreMedia

/// Converts audio sample buffers to a fixed format.
///
/// `AVAssetWriterInput` keeps reading a track at the sample rate of its first buffer, so
/// buffers in a different format, such as from a microphone that changed mid-recording,
/// would play back at the wrong speed. Converting them to the track's format keeps the
/// track in sync.
final class AudioBufferConverter {

    private let outputFormat: AVAudioFormat
    private let outputFormatDescription: CMFormatDescription
    private var converter: AVAudioConverter?

    init(outputFormatDescription: CMFormatDescription) {
        self.outputFormatDescription = outputFormatDescription
        self.outputFormat = AVAudioFormat(cmAudioFormatDescription: outputFormatDescription)
    }

    /// Returns `sampleBuffer` in the output format, or `nil` if it can't be converted or
    /// the converter is still buffering its first output.
    func convert(_ sampleBuffer: CMSampleBuffer) -> CMSampleBuffer? {
        guard let formatDescription = CMSampleBufferGetFormatDescription(sampleBuffer) else { return nil }
        let inputFormat = AVAudioFormat(cmAudioFormatDescription: formatDescription)
        guard inputFormat != outputFormat else { return sampleBuffer }

        if converter?.inputFormat != inputFormat {
            converter = AVAudioConverter(from: inputFormat, to: outputFormat)
        }

        let frameCount = AVAudioFrameCount(CMSampleBufferGetNumSamples(sampleBuffer))
        let outputCapacity = AVAudioFrameCount(
            (Double(frameCount) * outputFormat.sampleRate / inputFormat.sampleRate).rounded(.up))

        guard let converter,
            let input = AVAudioPCMBuffer(pcmFormat: inputFormat, frameCapacity: frameCount),
            let output = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: outputCapacity)
        else {
            return nil
        }

        input.frameLength = frameCount
        guard CMSampleBufferCopyPCMDataIntoAudioBufferList(
            sampleBuffer, at: 0, frameCount: Int32(frameCount), into: input.mutableAudioBufferList) == noErr
        else {
            return nil
        }

        // Hand over this one buffer, then report no more data for now, so the converter
        // keeps its resampling state for the next buffer.
        nonisolated(unsafe) var pendingInput: AVAudioPCMBuffer? = input
        let status = converter.convert(to: output, error: nil) { _, inputStatus in
            guard let buffer = pendingInput else {
                inputStatus.pointee = .noDataNow
                return nil
            }
            pendingInput = nil
            inputStatus.pointee = .haveData
            return buffer
        }

        guard status != .error, output.frameLength > 0 else { return nil }
        return output.makeSampleBuffer(
            at: CMSampleBufferGetPresentationTimeStamp(sampleBuffer),
            formatDescription: outputFormatDescription)
    }
}
