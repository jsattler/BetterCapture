//
//  RecordingSessionTests.swift
//  BetterCaptureTests
//
//  Created by Joshua Sattler on 18.12.26.
//

import Foundation
import ScreenCaptureKit
import Testing
@testable import BetterCapture

@MainActor
struct RecordingSessionTests {

    private struct StartError: Error {}

    private let outputDirectory: URL
    private let settings: SettingsStore

    init() throws {
        outputDirectory = URL.temporaryDirectory.appending(path: "RecordingSessionTests-\(UUID())")
        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)

        let defaults = try #require(UserDefaults(suiteName: "RecordingSessionTests.\(UUID())"))
        settings = SettingsStore(defaults: defaults)
        settings.setCustomOutputDirectory(outputDirectory)
    }

    private func makeSession() -> RecordingSession {
        RecordingSession(
            id: "abc",
            name: "demo",
            target: "display 1",
            settings: settings,
            notificationService: NotificationService(settings: settings)
        )
    }

    @Test func startFailureEndsTheSessionWithoutLeavingAFile() async throws {
        let session = makeSession()

        await #expect(throws: StartError.self) {
            try await session.start(
                filter: SCContentFilter(),
                sourceRect: nil,
                screen: nil,
                durationSeconds: nil
            ) {
                throw StartError()
            }
        }

        #expect(session.state == .failed)
        #expect(session.hasEnded)
        #expect(!session.isActive)
        #expect(session.error != nil)
        #expect(session.info.error != nil)
        #expect(try FileManager.default.contentsOfDirectory(atPath: outputDirectory.path(percentEncoded: false)).isEmpty)
    }

    @Test func stopAfterStartFailureKeepsTheFailure() async {
        let session = makeSession()
        try? await session.start(
            filter: SCContentFilter(),
            sourceRect: nil,
            screen: nil,
            durationSeconds: nil
        ) {
            throw StartError()
        }

        await session.stop()

        #expect(session.state == .failed)
    }

    @Test func pauseAndResumeSwitchState() {
        let session = makeSession()

        session.pause()
        #expect(session.state == .paused)
        #expect(session.isActive)

        session.pause()
        #expect(session.state == .paused)

        session.resume()
        #expect(session.state == .recording)
    }

    @Test func recordingWithoutMicrophoneCannotBeMuted() async {
        let session = makeSession()
        #expect(!session.recordsMicrophone)

        await session.setMicrophoneMuted(true)
        #expect(!session.isMicrophoneMuted)
    }

    @Test func durationStopsWhilePaused() async throws {
        let session = makeSession()

        session.pause()
        let pausedDuration = session.duration
        try await Task.sleep(for: .milliseconds(50))

        #expect(session.duration == pausedDuration)
    }

    @Test func infoDescribesTheSession() {
        let info = makeSession().info

        #expect(info.id == "abc")
        #expect(info.name == "demo")
        #expect(info.target == "display 1")
        #expect(info.state == .recording)
    }
}
