//
//  PresenterOverlayMode.swift
//  BetterCapture
//

import Foundation

/// How the camera is added to a recording
enum PresenterOverlayMode: String, CaseIterable, Identifiable {
    /// No camera
    case off
    /// The macOS Presenter Overlay, turned on from the Video menu bar item
    case system
    /// BetterCapture's own camera overlay, a floating window that is recorded with the screen
    case app

    var id: String { rawValue }

    var label: String {
        switch self {
        case .off: String(localized: "Off")
        case .system: String(localized: "System")
        case .app: String(localized: "App")
        }
    }
}
