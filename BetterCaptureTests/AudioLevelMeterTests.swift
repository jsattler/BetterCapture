//
//  AudioLevelMeterTests.swift
//  BetterCaptureTests
//

import AVFoundation
import Testing
@testable import BetterCapture

@MainActor
struct AudioLevelMeterTests {

    /// The sample formats microphones deliver, as bits per channel and format flags
    private static let formats: [(bits: UInt32, flags: AudioFormatFlags)] = [
        (32, kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked),
        (16, kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked),
        (24, kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked),
        (32, kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked)
    ]

    @Test(arguments: formats)
    func metersMicrophoneFormat(bits: UInt32, flags: AudioFormatFlags) throws {
        let reference = try measure(makeTone())
        let measured = try measure(convert(makeTone(), bits: bits, flags: flags))

        #expect(reference.contains { $0 > 0.5 })
        #expect(measured.count == reference.count)
        // Rounding to fewer bits only shows far below the tone
        for (level, expected) in zip(measured, reference) where expected > 0.2 {
            #expect(abs(level - expected) < 0.01)
        }
    }

    // MARK: - Helpers

    private func measure(_ buffer: AVAudioPCMBuffer) throws -> [Float] {
        let sampleBuffer = try #require(
            buffer.makeSampleBuffer(at: .zero, formatDescription: buffer.format.formatDescription)
        )
        let meter = AudioLevelMeter()
        meter.ingest(sampleBuffer, from: .microphone)
        return try #require(meter.drain().microphone).levels
    }

    /// 1024 frames of a quiet 440 Hz tone, 48 kHz stereo
    private func makeTone() throws -> AVAudioPCMBuffer {
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2))
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1024))
        let channels = try #require(buffer.floatChannelData)
        buffer.frameLength = 1024

        for frame in 0..<1024 {
            let sample = 0.1 * sin(2 * Float.pi * 440 * Float(frame) / 48000)
            channels[0][frame] = sample
            channels[1][frame] = sample
        }
        return buffer
    }

    /// The same audio as interleaved stereo in another sample format
    private func convert(_ input: AVAudioPCMBuffer, bits: UInt32, flags: AudioFormatFlags) throws -> AVAudioPCMBuffer {
        var description = AudioStreamBasicDescription(
            mSampleRate: input.format.sampleRate,
            mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: flags,
            mBytesPerPacket: bits / 8 * 2,
            mFramesPerPacket: 1,
            mBytesPerFrame: bits / 8 * 2,
            mChannelsPerFrame: 2,
            mBitsPerChannel: bits,
            mReserved: 0
        )
        let format = try #require(AVAudioFormat(streamDescription: &description))
        let output = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: input.frameLength))
        let converter = try #require(AVAudioConverter(from: input.format, to: format))
        try converter.convert(to: output, from: input)
        return output
    }
}
