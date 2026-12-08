//
//  SettingsStore+PresenterOverlay.swift
//  BetterCapture
//

import Foundation

extension SettingsStore {

    var presenterOverlayMode: PresenterOverlayMode {
        get {
            access(keyPath: \.presenterOverlayMode)
            if let rawValue = defaults.string(forKey: "presenterOverlayMode") {
                return PresenterOverlayMode(rawValue: rawValue) ?? .off
            }
            // Presenter Overlay used to be a toggle for the system overlay
            return defaults.bool(forKey: "presenterOverlayEnabled") ? .system : .off
        }
        set {
            withMutation(keyPath: \.presenterOverlayMode) {
                defaults.set(newValue.rawValue, forKey: "presenterOverlayMode")
            }
        }
    }

    /// The shape of BetterCapture's camera overlay
    var presenterOverlayShape: PresenterOverlayShape {
        get {
            access(keyPath: \.presenterOverlayShape)
            return defaults.string(forKey: "presenterOverlayShape").flatMap(PresenterOverlayShape.init) ?? .circle
        }
        set {
            withMutation(keyPath: \.presenterOverlayShape) {
                defaults.set(newValue.rawValue, forKey: "presenterOverlayShape")
            }
        }
    }

    /// Whether BetterCapture's camera overlay is mirrored, like looking into a mirror
    var presenterOverlayMirrored: Bool {
        get {
            access(keyPath: \.presenterOverlayMirrored)
            return defaults.object(forKey: "presenterOverlayMirrored") as? Bool ?? true
        }
        set {
            withMutation(keyPath: \.presenterOverlayMirrored) {
                defaults.set(newValue, forKey: "presenterOverlayMirrored")
            }
        }
    }
}
