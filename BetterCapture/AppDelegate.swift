//
//  AppDelegate.swift
//  BetterCapture
//
//  Created by Joshua Sattler on 30.08.26.
//

import AppKit
import KeyboardShortcuts
import OSLog

/// Owns the recorder, registers the global keyboard shortcuts, and handles
/// `bettercapture://` URLs.
///
/// None of this can live on the `MenuBarExtra` scene. SwiftUI only routes external
/// events such as URLs to window-presenting scenes, and the menu bar content is not built
/// until the user first opens the popover, so neither `onOpenURL` nor a `.task` there ever
/// runs at launch. `NSApplicationDelegate` is active from launch onwards, which is why the
/// recorder is owned here: it has to be reachable without the popover ever being opened.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {

    let viewModel = RecorderViewModel()

    private var compactBadge: CompactBadgeCoordinator?

    private var controlServer: ControlServer?

    private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "BetterCapture", category: "AppDelegate")

    func applicationDidFinishLaunching(_ notification: Notification) {
        registerKeyboardShortcuts()

        let compactBadge = CompactBadgeCoordinator(viewModel: viewModel)
        compactBadge.start()
        self.compactBadge = compactBadge

        startControlServer()

        CommandLineToolInstaller.installLink()

        Task {
            await viewModel.selectRememberedDisplay()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        controlServer?.stop()
    }

    /// In the compact layout the `MenuBarExtra` is removed, so hiding the floating
    /// badge closes the last window and SwiftUI would otherwise quit the app
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.scheme == "bettercapture" {
            handle(url)
        }
    }

    // MARK: - Keyboard Shortcuts

    private func registerKeyboardShortcuts() {
        KeyboardShortcuts.onKeyUp(for: .toggleRecording) { [viewModel] in
            Task { @MainActor in
                await viewModel.toggleRecording()
            }
        }

        KeyboardShortcuts.onKeyUp(for: .togglePause) { [viewModel] in
            Task { @MainActor in
                viewModel.togglePause()
            }
        }

        KeyboardShortcuts.onKeyUp(for: .toggleCameraOverlay) { [viewModel] in
            Task { @MainActor in
                await viewModel.toggleCameraOverlay()
            }
        }

        KeyboardShortcuts.onKeyUp(for: .toggleMicrophoneMute) { [viewModel] in
            Task { @MainActor in
                viewModel.toggleMicrophoneMute()
            }
        }

        KeyboardShortcuts.onKeyUp(for: .selectContent) { [viewModel] in
            Task { @MainActor in
                viewModel.presentPicker()
            }
        }

        KeyboardShortcuts.onKeyUp(for: .selectArea) { [viewModel] in
            Task { @MainActor in
                await viewModel.presentAreaSelection()
            }
        }

        logger.info("Registered global keyboard shortcuts")
    }

    // MARK: - Command Line

    /// Always listens, so the command-line tool can tell the app is running even while
    /// command-line control is turned off and explain how to turn it on
    private func startControlServer() {
        guard let bundleID = Bundle.main.bundleIdentifier else { return }

        let server = ControlServer(
            socketPath: ControlProtocol.socketPath(bundleIdentifier: bundleID),
            handler: ControlCommandHandler(
                settings: viewModel.settings,
                notificationService: viewModel.notificationService,
                sessions: viewModel.recordingSessions
            )
        )
        server.start()
        controlServer = server
    }

    // MARK: - URL Scheme

    private func handle(_ url: URL) {
        logger.info("Handling URL: \(url.absoluteString)")

        switch url.host {
        case "toggle", "toggle-copy":
            let copyToClipboard = url.host == "toggle-copy"
            Task {
                if viewModel.isRecording {
                    await viewModel.stopRecording(copyToClipboard: copyToClipboard)
                } else {
                    switch ContentSelectionMode.current {
                    case .pickContent:
                        viewModel.presentPicker()
                    case .selectArea:
                        await viewModel.presentAreaSelection()
                    }
                }
            }
        case "open-recordings":
            let settings = viewModel.settings
            let didStart = settings.startAccessingOutputDirectory()
            defer {
                if didStart {
                    settings.stopAccessingOutputDirectory()
                }
            }
            NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: settings.outputDirectory.path)
        default:
            logger.warning("Unhandled URL host: \(url.host ?? "nil")")
        }
    }
}
