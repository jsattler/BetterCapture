//
//  RecorderViewModel.swift
//  BetterCapture
//
//  Created by Joshua Sattler on 29.01.26.
//

import Foundation
import ScreenCaptureKit
import AppKit
import OSLog
import CoreMedia

/// The main view model managing recording state and coordination between services
@MainActor
@Observable
final class RecorderViewModel {

    // MARK: - Recording State

    enum RecordingState {
        case idle
        case recording
        case paused
        case stopping
    }

    // MARK: - Published Properties

    var state: RecordingState {
        switch currentSession?.state {
        case .recording: .recording
        case .paused: .paused
        case .stopping: .stopping
        case .finished, .failed, nil: .idle
        }
    }
    private(set) var recordingDuration: TimeInterval = 0
    private(set) var lastError: Error?
    private(set) var selectedContentFilter: SCContentFilter?

    /// The source rectangle for area selection (in display points, top-left origin)
    private(set) var selectedSourceRect: CGRect?

    /// The selected area in screen coordinates (bottom-left origin), used for the border frame overlay
    private var selectedScreenRect: CGRect?

    /// The screen on which the area selection was made
    private var selectedScreen: NSScreen?

    /// Whether the current selection is an area selection (as opposed to a picker selection)
    var isAreaSelection: Bool {
        selectedSourceRect != nil
    }

    var isRecording: Bool {
        state == .recording || state == .paused
    }

    var isPaused: Bool {
        state == .paused
    }

    /// Whether the current recording has a microphone track that can be muted
    var canMuteMicrophone: Bool {
        isRecording && currentSession?.recordsMicrophone == true
    }

    var isMicrophoneMuted: Bool {
        isRecording && currentSession?.isMicrophoneMuted == true
    }

    var canStartRecording: Bool {
        selectedContentFilter != nil && state == .idle
    }

    var hasContentSelected: Bool {
        selectedContentFilter != nil
    }

