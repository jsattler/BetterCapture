//
//  RecorderViewModelTests.swift
//  BetterCaptureTests
//
//  Created by Joshua Sattler on 28.03.26.
//

import Foundation
import Testing
@testable import BetterCapture

/// Tests for RecorderViewModel's pure derived state and formatting.
///
/// These test the computed properties and initial state without
/// triggering any ScreenCaptureKit or system interactions.
@MainActor
struct RecorderViewModelTests {

    // MARK: - formattedDuration

    @Test func formattedDurationAtZero() {
        let viewModel = RecorderViewModel()
        #expect(viewModel.formattedDuration == "00:00")
    }

    // MARK: - Initial State

    @Test func initialStateIsIdle() {
        let viewModel = RecorderViewModel()
        #expect(viewModel.isRecording == false)
    }

    @Test func cannotStartRecordingWithoutContentFilter() {
        let viewModel = RecorderViewModel()
        #expect(viewModel.canStartRecording == false)
    }

    @Test func hasNoContentSelectedByDefault() {
        let viewModel = RecorderViewModel()
        #expect(viewModel.hasContentSelected == false)
    }

    @Test func resettingTheSelectionForgetsTheDisplay() async throws {
        let viewModel = try makeIsolatedViewModel()
        viewModel.settings.rememberedDisplayUUID = "display"

        await viewModel.resetSelection()
        #expect(viewModel.settings.rememberedDisplayUUID == nil)
    }

    @Test func selectsNothingAtLaunchWithoutARememberedDisplay() async throws {
        let viewModel = try makeIsolatedViewModel()

        await viewModel.selectRememberedDisplay()
        #expect(viewModel.hasContentSelected == false)
    }

    @Test func isNotAreaSelectionByDefault() {
        let viewModel = RecorderViewModel()
        #expect(viewModel.isAreaSelection == false)
    }

    @Test func presenterOverlayInactiveByDefault() {
        let viewModel = RecorderViewModel()
        #expect(viewModel.isPresenterOverlayActive == false)
    }

    @Test func cameraOverlayStaysAsIsWithoutContent() async {
        let viewModel = RecorderViewModel()
        let mode = viewModel.settings.presenterOverlayMode
        #expect(viewModel.canToggleCameraOverlay == false)

        await viewModel.toggleCameraOverlay()
        #expect(viewModel.settings.presenterOverlayMode == mode)
    }

    @Test func microphoneCannotBeMutedWithoutRecording() {
        let viewModel = RecorderViewModel()
        #expect(viewModel.canMuteMicrophone == false)

        viewModel.toggleMicrophoneMute()
        #expect(viewModel.isMicrophoneMuted == false)
    }

    @Test func lastErrorIsNilByDefault() {
        let viewModel = RecorderViewModel()
        #expect(viewModel.lastError == nil)
    }

    @Test func recordingDurationIsZeroByDefault() {
        let viewModel = RecorderViewModel()
        #expect(viewModel.recordingDuration == 0)
    }

    // MARK: - Helpers

    /// A view model with its own settings, for tests that change them
    private func makeIsolatedViewModel() throws -> RecorderViewModel {
        let suiteName = "com.sattlerjoshua.BetterCaptureTests.\(UUID().uuidString)"
        return RecorderViewModel(settings: SettingsStore(defaults: try #require(UserDefaults(suiteName: suiteName))))
    }
}
