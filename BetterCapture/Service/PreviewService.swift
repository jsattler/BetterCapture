//
//  PreviewService.swift
//  BetterCapture
//
//  Created by Joshua Sattler on 02.02.26.
//

import ScreenCaptureKit
import AppKit
import OSLog

/// Delegate protocol for preview service events
@MainActor
protocol PreviewServiceDelegate: AnyObject {
    func previewServiceDidStopByUser(_ service: PreviewService)
}

/// Service for generating preview snapshots of selected capture content
@MainActor
@Observable
final class PreviewService: NSObject {

    // MARK: - Properties

    weak var delegate: PreviewServiceDelegate?

    private(set) var previewImage: NSImage?
    private(set) var isCapturing = false

    private var stream: SCStream?
    private var currentFilter: SCContentFilter?
    private var currentSourceRect: CGRect?
    private let previewQueue = DispatchQueue(label: "com.bettercapture.previewQueue", qos: .userInteractive)

    private let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "BetterCapture",
        category: "PreviewService"
    )

    // Preview configuration constants - optimized for live preview
    private let previewWidth = 320
    private let previewHeight = 200

    // MARK: - Public Methods

    /// Updates the content filter and usually captures a static thumbnail
    /// - Parameters:
    ///   - filter: The content filter to use
    ///   - sourceRect: Optional rectangle for area selection (display points, top-left origin)
    ///   - capturesThumbnail: Whether to capture the thumbnail, which briefly turns on the
    ///     system's screen recording indicator
    func setContentFilter(_ filter: SCContentFilter, sourceRect: CGRect? = nil, capturesThumbnail: Bool = true) async {
        currentFilter = filter
        currentSourceRect = sourceRect
        guard capturesThumbnail else { return }
        await captureStaticThumbnail(for: filter, sourceRect: sourceRect)
    }

    /// Captures a single static frame as a thumbnail (no continuous streaming)
    /// - Parameters:
    ///   - filter: The content filter to capture
    ///   - sourceRect: Optional rectangle for area selection (display points, top-left origin)
    private func captureStaticThumbnail(for filter: SCContentFilter, sourceRect: CGRect? = nil) async {
        let config = SCStreamConfiguration()
        config.width = previewWidth
        config.height = previewHeight
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.showsCursor = true

        if let sourceRect {
            config.sourceRect = sourceRect
        }

        do {
            let image = try await SCScreenshotManager.captureImage(
                contentFilter: filter,
                configuration: config
            )
            previewImage = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
            logger.info("Static thumbnail captured")
        } catch {
            logger.error("Failed to capture static thumbnail: \(error.localizedDescription)")
        }
    }

    /// Starts the preview stream if a content filter is set
    func startPreview() async {
        guard let filter = currentFilter else {
            logger.info("No content filter set, skipping preview start")
            return
        }

        // If already streaming, just update the filter
        if let stream, isCapturing {
            do {
                try await stream.updateContentFilter(filter)
                logger.info("Updated preview stream filter")
            } catch {
                logger.error("Failed to update preview filter: \(error.localizedDescription)")
                await stopStream()
                await startStream(with: filter)
            }
            return
        }

        // Otherwise start a new stream
        await startStream(with: filter)
    }

    /// Stops the preview stream
    func stopPreview() async {
        await stopStream()
    }

    /// Starts the preview stream
    private func startStream(with filter: SCContentFilter) async {
        guard !isCapturing else { return }

        isCapturing = true

        do {
            let config = createPreviewConfiguration()
            stream = SCStream(filter: filter, configuration: config, delegate: self)

            guard let stream else {
                logger.error("Failed to create preview stream")
                isCapturing = false
                return
            }

            try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: previewQueue)
            try await stream.startCapture()

            logger.info("Preview stream started")

        } catch let error as NSError {
            // Handle TCC permission errors gracefully
            if error.domain == SCStreamErrorDomain && error.code == SCStreamError.Code.userDeclined.rawValue {
                logger.warning("Screen capture permission not granted")
            } else {
                logger.error("Failed to start preview: \(error.localizedDescription)")
            }
            await stopStream()
        }
    }

    /// Clears the current preview image
    func clearPreview() {
        previewImage = nil
    }

    // MARK: - Private Methods

    private func stopStream() async {
        // Detach the stream before suspending. `stopCapture()` is an await, so leaving the
        // property set across it lets a second caller in on the main actor, see the same
        // stream and stop it again - which fails with `attemptToStopStreamState`.
        let runningStream = stream
        stream = nil
        isCapturing = false

        guard let runningStream else { return }

        do {
            try await runningStream.stopCapture()
            logger.info("Preview stream stopped")
        } catch let error as NSError where error.code == SCStreamError.Code.attemptToStopStreamState.rawValue {
            // The stream had already stopped on its own, which is what was wanted
            logger.debug("Preview stream was already stopped")
        } catch {
            logger.error("Failed to stop preview stream: \(error.localizedDescription)")
        }
    }

    private func createPreviewConfiguration() -> SCStreamConfiguration {
        let config = SCStreamConfiguration()

        // Moderate resolution for live preview
        config.width = previewWidth
        config.height = previewHeight

        config.minimumFrameInterval = CMTime(value: 1, timescale: 15)

        // BGRA pixel format for display
        config.pixelFormat = kCVPixelFormatType_32BGRA

        // No audio for preview
        config.capturesAudio = false

        // Show cursor in preview
        config.showsCursor = true

        // Apply source rect for area selection
        if let sourceRect = currentSourceRect {
            config.sourceRect = sourceRect
        }

        return config
    }

    /// Converts a CMSampleBuffer to an NSImage
    nonisolated private func createImage(from sampleBuffer: CMSampleBuffer) -> NSImage? {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
            return nil
        }

        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        let context = CIContext()

        guard let cgImage = context.createCGImage(ciImage, from: ciImage.extent) else {
            return nil
        }

        let size = NSSize(width: cgImage.width, height: cgImage.height)
        return NSImage(cgImage: cgImage, size: size)
    }
}