    var formattedDuration: String {
        let hours = Int(recordingDuration) / 3600
        let minutes = (Int(recordingDuration) % 3600) / 60
        let seconds = Int(recordingDuration) % 60

        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        } else {
            return String(format: "%02d:%02d", minutes, seconds)
        }
    }

    /// Whether Presenter Overlay is currently active (camera composited into stream)
    var isPresenterOverlayActive: Bool {
        currentSession?.isPresenterOverlayActive ?? false
    }

    // MARK: - Dependencies

    let settings: SettingsStore
    let audioDeviceService: AudioDeviceService
    let cameraDeviceService: CameraDeviceService
    let previewService: PreviewService
    let notificationService: NotificationService
    let permissionService: PermissionService
    let audioLevelMonitor: AudioLevelMonitor
    /// Every recording, including those started from the command line
    let recordingSessions = RecordingSessionStore()
    private let contentPicker = ContentPicker()
    private let cameraSession = CameraSession()

    private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "BetterCapture", category: "RecorderViewModel")

    // MARK: - Private Properties

    /// The recording started from the menu bar, until it has ended
    private var currentSession: RecordingSession?
    private var recordingTimer: Timer?
    private let areaSelectionOverlay = AreaSelectionOverlay()
    private let selectionBorderFrame = SelectionBorderFrame()
    private let recordingOverlay = RecordingOverlayCoordinator()
    private let cameraOverlay = CameraOverlayCoordinator()

    // MARK: - Initialization

    init(settings: SettingsStore? = nil) {
        let settings = settings ?? SettingsStore()
        self.settings = settings
        self.audioDeviceService = AudioDeviceService()
        self.cameraDeviceService = CameraDeviceService()
        self.previewService = PreviewService()
        self.notificationService = NotificationService(settings: settings)
        self.permissionService = PermissionService()
        self.audioLevelMonitor = AudioLevelMonitor(settings: settings)

        contentPicker.delegate = self
        previewService.delegate = self
    }

    // MARK: - Permission Methods

    /// Requests required permissions on app launch
    /// Only requests microphone permission if microphone capture is enabled
    func requestPermissionsOnLaunch() async {
        await permissionService.requestPermissions(
            includeMicrophone: settings.captureMicrophone,
            includeCamera: settings.presenterOverlayMode != .off
        )
    }

    /// Refreshes the current permission states
    func refreshPermissions() {
        permissionService.updatePermissionStates()
    }

    // MARK: - Public Methods

    /// Toggles the recording state. If no content is selected, triggers the appropriate
    /// selection flow based on the user's content selection mode preference.
    func toggleRecording() async {
        if isRecording {
            await stopRecording()
        } else if hasContentSelected {
            await startRecording()
        } else {
            // No content selected — trigger selection based on the user's preferred mode
            switch ContentSelectionMode.current {
            case .pickContent:
                presentPicker()
            case .selectArea:
                await presentAreaSelection()
            }
        }
    }

    /// Pauses or resumes the active recording without stopping the capture stream.
    func togglePause() {
        switch state {
        case .recording:
            pauseRecording()
        case .paused:
            resumeRecording()
        case .idle, .stopping:
            return
        }
    }

    private func pauseRecording() {
        currentSession?.pause()
        updateRecordingDuration()
    }

    private func resumeRecording() {
        currentSession?.resume()
        updateRecordingDuration()
    }

    /// Mutes or unmutes the microphone in the active recording, without changing the setting
    /// for the next one.
    func toggleMicrophoneMute() {
        guard canMuteMicrophone, let currentSession else { return }
        currentSession.setMicrophoneMuted(!currentSession.isMicrophoneMuted)
    }

    /// Presents the system content sharing picker
    func presentPicker() {
        contentPicker.present()
    }

    /// Presents the area selection overlay on the display under the cursor
    func presentAreaSelection() async {
        // Dismiss any existing border frame so it doesn't overlap the selection overlay
        selectionBorderFrame.dismiss()

        guard let result = await areaSelectionOverlay.present() else {
            logger.info("Area selection cancelled")
            return
        }

        // Show the border frame immediately so the user sees the selection outline
        selectionBorderFrame.show(screenRect: result.screenRect)

        // Find the corresponding SCDisplay for the selected screen
        do {
            let content = try await SCShareableContent.current
            let screenNumber = result.screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID

            guard let display = content.displays.first(where: { $0.displayID == screenNumber }) else {
                logger.error("Could not find SCDisplay for selected screen")
                return
            }

            // Create a content filter for the full display
            let filter = SCContentFilter(display: display, excludingWindows: [])

            // Convert screen rect (NSScreen coordinates, bottom-left origin) to
            // sourceRect (display coordinates, top-left origin)
            let displayHeight = CGFloat(display.height)
            let screenOrigin = result.screen.frame.origin

            let localX = result.screenRect.origin.x - screenOrigin.x
            let localY = result.screenRect.origin.y - screenOrigin.y

            // Flip Y: NSScreen has origin at bottom-left, sourceRect uses top-left
            let flippedY = displayHeight - localY - result.screenRect.height

            // Snap dimensions to even pixel counts for codec compatibility
            let scale = result.screen.backingScaleFactor
            let pixelWidth = result.screenRect.width * scale
            let pixelHeight = result.screenRect.height * scale
            let evenPixelWidth = ceil(pixelWidth / 2) * 2
            let evenPixelHeight = ceil(pixelHeight / 2) * 2

            let sourceRect = CGRect(
                x: localX,
                y: flippedY,
                width: evenPixelWidth / scale,
                height: evenPixelHeight / scale
            )

            // Store the area selection, replacing any picker selection (mutually exclusive)
            selectedSourceRect = sourceRect
            selectedScreenRect = result.screenRect
            selectedScreen = result.screen
            selectedContentFilter = filter

            logger.info("Area selected: sourceRect=\(sourceRect.debugDescription), display=\(display.displayID)")

            // Update preview with the display filter and source rect
            await previewService.setContentFilter(filter, sourceRect: sourceRect)

            // Show the recording overlay on the screen where the area was selected
            recordingOverlay.show(viewModel: self, screen: selectedScreen)

            await updateCameraOverlay()

        } catch {
            selectionBorderFrame.dismiss()
            logger.error("Failed to get shareable content for area selection: \(error.localizedDescription)")
        }
    }

    /// Starts a new recording session
    func startRecording() async {
        guard canStartRecording, let filter = selectedContentFilter else {
            logger.warning("Cannot start recording: no content selected or already recording")
            return
        }

        // Dismiss the recording overlay if it's still visible
        recordingOverlay.dismiss()

        let session = RecordingSession(
            id: recordingSessions.makeID(),
            name: nil,
            target: targetDescription(for: filter),
            settings: settings,
            notificationService: notificationService,
            audioLevelMeter: audioLevelMonitor.meter
        )
        currentSession = session
        lastError = nil
        recordingDuration = 0

        do {
            logger.info("Starting recording sequence...")

            // Stop any active live preview before starting recording
            logger.info("Stopping any active live preview...")
            await previewService.stopPreview()
            logger.info("Live preview stopped")

            // Release the microphone and system audio the sound indicators use while idle
            await audioLevelMonitor.recordingWillStart()

            // The border is drawn here rather than by the session, since it's shown from selection onwards
            try await session.start(
                filter: filter,
                sourceRect: selectedSourceRect,
                screen: nil,
                durationSeconds: nil
            ) {
                try await self.startCamera()
            }
        } catch {
            await startDidFail(with: error)
            return
        }

        recordingSessions.add(session)

        // Re-show the area selection border now that capture has started
        if isAreaSelection, let screenRect = selectedScreenRect {
            selectionBorderFrame.show(screenRect: screenRect)
        }

        startTimer()

        // The recording can also end on its own or from the command line
        Task { [weak self] in
            await session.waitUntilEnded()
            self?.sessionDidEnd(session)
        }

        logger.info("Recording \(session.id) started")
    }

    private func startDidFail(with error: Error) async {
        currentSession = nil
        lastError = error
        cameraSession.stop()
        cameraOverlay.dismiss()
        selectionBorderFrame.dismiss()
        audioLevelMonitor.recordingDidStop()

        // lastError has no UI representation, so every start failure has to be surfaced
        // as a notification - otherwise the record button silently does nothing.
        notificationService.sendRecordingStartFailedNotification(error: error)

        // The selection points at a display that is gone, so drop it. The next recording
        // attempt then opens the picker instead of failing the same way again.
        if error as? CaptureError == .selectedDisplayDisconnected {
            await clearSelection()
        }

        logger.error("Failed to start recording: \(error.localizedDescription)")
    }

    /// Stops the current recording session
    func stopRecording(copyToClipboard: Bool = false) async {
        guard isRecording, let session = currentSession else { return }

        stopTimer()
        selectionBorderFrame.dismiss()

        await session.stop(copyToClipboard: copyToClipboard)
        sessionDidEnd(session)
    }

    /// Cleans up after the menu bar recording ended, however it ended
    private func sessionDidEnd(_ session: RecordingSession) {
        guard currentSession === session else { return }

        currentSession = nil
        lastError = session.error
        stopTimer()
        recordingDuration = 0
        selectionBorderFrame.dismiss()
        cameraSession.stop()
        cameraOverlay.dismiss()

        // Resumes the idle sound indicators
        audioLevelMonitor.recordingDidStop()
    }

    /// Resets the capture selection, including the display remembered for the next launch
    func resetSelection() async {
        settings.rememberedDisplayUUID = nil
        await clearSelection()
    }

    /// Clears the capture selection, removing the border frame and clearing state
    private func clearSelection() async {
        selectedSourceRect = nil
        selectedScreenRect = nil
        selectedScreen = nil
        selectedContentFilter = nil
        selectionBorderFrame.dismiss()
        recordingOverlay.dismiss()
        cameraOverlay.dismiss()
        await previewService.stopPreview()
        previewService.clearPreview()
    }

    /// Starts the live preview stream (call when menu bar window opens)
    func startPreview() async {
        guard !isRecording else { return }
        await previewService.startPreview()
    }

    /// Stops the live preview stream (call when menu bar window closes)
    func stopPreview() async {
        await previewService.stopPreview()
    }

    // MARK: - Timer Management

    private func startTimer() {
        recordingTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.updateRecordingDuration()
            }
        }
    }

    private func updateRecordingDuration() {
        guard let currentSession else { return }
        recordingDuration = currentSession.duration
    }

    private func stopTimer() {
        recordingTimer?.invalidate()
        recordingTimer = nil
    }

    // MARK: - Helper Methods

    /// What is recorded, in words, see ``RecordingInfo/target``
    private func targetDescription(for filter: SCContentFilter) -> String {
        let displayID = filter.includedDisplays.first.map { String($0.displayID) } ?? "unknown"

        switch CaptureFilterStyle(filter) {
        case .display:
            guard let rect = selectedSourceRect else { return "display \(displayID)" }
            return "area \(Int(rect.minX)),\(Int(rect.minY)),\(Int(rect.width)),\(Int(rect.height)) of display \(displayID)"
        case .window:
            let window = filter.includedWindows.first
            return "window \(window.map { String($0.windowID) } ?? "unknown") \"\(window?.title ?? "")\""
        case .application:
            return "app \(filter.includedApplications.map(\.bundleIdentifier).joined(separator: ", "))"
        case .unknown:
            return "selected content"
        }
    }
}

