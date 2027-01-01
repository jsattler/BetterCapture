//
//  SettingsStore+RememberedDisplay.swift
//  BetterCapture
//

import Foundation

extension SettingsStore {

    /// The UUID of the display that was picked last, which is selected again at launch
    var rememberedDisplayUUID: String? {
        get {
            access(keyPath: \.rememberedDisplayUUID)
            return defaults.string(forKey: "rememberedDisplayUUID")
        }
        set {
            withMutation(keyPath: \.rememberedDisplayUUID) {
                defaults.set(newValue, forKey: "rememberedDisplayUUID")
            }
        }
    }
}
