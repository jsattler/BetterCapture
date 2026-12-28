//
//  MicrophoneDeviceFollower.swift
//  BetterCapture
//

import AVFoundation
import CoreAudio
import OSLog
import ScreenCaptureKit

/// Moves a running stream's microphone to another device when the input devices change.
///
/// A stream keeps capturing the device it started with, so switching inputs or removing
/// the device, such as taking out AirPods, would silence the microphone for the rest of the
/// recording. The stream follows the pinned microphone while it is connected, and the
/// system default input otherwise.
@MainActor
final class MicrophoneDeviceFollower {

    private let stream: SCStream
    private let configuration: SCStreamConfiguration
    private let pinnedDeviceID: String?
    private var currentDeviceID: String?

    private var defaultInputListener: AudioObjectPropertyListenerBlock?
    private var disconnectObserver: (any NSObjectProtocol)?

    private let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "BetterCapture", category: "MicrophoneDeviceFollower")

    private static var defaultInputAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultInputDevice,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain
    )

    /// Starts following input device changes for `stream`.
    /// - Parameter configuration: The configuration the stream was started with.
    init(stream: SCStream, configuration: SCStreamConfiguration) {
        self.stream = stream
        self.configuration = configuration
        self.pinnedDeviceID = configuration.microphoneCaptureDeviceID
        self.currentDeviceID = configuration.microphoneCaptureDeviceID
            ?? AVCaptureDevice.default(for: .audio)?.uniqueID

        let listener: AudioObjectPropertyListenerBlock = { @Sendable [weak self] _, _ in
            Task { @MainActor in await self?.followInputChange() }
        }
        let status = AudioObjectAddPropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject), &Self.defaultInputAddress, nil, listener)
        if status == noErr {
            defaultInputListener = listener
        } else {
            logger.error("Failed to observe the default input device: \(status)")
        }

        disconnectObserver = NotificationCenter.default.addObserver(
            forName: AVCaptureDevice.wasDisconnectedNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in await self?.followInputChange() }
        }
    }

    /// Stops following input device changes. Must be called before the follower is released.
    func stop() {
        if let defaultInputListener {
            AudioObjectRemovePropertyListenerBlock(
                AudioObjectID(kAudioObjectSystemObject), &Self.defaultInputAddress, nil, defaultInputListener)
            self.defaultInputListener = nil
        }

        if let disconnectObserver {
            NotificationCenter.default.removeObserver(disconnectObserver)
            self.disconnectObserver = nil
        }
    }

    /// Releases the microphone, or opens it again on the device it should now be capturing.
    ///
    /// Device changes in the meantime keep a released microphone released, as they are applied
    /// to the same configuration.
    func setMuted(_ isMuted: Bool) async throws {
        configuration.captureMicrophone = !isMuted
        do {
            try await stream.updateConfiguration(configuration)
        } catch {
            // The recording counts as muted again, so the next device change must not open it
            if !isMuted {
                configuration.captureMicrophone = false
            }
            throw error
        }
    }

    /// Switches the stream to the device it should now be capturing, if that changed.
    private func followInputChange() async {
        guard let deviceID = preferredDeviceID(), deviceID != currentDeviceID else { return }

        let previousDeviceID = currentDeviceID
        currentDeviceID = deviceID
        configuration.microphoneCaptureDeviceID = deviceID

        do {
            try await stream.updateConfiguration(configuration)
            logger.info("Switched microphone from \(previousDeviceID ?? "none") to \(deviceID)")
        } catch {
            // Try again on the next device change
            currentDeviceID = previousDeviceID
            logger.error("Failed to switch microphone to \(deviceID): \(error.localizedDescription)")
        }
    }

    /// The pinned microphone while it is connected, otherwise the system default input.
    private func preferredDeviceID() -> String? {
        if let pinnedDeviceID, AVCaptureDevice(uniqueID: pinnedDeviceID)?.isConnected == true {
            return pinnedDeviceID
        }
        return AVCaptureDevice.default(for: .audio)?.uniqueID
    }
}
