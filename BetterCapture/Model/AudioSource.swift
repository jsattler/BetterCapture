//
//  AudioSource.swift
//  BetterCapture
//

import Foundation

/// An audio source that can be recorded and metered
nonisolated enum AudioSource: Sendable {
    case systemAudio
    case microphone
}
