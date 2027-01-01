//
//  CameraOverlayCoordinatorTests.swift
//  BetterCaptureTests
//

import AppKit
import AVFoundation
import Testing
@testable import BetterCapture

/// Serialized, as the tests find the overlay in the app's window list
@MainActor
@Suite(.serialized)
struct CameraOverlayCoordinatorTests {

    private let viewModel = RecorderViewModel()
    private let camera = FakeCameraSession()
    private let coordinator: CameraOverlayCoordinator
    private let display = CGRect(x: 0, y: 0, width: 1440, height: 900)

    init() throws {
        let suiteName = "com.sattlerjoshua.BetterCaptureTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        coordinator = CameraOverlayCoordinator(cameraSession: camera, defaults: defaults)
    }

    /// The camera windows on screen
    private var cameraWindows: [NSWindow] {
        NSApplication.shared.windows.filter {
            $0.isVisible && $0.title == ContentFilterRules.cameraOverlayWindowTitle
        }
    }

    /// Drags the overlay, which moves the controls panel the camera window is attached to
    private func drag(by offset: CGVector) throws {
        let controls = try #require(cameraWindows.first?.parent)
        let origin = controls.frame.origin
        controls.setFrameOrigin(CGPoint(x: origin.x + offset.dx, y: origin.y + offset.dy))
    }

    @Test func turningOffRemovesWindowAndStopsCamera() async {
        await coordinator.show(viewModel: viewModel, in: display)
        #expect(cameraWindows.count == 1)
        #expect(camera.isRunning)

        coordinator.turnOff()
        #expect(cameraWindows.isEmpty)
        #expect(!camera.isRunning)
    }

    /// The button follows this, so it must match what's on screen
    @Test func isActiveWhileOverlayIsShown() async {
        #expect(!coordinator.isActive)

        await coordinator.show(viewModel: viewModel, in: display)
        #expect(coordinator.isActive)

        // Like at the end of a recording, which leaves the mode as it is
        coordinator.dismiss()
        #expect(!coordinator.isActive)
    }

    @Test func isNotActiveWhenNoCameraStarts() async {
        camera.hasDevice = false
        await coordinator.show(viewModel: viewModel, in: display)
        #expect(!coordinator.isActive)
        #expect(cameraWindows.isEmpty)
    }

    @Test func comesBackAtSamePlaceEvenPartlyOutsideArea() async throws {
        await coordinator.show(viewModel: viewModel, in: display)
        try drag(by: CGVector(dx: 100, dy: 300))
        let frame = try #require(cameraWindows.first?.frame)
        #expect(!display.contains(frame))

        coordinator.turnOff()
        await coordinator.show(viewModel: viewModel, in: display)
        #expect(cameraWindows.first?.frame == frame)
        coordinator.dismiss()
    }

    @Test func movesIntoNewAreaAfterTurningOff() async throws {
        await coordinator.show(viewModel: viewModel, in: display)
        coordinator.turnOff()

        let area = CGRect(x: 100, y: 100, width: 600, height: 500)
        await coordinator.show(viewModel: viewModel, in: area)
        let frame = try #require(cameraWindows.first?.frame)
        #expect(area.contains(frame))
        coordinator.dismiss()
    }

    @Test func showsOneWindowWhenToggledWhileCameraStarts() async {
        camera.startsSlowly = true
        let first = Task { await coordinator.show(viewModel: viewModel, in: display) }
        await camera.waitForStart(number: 1)
        coordinator.turnOff()
        let second = Task { await coordinator.show(viewModel: viewModel, in: display) }
        await camera.waitForStart(number: 2)

        camera.finishStarting()
        await first.value
        await second.value
        #expect(cameraWindows.count == 1)

        coordinator.turnOff()
        #expect(cameraWindows.isEmpty)
        #expect(!camera.isRunning)
    }

    @Test func staysOffWhenTurnedOffWhileCameraStarts() async {
        camera.startsSlowly = true
        let show = Task { await coordinator.show(viewModel: viewModel, in: display) }
        await camera.waitForStart(number: 1)
        #expect(coordinator.isActive)
        coordinator.turnOff()
        #expect(!coordinator.isActive)

        camera.finishStarting()
        await show.value
        #expect(cameraWindows.isEmpty)
        #expect(!camera.isRunning)
    }
}

/// Stands in for the camera, with a session that has no device
private final class FakeCameraSession: CameraSession {

    /// Holds back `start` until ``finishStarting()``, like a real camera
    var startsSlowly = false
    var hasDevice = true
    var isRunning: Bool { fakeSession != nil }

    private var fakeSession: AVCaptureSession?
    private var startCount = 0
    private var pendingStarts: [CheckedContinuation<Void, Never>] = []

    override var captureSession: AVCaptureSession? { fakeSession }

    override func start(deviceID: String? = nil) async {
        guard hasDevice, fakeSession == nil else { return }
        fakeSession = AVCaptureSession()
        startCount += 1

        guard startsSlowly else { return }
        await withCheckedContinuation { pendingStarts.append($0) }
    }

    override func stop() {
        fakeSession = nil
    }

    func waitForStart(number: Int) async {
        while startCount < number {
            await Task.yield()
        }
    }

    func finishStarting() {
        pendingStarts.forEach { $0.resume() }
        pendingStarts = []
    }
}
