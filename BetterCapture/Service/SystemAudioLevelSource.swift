//
//  SystemAudioLevelSource.swift
//  BetterCapture
//

import CoreGraphics
import OSLog
import ScreenCaptureKit

/// Captures system audio outside of a recording, only to meter its level.
final class SystemAudioLevelSource: NSObject {

    private let meter: AudioLevelMeter
    private let stream = SystemAudioStream()
    private let sampleQueue = DispatchQueue(label: "com.bettercapture.systemAudioLevelSamples", qos: .utility)

    private let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "BetterCapture",
        category: "SystemAudioLevelSource"
    )

    init(meter: AudioLevelMeter) {
        self.meter = meter
    }

    /// Starts metering system audio, if it isn't already
    func start() async {
        // Never prompt from here: the permission is requested where recording is set up
        guard !stream.isRunning, CGPreflightScreenCaptureAccess() else { return }

        do {
            try await stream.start(output: self, delegate: self, sampleQueue: sampleQueue)
        } catch {
            logger.error("Failed to meter system audio: \(error.localizedDescription)")
        }
    }

    /// Stops metering, if it is running
    func stop() async {
        await stream.stop()
    }
}

// MARK: - SCStreamOutput

extension SystemAudioLevelSource: SCStreamOutput {

    nonisolated func stream(
        _ stream: SCStream,
        didOutputSampleBuffer sampleBuffer: CMSampleBuffer,
        of type: SCStreamOutputType
    ) {
        guard type == .audio, sampleBuffer.isValid else { return }
        meter.ingest(sampleBuffer, from: .systemAudio)
    }
}

// MARK: - SCStreamDelegate

extension SystemAudioLevelSource: SCStreamDelegate {

    nonisolated func stream(_ stream: SCStream, didStopWithError error: any Error) {
        Task { @MainActor in
            self.stream.handleStoppedExternally()
            logger.error("System audio metering stopped: \(error.localizedDescription)")
        }
    }
}
