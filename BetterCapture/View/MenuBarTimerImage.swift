//
//  MenuBarTimerImage.swift
//  BetterCapture
//

import AppKit

/// Renders the recording duration for the menu bar status item.
///
/// Shared by the SwiftUI menu bar label (comfortable layout) and the AppKit
/// status item (compact layout).
enum MenuBarTimerImage {

    /// Renders the formatted duration into an ``NSImage`` with a stable
    /// width derived from the widest possible string for the current format,
    /// so the status item never recalculates its width on each tick.
    ///
    /// A slashed microphone in front of the duration shows that the microphone is muted.
    static func make(text: String, recordingDuration: TimeInterval, isMicrophoneMuted: Bool = false) -> NSImage {
        // Use the widest possible string for the current format to
        // compute a stable size that won't change between ticks.
        let referenceText: String = if recordingDuration >= 3600 {
            "0:00:00"
        } else {
            "00:00"
        }

        let font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .regular)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.white
        ]

        let referenceSize = (referenceText as NSString).size(withAttributes: attrs)
        let symbol = isMicrophoneMuted ? mutedMicrophoneSymbol : nil
        let symbolWidth = symbol.map { ceil($0.size.width) + 4 } ?? 0
        let imageSize = NSSize(width: symbolWidth + ceil(referenceSize.width), height: ceil(referenceSize.height))

        let textSize = (text as NSString).size(withAttributes: attrs)
        let origin = NSPoint(
            x: symbolWidth + (imageSize.width - symbolWidth - textSize.width) / 2,
            y: (imageSize.height - textSize.height) / 2
        )

        let image = NSImage(size: imageSize, flipped: false) { _ in
            (text as NSString).draw(at: origin, withAttributes: attrs)
            if let symbol {
                symbol.draw(at: NSPoint(x: 0, y: (imageSize.height - symbol.size.height) / 2),
                            from: .zero, operation: .sourceOver, fraction: 1)
            }
            return true
        }
        image.isTemplate = true
        return image
    }

    private static var mutedMicrophoneSymbol: NSImage? {
        NSImage(systemSymbolName: "mic.slash.fill", accessibilityDescription: String(localized: "Microphone"))?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 12, weight: .regular))
    }
}
