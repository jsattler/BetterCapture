//
//  AudioLevelMeter.swift
//  BetterCapture
//

import CoreMedia
import Synchronization

/// Analyzes audio sample buffers as they arrive on the capture queues.
///
/// Keeps the latest spectrum per source until ``drain()`` collects it, so the
/// main actor reads it at its own pace instead of hopping over for every buffer.
nonisolated final class AudioLevelMeter: Sendable {

    private struct Source {
        let analyzer = try? SpectrumAnalyzer()
        var latest: AudioSpectrum?

        mutating func analyze(_ samples: [Float]) {
            guard let analyzer else { return }
            latest = analyzer.analyze(samples)
        }
    }

    private struct Sources {
        var systemAudio = Source()
        var microphone = Source()
    }

    private let sources = Mutex(Sources())

    /// Analyzes a buffer, called on the capture queue
    func ingest(_ sampleBuffer: CMSampleBuffer, from source: AudioSource) {
        guard let samples = Self.monoSamples(of: sampleBuffer, count: SpectrumAnalyzer.fftSize) else { return }

        sources.withLock { sources in
            switch source {
            case .systemAudio:
                sources.systemAudio.analyze(samples)
            case .microphone:
                sources.microphone.analyze(samples)
            }
        }
    }

    /// The spectra analyzed since the last call, `nil` for a source without new audio
    func drain() -> (systemAudio: AudioSpectrum?, microphone: AudioSpectrum?) {
        sources.withLock { sources in
            defer {
                sources.systemAudio.latest = nil
                sources.microphone.latest = nil
            }
            return (sources.systemAudio.latest, sources.microphone.latest)
        }
    }

    // MARK: - Sample Buffer Parsing

    /// A packed 24-bit little-endian integer, the native format of many USB microphones
    private struct Int24 {
        let low: UInt8
        let middle: UInt8
        let high: Int8

        static let max: Float = 8_388_607

        var value: Int32 { Int32(high) << 16 | Int32(middle) << 8 | Int32(low) }
    }

    /// The last `count` frames of 32-bit float or 16, 24 or 32-bit integer linear PCM, mixed down
    /// to mono. Shorter buffers are padded with silence at the start.
    private static func monoSamples(of sampleBuffer: CMSampleBuffer, count: Int) -> [Float]? {
        guard let format = sampleBuffer.formatDescription?.audioStreamBasicDescription,
              format.mFormatID == kAudioFormatLinearPCM else { return nil }

        let isFloat = format.mFormatFlags & kAudioFormatFlagIsFloat != 0
        let isPacked = format.mFormatFlags & kAudioFormatFlagIsPacked != 0

        return try? sampleBuffer.withAudioBufferList { bufferList, _ in
            var mono = [Float](repeating: 0, count: count)
            var channelCount = 0

            // Non-interleaved audio has a buffer per channel, interleaved audio one for all
            for buffer in bufferList where buffer.mData != nil {
                let channels = max(Int(buffer.mNumberChannels), 1)

                switch (isFloat, format.mBitsPerChannel) {
                case (true, 32):
                    mixDown(UnsafeBufferPointer<Float>(buffer), channels: channels, into: &mono) { $0 }
                case (false, 16):
                    mixDown(UnsafeBufferPointer<Int16>(buffer), channels: channels, into: &mono) {
                        Float($0) / Float(Int16.max)
                    }
                case (false, 24) where isPacked:
                    mixDown(UnsafeBufferPointer<Int24>(buffer), channels: channels, into: &mono) {
                        Float($0.value) / Int24.max
                    }
                case (false, 32):
                    mixDown(UnsafeBufferPointer<Int32>(buffer), channels: channels, into: &mono) {
                        Float($0) / Float(Int32.max)
                    }
                default:
                    continue
                }

                channelCount += channels
            }

            guard channelCount > 0 else { return nil }
            return mono.map { $0 / Float(channelCount) }
        }
    }

    /// Adds every channel of the buffer's last frames to `mono`, aligned to its end
    private static func mixDown<Sample>(
        _ samples: UnsafeBufferPointer<Sample>,
        channels: Int,
        into mono: inout [Float],
        convert: (Sample) -> Float
    ) {
        let frameCount = samples.count / channels
        let firstFrame = max(frameCount - mono.count, 0)
        let offset = mono.count - (frameCount - firstFrame)

        for frame in firstFrame..<frameCount {
            for channel in 0..<channels {
                mono[offset + frame - firstFrame] += convert(samples[frame * channels + channel])
            }
        }
    }
}
