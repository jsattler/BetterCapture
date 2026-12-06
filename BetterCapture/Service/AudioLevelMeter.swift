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

    /// The last `count` frames of 32-bit float or 16-bit integer linear PCM, mixed down to mono.
    /// Shorter buffers are padded with silence at the start.
    private static func monoSamples(of sampleBuffer: CMSampleBuffer, count: Int) -> [Float]? {
        guard let format = sampleBuffer.formatDescription?.audioStreamBasicDescription,
              format.mFormatID == kAudioFormatLinearPCM else { return nil }

        let isFloat = format.mFormatFlags & kAudioFormatFlagIsFloat != 0
        let bitsPerChannel = format.mBitsPerChannel

        return try? sampleBuffer.withAudioBufferList { bufferList, _ in
            var mono = [Float](repeating: 0, count: count)
            var channelCount = 0

            // Non-interleaved audio has a buffer per channel, interleaved audio one for all
            for buffer in bufferList {
                guard let data = buffer.mData else { continue }
                let channels = max(Int(buffer.mNumberChannels), 1)
                let byteCount = Int(buffer.mDataByteSize)

                if isFloat && bitsPerChannel == 32 {
                    let samples = UnsafeBufferPointer(
                        start: data.assumingMemoryBound(to: Float.self),
                        count: byteCount / MemoryLayout<Float>.size
                    )
                    mixDown(samples, channels: channels, into: &mono) { $0 }
                } else if !isFloat && bitsPerChannel == 16 {
                    let samples = UnsafeBufferPointer(
                        start: data.assumingMemoryBound(to: Int16.self),
                        count: byteCount / MemoryLayout<Int16>.size
                    )
                    mixDown(samples, channels: channels, into: &mono) { Float($0) / Float(Int16.max) }
                } else {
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
