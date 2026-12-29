//
//  RememberedDisplay.swift
//  BetterCapture
//

import ColorSync
import CoreGraphics
import Foundation

/// Finds the display that was picked before the app was restarted.
enum RememberedDisplay {

    struct Candidate {
        let id: CGDirectDisplayID
        let uuid: String?
    }

    /// A display's UUID. Unlike its ID, it stays the same when the display is reconnected.
    static func uuid(of displayID: CGDirectDisplayID) -> String? {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String?
    }

    /// What to remember of picked content: the UUID of a full display, nothing for anything else.
    ///
    /// An app is captured on a display too, so the display alone doesn't tell.
    static func uuid(forPicked style: CaptureFilterStyle, displayID: CGDirectDisplayID?) -> String? {
        guard style == .display, let displayID else { return nil }
        return uuid(of: displayID)
    }

    /// The remembered display, or the only connected one if the remembered display is gone.
    /// - Returns: `nil` when nothing is remembered, or when there are several displays to choose from.
    static func displayID(rememberedUUID: String?, among displays: [Candidate]) -> CGDirectDisplayID? {
        guard let rememberedUUID else { return nil }

        if let remembered = displays.first(where: { $0.uuid == rememberedUUID }) {
            return remembered.id
        }
        return displays.count == 1 ? displays.first?.id : nil
    }
}
