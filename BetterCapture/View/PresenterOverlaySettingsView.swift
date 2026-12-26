//
//  PresenterOverlaySettingsView.swift
//  BetterCapture
//

import SwiftUI

/// The Presenter Overlay settings pane: how the camera is added to a recording
struct PresenterOverlaySettingsView: View {
    @Bindable var settings: SettingsStore
    let cameraDeviceService: CameraDeviceService
    let permissionService: PermissionService

    private var modeFooter: LocalizedStringKey {
        switch settings.presenterOverlayMode {
        case .off:
            "Add your camera to recordings with the macOS Presenter Overlay or BetterCapture's own camera overlay."
        case .system:
            "Once recording, turn on Presenter Overlay from the Video menu bar item. macOS controls its position and size."
        case .app:
            "The overlay appears once content is selected. Drag it to move it, and drag its edges to resize it. It's only recorded in display and area captures."
        }
    }

    var body: some View {
        Form {
            Section {
                Picker("Mode", selection: $settings.presenterOverlayMode) {
                    ForEach(PresenterOverlayMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
            } header: {
                Text("Presenter Overlay")
            } footer: {
                SettingsFooter(modeFooter)
            }

            if settings.presenterOverlayMode != .off {
                Section("Camera") {
                    Picker("Camera", selection: $settings.selectedCameraID) {
                        Text("System Default").tag(String?.none)
                        ForEach(cameraDeviceService.availableDevices) { device in
                            Text(device.name).tag(Optional(device.id))
                        }
                    }
                }
            }

            if settings.presenterOverlayMode == .app {
                Section("Appearance") {
                    Picker("Shape", selection: $settings.presenterOverlayShape) {
                        ForEach(PresenterOverlayShape.allCases) { shape in
                            Text(shape.label).tag(shape)
                        }
                    }
                    .pickerStyle(.segmented)

                    Toggle("Mirror Camera", isOn: $settings.presenterOverlayMirrored)
                }
            }
        }
        .formStyle(.grouped)
        .onChange(of: settings.presenterOverlayMode) { _, mode in
            // Ask up front rather than letting the first recording fail on a denied camera
            guard mode != .off else { return }

            Task {
                await permissionService.requestCameraPermission()
            }
        }
    }
}

#Preview {
    PresenterOverlaySettingsView(
        settings: SettingsStore(),
        cameraDeviceService: CameraDeviceService(),
        permissionService: PermissionService()
    )
}
