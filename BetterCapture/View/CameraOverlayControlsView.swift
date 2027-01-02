//
//  CameraOverlayControlsView.swift
//  BetterCapture
//

import SwiftUI

/// The interactive layer on top of BetterCapture's camera overlay.
///
/// It lives in a panel that is kept out of recordings, see ``CameraOverlayCoordinator``.
/// Dragging it moves the overlay, dragging its outline resizes it, and on hover while
/// recording it shows stop, pause and mute. The outline lights up when the microphone picks up a voice.
struct CameraOverlayControlsView: View {
    let viewModel: RecorderViewModel
    /// Called repeatedly while the outline is dragged
    let onResize: () -> Void
    /// Called when the outline is released
    let onResizeEnd: () -> Void

    @State private var isHovered = false

    private var shape: CameraOverlayShape {
        CameraOverlayShape(shape: viewModel.settings.presenterOverlayShape)
    }

    var body: some View {
        // The panel is larger than the overlay, so the resize area can reach beyond its outline
        ZStack {
            // Dragging anywhere inside the overlay moves it
            Color.clear
                .contentShape(shape)
                .gesture(WindowDragGesture())
                .padding(CameraOverlayGeometry.resizeHandleInset)

            if viewModel.isRecording && !viewModel.isPaused {
                CameraOverlayVoiceBorder(shape: shape, monitor: viewModel.audioLevelMonitor)
                    .padding(CameraOverlayGeometry.resizeHandleInset)
            }

            CameraOverlayResizeRing(shape: shape, onResize: onResize, onResizeEnd: onResizeEnd)

            if isHovered && viewModel.isRecording {
                GeometryReader { proxy in
                    CameraOverlayRecordingControls(viewModel: viewModel)
                        .padding(.bottom, CameraOverlayGeometry.controlsBottomInset(
                            size: proxy.size.height,
                            shape: viewModel.settings.presenterOverlayShape
                        ))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                }
                .padding(CameraOverlayGeometry.resizeHandleInset)
            }
        }
        .allowsWindowActivationEvents(true)
        .onHover { isHovered = $0 }
    }
}

// MARK: - Recording Controls

/// Stop (captioned with the elapsed time), pause/resume and the microphone, like a smaller compact badge
private struct CameraOverlayRecordingControls: View {
    let viewModel: RecorderViewModel

    var body: some View {
        HStack(spacing: 4) {
            Button {
                Task {
                    await viewModel.stopRecording()
                }
            } label: {
                CameraOverlayTile(title: viewModel.formattedDuration, systemImage: "stop.circle.fill", tint: .red)
                    .monospacedDigit()
            }
            .help("Stop Recording")

            Button {
                viewModel.togglePause()
            } label: {
                CameraOverlayTile(
                    title: viewModel.isPaused ? String(localized: "Resume") : String(localized: "Pause"),
                    systemImage: viewModel.isPaused ? "play.circle" : "pause.circle"
                )
            }

            Button {
                viewModel.toggleMicrophoneMute()
            } label: {
                CameraOverlayTile(
                    title: String(localized: "Mic"),
                    systemImage: viewModel.microphoneMuteSymbol,
                    tint: viewModel.isMicrophoneMuted ? .red : .primary
                )
            }
            .disabled(!viewModel.canMuteMicrophone)
            .help(viewModel.microphoneMuteTitle)
        }
        .buttonStyle(CompactBadgeButtonStyle())
        .frame(
            width: CameraOverlayGeometry.controlsSize.width,
            height: CameraOverlayGeometry.controlsSize.height
        )
        .modifier(CompactBadgeBackground())
    }
}

/// A smaller ``CompactBadgeTile``, also at a fixed whole-point size
private struct CameraOverlayTile: View {
    let title: String
    let systemImage: String
    var tint: Color = .primary

    var body: some View {
        VStack(spacing: 2) {
            Image(systemName: systemImage)
                .font(.title3)
                .foregroundStyle(tint)
            Text(title)
                .font(.caption2)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(width: 44, height: 38)
    }
}

// MARK: - Voice Border

/// Lights up the overlay's outline while the microphone picks up a voice, the louder the brighter
private struct CameraOverlayVoiceBorder: View {
    let shape: CameraOverlayShape
    let monitor: AudioLevelMonitor

    var body: some View {
        shape
            .stroke(.green, lineWidth: 8)
            .shadow(color: .green, radius: 3)
            // Only the half inside the outline, so nothing sticks out of the overlay
            .clipShape(shape)
            .opacity(opacity)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// Clearly visible for the quietest voice already
    private var opacity: Double {
        monitor.voiceLevel > 0 ? 0.4 + 0.6 * Double(monitor.voiceLevel) : 0
    }
}

// MARK: - Resize Ring

/// A band along the overlay's outline, half inside and half outside it, that resizes the overlay
private struct CameraOverlayResizeRing: View {
    let shape: CameraOverlayShape
    let onResize: () -> Void
    let onResizeEnd: () -> Void

    @State private var edge = CameraOverlayResizeEdge.bottomTrailing

    var body: some View {
        GeometryReader { proxy in
            Color.clear
                .contentShape(CameraOverlayRingShape(outline: shape, inset: CameraOverlayGeometry.resizeHandleInset))
                .pointerStyle(.frameResize(position: edge.frameResizePosition))
                .onContinuousHover { phase in
                    guard case .active(let location) = phase else { return }
                    edge = .nearest(to: location, in: CGRect(origin: .zero, size: proxy.size))
                }
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { _ in onResize() }
                        .onEnded { _ in onResizeEnd() }
                )
        }
    }
}

/// The outline of a shape inset into the rect, stroked twice as wide as the inset
private struct CameraOverlayRingShape: Shape {
    let outline: CameraOverlayShape
    let inset: CGFloat

    func path(in rect: CGRect) -> Path {
        outline
            .path(in: rect.insetBy(dx: inset, dy: inset))
            .strokedPath(StrokeStyle(lineWidth: inset * 2))
    }
}

private extension CameraOverlayResizeEdge {
    var frameResizePosition: FrameResizePosition {
        switch self {
        case .top: .top
        case .bottom: .bottom
        case .leading: .leading
        case .trailing: .trailing
        case .topLeading: .topLeading
        case .topTrailing: .topTrailing
        case .bottomLeading: .bottomLeading
        case .bottomTrailing: .bottomTrailing
        }
    }
}
