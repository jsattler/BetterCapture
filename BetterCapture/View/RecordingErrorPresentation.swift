//
//  RecordingErrorPresentation.swift
//  BetterCapture
//

import Foundation

extension Error {
    /// Localize app errors at the notification boundary, leaving control/CLI responses unchanged.
    func recordingNotificationDescription(bundle: Bundle = .main) -> String {
        if let writerError = self as? AssetWriterError {
            switch writerError {
            case .failedToStartWriting(let error):
                let reason = error?.recordingNotificationDescription(bundle: bundle) ?? String(localized: "Unknown error", bundle: bundle)
                return String(localized: "Failed to start writing: \(reason)", bundle: bundle)
            case .writingFailed(let error):
                let reason = error?.recordingNotificationDescription(bundle: bundle) ?? String(localized: "Unknown error", bundle: bundle)
                return String(localized: "Writing failed: \(reason)", bundle: bundle)
            default:
                break
            }
        }

        guard self is CaptureError || self is AssetWriterError else { return localizedDescription }
        // The fixed English error descriptions are manual keys in Localizable.xcstrings.
        return bundle.localizedString(forKey: localizedDescription, value: nil, table: nil)
    }
}
