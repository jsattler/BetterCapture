//
//  AudioLevelMonitor.swift
//  BetterCapture
//

import Foundation
import Observation

/// Provides the live levels shown by the sound indicators.
///
/// While recording, the capture engine feeds ``meter`` with the audio it records. While idle,
/// the monitor captures the enabled sources itself, but only while a view showing the
/// indicators is visible: such views call ``beginMonitoring()`` and ``endMonitoring()``.
/// Views that only show the levels of a recording call ``beginMonitoringRecordings()`` and
/// ``endMonitoringRecordings()``, which never open a device.
@MainActor
@Observable
final class AudioLevelMonitor {

    // MARK: - Properties

    private(set) var systemAudio = AudioSpectrum.none
    private(set) var microphone = AudioSpectrum.none

    /// How strongly the microphone picks up a voice, in `0...1`. Rises at once and falls within
    /// a second, so it doesn't flicker between words.
    private(set) var voiceLevel: Float = 0

    /// Receives the sample buffers of recordings and of the idle sources
    let meter = AudioLevelMeter()

    @ObservationIgnored private let settings: SettingsStore
    @ObservationIgnored private let systemAudioSource: SystemAudioLevelSource
    @ObservationIgnored private let microphoneSource: MicrophoneLevelSource

    @ObservationIgnored private var viewerCount = 0
    @ObservationIgnored private var recordingViewerCount = 0
    @ObservationIgnored private var isRecording = false
    @ObservationIgnored private var updateTask: Task<Void, Never>?
    @ObservationIgnored private var sampleTask: Task<Void, Never>?

    /// What the idle sources are currently set up for, to restart them only on a change
    @ObservationIgnored private var runningSources = IdleSources.none

    /// How often the indicators are updated. Views that only show recordings can stay open all
    /// day, so they get by with fewer updates.
    private var sampleInterval: Duration {
        .milliseconds(viewerCount > 0 ? 30 : 60)
    }

    /// How much of the spectrum is kept per update while a source sends no audio
    private static let idleDecay: Float = 0.85

    /// How much ``voiceLevel`` falls per second
    private static let voiceDecay = 1.0

    // MARK: - Initialization

    init(settings: SettingsStore) {
        self.settings = settings
        self.systemAudioSource = SystemAudioLevelSource(meter: meter)
        self.microphoneSource = MicrophoneLevelSource(meter: meter)
        observeSettings()
    }

    // MARK: - Visibility

    /// Call when a view showing the indicators appears
    func beginMonitoring() {
        viewerCount += 1
        guard viewerCount == 1 else { return }
        updateSampling()
        updateSources()
    }

    /// Call when a view showing the indicators disappears
    func endMonitoring() {
        guard viewerCount > 0 else { return }
        viewerCount -= 1
        guard viewerCount == 0 else { return }
        updateSampling()
        updateSources()
    }

    /// Call when a view showing only the levels of recordings appears
    func beginMonitoringRecordings() {
        recordingViewerCount += 1
        updateSampling()
    }

    /// Call when a view showing only the levels of recordings disappears
    func endMonitoringRecordings() {
        guard recordingViewerCount > 0 else { return }
        recordingViewerCount -= 1
        updateSampling()
    }

    // MARK: - Recording

    /// Stops the idle sources, so they are released before the recording opens the devices
    func recordingWillStart() async {
        isRecording = true
        updateSampling()
        updateSources()
        await updateTask?.value
    }

    /// Resumes the idle sources if a view is still showing the indicators
    func recordingDidStop() {
        isRecording = false
        updateSampling()
        updateSources()
    }

    // MARK: - Sampling

    /// Whether the levels are being updated
    var isSampling: Bool { sampleTask != nil }

    private func updateSampling() {
        let isNeeded = viewerCount > 0 || (isRecording && recordingViewerCount > 0)
        guard isNeeded != isSampling else { return }

        if isNeeded {
            startSampling()
        } else {
            stopSampling()
        }
    }

    private func startSampling() {
        sampleTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let interval = self?.sampleInterval else { return }
                try? await Task.sleep(for: interval)
                self?.sample()
            }
        }
    }

    private func stopSampling() {
        sampleTask?.cancel()
        sampleTask = nil
        _ = meter.drain()
        systemAudio = .none
        microphone = .none
        voiceLevel = 0
    }

    /// Shows the latest spectra, fading a source out once its audio stops arriving
    private func sample() {
        let latest = meter.drain()
        systemAudio = latest.systemAudio ?? systemAudio.decayed(by: Self.idleDecay)
        microphone = latest.microphone ?? microphone.decayed(by: Self.idleDecay)

        let decay = Float(Self.voiceDecay * (sampleInterval / .seconds(1)))
        let newVoiceLevel = max(microphone.voiceLevel, voiceLevel - decay)
        if newVoiceLevel != voiceLevel {
            voiceLevel = newVoiceLevel
        }
    }

    // MARK: - Idle Sources

    /// Which idle sources should run, and on which microphone
    private struct IdleSources: Equatable {
        var systemAudio = false
        var microphone = false
        var microphoneID: String?

        static let none = IdleSources()
    }

    private var desiredSources: IdleSources {
        guard viewerCount > 0, !isRecording else { return .none }
        return IdleSources(
            systemAudio: settings.captureSystemAudio,
            microphone: settings.captureMicrophone,
            microphoneID: settings.captureMicrophone ? settings.selectedMicrophoneID : nil
        )
    }

    /// Restarts the idle sources whenever a setting they depend on changes
    private func observeSettings() {
        withObservationTracking {
            _ = (settings.captureSystemAudio, settings.captureMicrophone, settings.selectedMicrophoneID)
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.updateSources()
                self?.observeSettings()
            }
        }
    }

    /// Brings the idle sources in line with ``desiredSources``.
    ///
    /// Updates run one after another, each reading the latest state when it starts,
    /// so quick changes can never leave a source running that should be stopped.
    private func updateSources() {
        let previous = updateTask
        updateTask = Task { [weak self] in
            await previous?.value
            await self?.applyDesiredSources()
        }
    }

    private func applyDesiredSources() async {
        let desired = desiredSources
        guard desired != runningSources else { return }

        if desired.systemAudio != runningSources.systemAudio {
            if desired.systemAudio {
                await systemAudioSource.start()
            } else {
                await systemAudioSource.stop()
            }
        }

        if desired.microphone != runningSources.microphone || desired.microphoneID != runningSources.microphoneID {
            if desired.microphone {
                await microphoneSource.start(deviceID: desired.microphoneID)
            } else {
                await microphoneSource.stop()
            }
        }

        runningSources = desired
    }
}
