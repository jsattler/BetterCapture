//
//  MicrophoneLevelSource.swift
//  BetterCapture
//

import AVFoundation
import OSLog

/// Captures a microphone outside of a recording, only to meter its level.
///
/// `AVCaptureSession` blocks while starting and stopping, so the session is only touched on
/// its own serial queue, as Apple recommends. That queue is what makes this type `Sendable`.
nonisolated final class MicrophoneLevelSource: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate,
    @unchecked Sendable {

    private let meter: AudioLevelMeter
    private let sessionQueue = DispatchQueue(label: "com.bettercapture.microphoneLevelSession")
    private let sampleQueue = DispatchQueue(label: "com.bettercapture.microphoneLevelSamples", qos: .utility)
    private var session: AVCaptureSession?

    private let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "BetterCapture",
        category: "MicrophoneLevelSource"
    )

    init(meter: AudioLevelMeter) {
        self.meter = meter
    }

    /// Starts metering the given device, replacing any running one.
    /// - Parameter deviceID: The device's unique ID, or `nil` for the system default.
    func start(deviceID: String?) async {
        await perform {
            self.stopSession()

            // Never prompt from here: the permission is requested where recording is set up
            guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else { return }

            let device = deviceID.flatMap(AVCaptureDevice.init(uniqueID:)) ?? AVCaptureDevice.default(for: .audio)
            guard let device else {
                self.logger.error("No microphone available for metering")
                return
            }

            do {
                let session = AVCaptureSession()
                let input = try AVCaptureDeviceInput(device: device)
                let output = AVCaptureAudioDataOutput()
                output.setSampleBufferDelegate(self, queue: self.sampleQueue)

                guard session.canAddInput(input), session.canAddOutput(output) else { return }
                session.addInput(input)
                session.addOutput(output)
                session.startRunning()

                self.session = session
                self.logger.info("Metering microphone \(device.localizedName)")
            } catch {
                self.logger.error("Failed to meter microphone: \(error.localizedDescription)")
            }
        }
    }

    /// Stops metering, if it is running
    func stop() async {
        await perform {
            self.stopSession()
        }
    }

    // MARK: - AVCaptureAudioDataOutputSampleBufferDelegate

    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        meter.ingest(sampleBuffer, from: .microphone)
    }

    // MARK: - Private

    /// Runs the work on the session queue and waits for it
    private func perform(_ work: @escaping @Sendable () -> Void) async {
        await withCheckedContinuation { continuation in
            sessionQueue.async {
                work()
                continuation.resume()
            }
        }
    }

    /// Must run on the session queue
    private func stopSession() {
        guard let session else { return }
        session.stopRunning()
        self.session = nil
    }
}