// MARK: - SCStreamDelegate

extension PreviewService: SCStreamDelegate {

    nonisolated func stream(_ stream: SCStream, didStopWithError error: any Error) {
        Task { @MainActor in
            self.stream = nil
            self.isCapturing = false

            let nsError = error as NSError

            // Check if the user clicked "Stop Sharing" in the system UI.
            // `attemptToStopStreamState` (-3808) is a different failure - stopping an already
            // stopped stream - and must not be mistaken for a user cancellation.
            let userStoppedSharing = nsError.code == SCStreamError.Code.userStopped.rawValue

            if userStoppedSharing {
                logger.info("User clicked 'Stop Sharing', clearing preview and notifying delegate")

                // Clear the preview image
                self.previewImage = nil

                // Notify delegate to clear selection
                self.delegate?.previewServiceDidStopByUser(self)

            } else if nsError.domain == SCStreamErrorDomain && nsError.code == SCStreamError.Code.userDeclined.rawValue {
                logger.warning("Preview stream stopped: permission not granted")
            } else {
                logger.error("Preview stream stopped with error: \(error.localizedDescription)")
            }
        }
    }
}

// MARK: - SCStreamOutput

extension PreviewService: SCStreamOutput {

    nonisolated func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sampleBuffer.isValid else { return }

        // Check frame status - only process complete frames
        guard let attachmentsArray = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[String: Any]],
              let attachments = attachmentsArray.first,
              let statusRawValue = attachments[SCStreamFrameInfo.status.rawValue] as? Int,
              let status = SCFrameStatus(rawValue: statusRawValue),
              status == .complete else {
            return
        }

        // Convert to NSImage
        guard let image = createImage(from: sampleBuffer) else { return }

        Task { @MainActor in
            // Continuously update the preview image with each new frame
            self.previewImage = image
        }
    }
}