// MARK: - ContentPickerDelegate

extension RecorderViewModel: ContentPickerDelegate {

    func contentPicker(_ picker: ContentPicker, didSelect filter: SCContentFilter) {
        // Clear any area selection (picker and area selections are mutually exclusive)
        selectedSourceRect = nil
        selectedScreenRect = nil
        selectedScreen = nil
        selectionBorderFrame.dismiss()

        selectedContentFilter = filter
        rememberDisplay(of: filter)
        logger.info("Content filter updated")

        // Capture a static thumbnail for the preview
        Task {
            await previewService.setContentFilter(filter)
        }

        // Show the recording overlay. For picker selections there is no stored screen
        // (selectedScreen is nil), so the overlay positions itself below the status item.
        recordingOverlay.show(viewModel: self, screen: selectedScreen)

        Task {
            await updateCameraOverlay()
        }
    }

    func contentPickerDidCancel(_ picker: ContentPicker) {
        logger.info("Picker was cancelled, clearing selection and preview")

        // Clear the selected content filter
        selectedContentFilter = nil

        // Dismiss the overlays if they were shown after a previous selection
        recordingOverlay.dismiss()
        cameraOverlay.dismiss()

        // Stop and clear the preview
        Task {
            await previewService.stopPreview()
            previewService.clearPreview()
        }
    }
}

