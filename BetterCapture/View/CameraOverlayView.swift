//
//  CameraOverlayView.swift
//  BetterCapture
//

import AVFoundation
import SwiftUI

/// The live camera feed of BetterCapture's camera overlay, clipped to the chosen shape.
///
/// This view is recorded. Its controls are in ``CameraOverlayControlsView``, which isn't.
struct CameraOverlayView: View {
    let session: AVCaptureSession
    let settings: SettingsStore

    var body: some View {
        CameraPreview(session: session, isMirrored: settings.presenterOverlayMirrored)
            .clipShape(CameraOverlayShape(shape: settings.presenterOverlayShape))
    }
}

/// A circle, or a square with corners rounded relative to its size
struct CameraOverlayShape: Shape {
    let shape: PresenterOverlayShape

    func path(in rect: CGRect) -> Path {
        switch shape {
        case .circle:
            Circle().path(in: rect)
        case .roundedSquare:
            RoundedRectangle(cornerRadius: rect.width * 0.1, style: .continuous).path(in: rect)
        }
    }
}

/// Hosts an `AVCaptureVideoPreviewLayer` for the camera session
private struct CameraPreview: NSViewRepresentable {
    let session: AVCaptureSession
    let isMirrored: Bool

    func makeNSView(context: Context) -> NSView {
        let previewLayer = AVCaptureVideoPreviewLayer(session: session)
        previewLayer.videoGravity = .resizeAspectFill

        let view = NSView()
        // Assigning the layer first makes the view layer-hosting
        view.layer = previewLayer
        view.wantsLayer = true
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        guard let connection = (nsView.layer as? AVCaptureVideoPreviewLayer)?.connection,
              connection.isVideoMirroringSupported else { return }

        connection.automaticallyAdjustsVideoMirroring = false
        connection.isVideoMirrored = isMirrored
    }
}
