//
//  AudioSourceToggleLabel.swift
//  BetterCapture
//

import SwiftUI

/// The label of an audio source toggle in the settings window, with its sound indicator
struct AudioSourceToggleLabel: View {
    let title: LocalizedStringKey
    let spectrum: AudioSpectrum
    let isEnabled: Bool

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            if isEnabled {
                AudioLevelIndicator(spectrum: spectrum)
                    .frame(width: 40, height: 16)
            }
        }
    }
}