// MARK: - Remembered Display

extension RecorderViewModel {

    /// Selects the display that was picked last, so a recording can start right after launch.
    ///
    /// Unlike a pick, this shows no overlay and captures no thumbnail, so neither the camera nor
    /// the screen recording indicator turns on before a recording starts.
    func selectRememberedDisplay() async {
        guard settings.rememberedDisplayUUID != nil,
              ContentSelectionMode.current == .pickContent,
              permissionService.screenRecordingState == .granted,
              let displays = try? await SCShareableContent.current.displays else { return }

        let displayID = RememberedDisplay.displayID(
            rememberedUUID: settings.rememberedDisplayUUID,
            among: displays.map { .init(id: $0.displayID, uuid: RememberedDisplay.uuid(of: $0.displayID)) }
        )

        // Something may have been picked in the meantime
        guard !hasContentSelected, let display = displays.first(where: { $0.displayID == displayID }) else { return }

        let filter = SCContentFilter(display: display, excludingWindows: [])
        selectedContentFilter = filter
        await previewService.setContentFilter(filter, capturesThumbnail: false)
        logger.info("Selected the remembered display \(display.displayID)")
    }

    /// Remembers a picked display. Windows and apps may be gone after a restart, so picking one
    /// only forgets the display.
    private func rememberDisplay(of filter: SCContentFilter) {
        settings.rememberedDisplayUUID = RememberedDisplay.uuid(
            forPicked: CaptureFilterStyle(filter), displayID: filter.includedDisplays.first?.displayID)
    }
}

