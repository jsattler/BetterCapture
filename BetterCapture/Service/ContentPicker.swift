//
//  ContentPicker.swift
//  BetterCapture
//
//  Created by Joshua Sattler on 18.12.26.
//

import Foundation
import OSLog
import ScreenCaptureKit

/// Delegate protocol for receiving content picker events
@MainActor
protocol ContentPickerDelegate: AnyObject {
    func contentPicker(_ picker: ContentPicker, didSelect filter: SCContentFilter)
    func contentPickerDidCancel(_ picker: ContentPicker)
}

/// Lets the user choose what to record with the system content sharing picker
@MainActor
final class ContentPicker: NSObject {

    weak var delegate: ContentPickerDelegate?

    private let picker = SCContentSharingPicker.shared

    private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "BetterCapture", category: "ContentPicker")

    override init() {
        super.init()
        picker.add(self)
        // Don't activate picker at startup to avoid triggering camera indicator
        // It will be activated when present() is called

        var config = SCContentSharingPickerConfiguration()
        config.allowsChangingSelectedContent = true

        // Enable all picker modes including display selection
        config.allowedPickerModes = [.singleDisplay, .singleWindow, .singleApplication]

        // Exclude this app from capture
        if let bundleID = Bundle.main.bundleIdentifier {
            config.excludedBundleIDs = [bundleID]
        }

        picker.defaultConfiguration = config
    }

    /// Presents the system content sharing picker
    /// - Note: The picker window should appear above all other windows, but may sometimes
    ///         appear behind the menu bar popover depending on window levels. If this occurs,
    ///         the user can click outside the menu bar to dismiss it before presenting the picker.
    func present() {
        // Activate picker when it's actually needed
        picker.isActive = true
        picker.present()
    }

    /// Deactivates the content sharing picker to remove camera indicator
    func deactivate() {
        picker.isActive = false
        logger.info("Picker deactivated")
    }

    deinit {
        picker.remove(self)
    }
}

// MARK: - SCContentSharingPickerObserver

extension ContentPicker: SCContentSharingPickerObserver {

    nonisolated func contentSharingPicker(_ picker: SCContentSharingPicker, didUpdateWith filter: SCContentFilter, for stream: SCStream?) {
        Task { @MainActor in
            self.delegate?.contentPicker(self, didSelect: filter)
            logger.info("Content filter updated from picker")

            // Deactivate picker after content selection to remove camera indicator
            picker.isActive = false
        }
    }

    nonisolated func contentSharingPicker(_ picker: SCContentSharingPicker, didCancelFor stream: SCStream?) {
        Task { @MainActor in
            // Called when the picker is cancelled or "Stop Sharing" is clicked
            self.delegate?.contentPickerDidCancel(self)
            logger.info("Picker cancelled")

            // Deactivate picker after cancellation to remove camera indicator
            picker.isActive = false
        }
    }

    nonisolated func contentSharingPickerStartDidFailWithError(_ error: any Error) {
        Task { @MainActor in
            logger.error("Picker failed to start: \(error.localizedDescription)")
        }
    }
}
