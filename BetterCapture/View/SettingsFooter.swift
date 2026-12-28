//
//  SettingsFooter.swift
//  BetterCapture
//

import SwiftUI

/// A settings section footer with a leading info icon
struct SettingsFooter: View {
    let text: LocalizedStringKey

    init(_ text: LocalizedStringKey) {
        self.text = text
    }

    var body: some View {
        Label(text, systemImage: "info.circle")
            .font(.callout)
            .foregroundStyle(.secondary)
    }
}