// MARK: - PreviewServiceDelegate

extension RecorderViewModel: PreviewServiceDelegate {

    func previewServiceDidStopByUser(_ service: PreviewService) {
        logger.info("User stopped sharing via system UI, clearing selection")

        // Clear the selection
        selectedContentFilter = nil
        cameraOverlay.dismiss()

        contentPicker.deactivate()
    }
}

// MARK: - Presenter Overlay

extension RecorderViewModel {

    /// Whether BetterCapture's camera overlay can be turned on or off right now.
    ///
    /// It takes selected content the overlay is recorded with. The system overlay is left alone,
    /// as it needs the camera to be running before the recording starts.
    var canToggleCameraOverlay: Bool {
        settings.presenterOverlayMode != .system && cameraOverlayArea() != nil
    }

    /// Whether BetterCapture's camera overlay is on screen, or about to be while the camera starts.
    ///
    /// The mode can't tell: the overlay is removed when a recording ends, and comes back with the
    /// next selection or recording.
    var isCameraOverlayShown: Bool {
        cameraOverlay.isActive
    }

    /// Turns BetterCapture's camera overlay on or off, also during a recording.
    ///
    /// The overlay is a window inside the captured area, so the recording itself isn't touched.
    func toggleCameraOverlay() async {
        guard canToggleCameraOverlay else { return }

        if isCameraOverlayShown {
            settings.presenterOverlayMode = .off
            cameraOverlay.turnOff()
            return
        }

        guard await permissionService.requestCameraPermission() else {
            permissionService.openCameraSettings()
            return
        }

        settings.presenterOverlayMode = .app
        await updateCameraOverlay()
    }

    /// Starts the camera for the chosen Presenter Overlay mode.
    ///
    /// The camera has to be running before the SCStream starts: for the system Presenter
    /// Overlay so the system detects it, for BetterCapture's overlay so its window is on
    /// screen. That is earlier than the engine's own permission checks, so camera access
    /// is verified here instead.
    private func startCamera() async throws {
        guard settings.presenterOverlayMode != .off else { return }

        guard await permissionService.requestCameraPermission() else {
            throw CaptureError.cameraPermissionDenied
        }

        if settings.presenterOverlayMode == .system {
            await cameraSession.start(deviceID: settings.selectedCameraID)
        } else {
            await updateCameraOverlay()
        }
    }

    /// Shows BetterCapture's camera overlay over the selected content, or removes it when it
    /// isn't used or wouldn't be recorded.
    private func updateCameraOverlay() async {
        guard settings.presenterOverlayMode == .app, let area = cameraOverlayArea() else {
            cameraOverlay.dismiss()
            return
        }

        await cameraOverlay.show(viewModel: self, in: area)
    }

    /// The screen area in which the camera overlay is recorded, in screen coordinates.
    ///
    /// Window and application captures only record the selected windows, so they have none.
    private func cameraOverlayArea() -> CGRect? {
        if let selectedScreenRect {
            return selectedScreenRect
        }

        guard let filter = selectedContentFilter,
              CaptureFilterStyle(filter) == .display,
              let displayID = filter.includedDisplays.first?.displayID else {
            return nil
        }

        let screen = NSScreen.screens.first {
            $0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID == displayID
        }
        return screen?.visibleFrame
    }
}
