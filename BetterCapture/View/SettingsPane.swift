//
//  SettingsPane.swift
//  BetterCapture
//

import SwiftUI

/// The panes listed in the settings sidebar
enum SettingsPane: String, CaseIterable, Identifiable {
    case general = "General"
    case video = "Video"
    case presenterOverlay = "Presenter Overlay"
    case audio = "Audio"
    case shortcuts = "Shortcuts"
    case commandLine = "Command Line"

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .general: "General"
        case .video: "Video"
        case .presenterOverlay: "Presenter Overlay"
        case .audio: "Audio"
        case .shortcuts: "Shortcuts"
        case .commandLine: "Command Line"
        }
    }

    var systemImage: String {
        switch self {
        case .general: "gearshape.fill"
        case .video: "video.fill"
        case .presenterOverlay: "person.crop.square.fill"
        case .audio: "waveform"
        case .shortcuts: "command"
        case .commandLine: "terminal.fill"
        }
    }

    var tint: Color {
        switch self {
        case .general: .gray
        case .video: .blue
        case .presenterOverlay: .orange
        case .audio: .pink
        case .shortcuts: .indigo
        case .commandLine: .teal
        }
    }
}
