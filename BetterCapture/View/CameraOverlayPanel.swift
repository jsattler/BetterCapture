//
//  CameraOverlayPanel.swift
//  BetterCapture
//

import AppKit
import SwiftUI

// MARK: - Panel

/// A borderless, non-activating, transparent floating panel for the camera overlay.
private final class CameraOverlayNSPanel: NSPanel {
    init() {
        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .floating
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    }

    override var canBecomeKey: Bool { true }
}

// MARK: - Coordinator

/// Shows BetterCapture's camera overlay over the captured content.
///
/// The overlay is made of two panels:
/// - the camera panel, which is recorded like any other window
/// - the controls panel on top of it, which handles moving, resizing and the hover
///   controls, and is kept out of recordings. It's a bit larger than the camera panel,
///   so the resize area can reach beyond the overlay's outline.
///
/// The camera panel is a child of the controls panel, so dragging moves both.
@MainActor
@Observable
final class CameraOverlayCoordinator: NSObject, NSWindowDelegate {

    /// The `UserDefaults` key for the overlay's last frame
    private static let frameKey = "cameraOverlayFrame"

    private let cameraSession: CameraSession
    private let defaults: UserDefaults
    @ObservationIgnored private var controlsPanel: CameraOverlayNSPanel?
    @ObservationIgnored private var cameraPanel: CameraOverlayNSPanel?
    /// Provides the voice level while the overlay is shown
    @ObservationIgnored private var audioLevelMonitor: AudioLevelMonitor?
    /// Whether the overlay is shown or about to be, while the camera starts
    private(set) var isActive = false
    /// The frame and mouse location when a resize started
    @ObservationIgnored private var resizeStart: (frame: CGRect, mouseLocation: CGPoint)?
    /// The captured area the overlay was last shown in
    @ObservationIgnored private var area: CGRect?
    /// Where the overlay was when it was turned off, and in which area
    @ObservationIgnored private var frameWhenTurnedOff: (frame: CGRect, area: CGRect)?

    init(cameraSession: CameraSession? = nil, defaults: UserDefaults = .standard) {
        self.cameraSession = cameraSession ?? CameraSession()
        self.defaults = defaults
    }

    /// Shows the overlay within the captured area, or moves it there if it's already shown.
    /// - Parameters:
    ///   - viewModel: The recorder, for the hover controls and the settings
    ///   - area: The captured area in screen coordinates
    func show(viewModel: RecorderViewModel, in area: CGRect) async {
        if let overlayFrame {
            self.area = area
            setFrame(CameraOverlayGeometry.initialFrame(saved: overlayFrame, in: area))
            return
        }

        guard !isActive else { return }
        isActive = true

        await cameraSession.start(deviceID: viewModel.settings.selectedCameraID)

        // Dismissed while the camera was starting, or no camera could be started
        guard isActive, let session = cameraSession.captureSession else {
            isActive = false
            cameraSession.stop()
            return
        }

        // Turned off and on again while the camera was starting, so an earlier call already showed it
        guard controlsPanel == nil else { return }

        let cameraPanel = CameraOverlayNSPanel()
        // The title lets the content filter keep this window when BetterCapture is hidden
        cameraPanel.title = ContentFilterRules.cameraOverlayWindowTitle
        cameraPanel.ignoresMouseEvents = true
        cameraPanel.contentView = makeHostingView(
            CameraOverlayView(session: session, settings: viewModel.settings)
        )

        let controlsPanel = CameraOverlayNSPanel()
        controlsPanel.sharingType = .none
        // Receive clicks on the transparent parts too, so the whole overlay can be dragged
        controlsPanel.ignoresMouseEvents = false
        controlsPanel.contentView = makeHostingView(
            CameraOverlayControlsView(viewModel: viewModel) { [weak self] in
                self?.resize(shape: viewModel.settings.presenterOverlayShape)
            } onResizeEnd: { [weak self] in
                self?.endResize()
            }
        )

        self.cameraPanel = cameraPanel
        self.controlsPanel = controlsPanel

        self.area = area
        setFrame(startFrame(in: area))
        frameWhenTurnedOff = nil

        controlsPanel.orderFrontRegardless()
        controlsPanel.addChildWindow(cameraPanel, ordered: .below)
        controlsPanel.delegate = self

        audioLevelMonitor = viewModel.audioLevelMonitor
        audioLevelMonitor?.beginMonitoringRecordings()
    }

    /// Removes the overlay like ``dismiss()``, but brings it back at exactly the same place when
    /// it's shown in the same area again, even if it was dragged partly out of that area.
    func turnOff() {
        if let overlayFrame, let area {
            frameWhenTurnedOff = (overlayFrame, area)
        }
        dismiss()
    }

    /// Removes the overlay and stops the camera.
    func dismiss() {
        isActive = false
        resizeStart = nil

        if let controlsPanel, let cameraPanel {
            controlsPanel.removeChildWindow(cameraPanel)
        }
        controlsPanel?.orderOut(nil)
        cameraPanel?.orderOut(nil)
        controlsPanel = nil
        cameraPanel = nil
        audioLevelMonitor?.endMonitoringRecordings()
        audioLevelMonitor = nil

        cameraSession.stop()
    }

    // MARK: - Resizing

    private func resize(shape: PresenterOverlayShape) {
        guard let overlayFrame else { return }

        // Screen coordinates, as the view resizes under the mouse during the drag
        let mouseLocation = NSEvent.mouseLocation
        let start = resizeStart ?? (overlayFrame, mouseLocation)
        resizeStart = start

        setFrame(CameraOverlayGeometry.resizedFrame(
            start.frame,
            shape: shape,
            from: start.mouseLocation,
            to: mouseLocation
        ))
    }

    private func endResize() {
        resizeStart = nil
        saveFrame()
    }

    /// The camera's frame, derived from the controls panel as that's the one being dragged
    private var overlayFrame: CGRect? {
        let inset = CameraOverlayGeometry.resizeHandleInset
        return controlsPanel?.frame.insetBy(dx: inset, dy: inset)
    }

    /// The frame the overlay appears at
    private func startFrame(in area: CGRect) -> CGRect {
        if let frameWhenTurnedOff, frameWhenTurnedOff.area == area {
            return frameWhenTurnedOff.frame
        }
        let savedFrame = defaults.string(forKey: Self.frameKey).map(NSRectFromString)
        return CameraOverlayGeometry.initialFrame(saved: savedFrame, in: area)
    }

    private func setFrame(_ frame: CGRect) {
        let inset = CameraOverlayGeometry.resizeHandleInset
        controlsPanel?.setFrame(frame.insetBy(dx: -inset, dy: -inset), display: true)
        cameraPanel?.setFrame(frame, display: true)
    }

    // MARK: - NSWindowDelegate

    func windowDidMove(_ notification: Notification) {
        // Resizing moves the panel too, so wait until it ends
        guard resizeStart == nil else { return }
        saveFrame()
    }

    private func saveFrame() {
        guard let overlayFrame else { return }
        defaults.set(NSStringFromRect(overlayFrame), forKey: Self.frameKey)
    }

    // MARK: - Helpers

    /// A hosting view that follows the panel's size instead of dictating it
    private func makeHostingView(_ rootView: some View) -> NSView {
        let hostingView = NSHostingView(rootView: rootView)
        hostingView.sizingOptions = []
        return hostingView
    }
}
