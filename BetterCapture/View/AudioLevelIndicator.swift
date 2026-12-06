//
//  AudioLevelIndicator.swift
//  BetterCapture
//

import SwiftUI

/// A live waveform of thin, rounded bars showing a source's frequency spectrum.
///
/// The bars are mirrored around the center, with the lowest frequencies in the middle,
/// and fade out towards both edges. Louder bars are taller and more opaque.
/// A source that sends no audio shows as a dotted line.
struct AudioLevelIndicator: View {
    let spectrum: AudioSpectrum
    /// Dims the waveform, for example while a recording is paused
    var isDimmed = false

    private let barWidth: CGFloat = 3
    private let barGap: CGFloat = 1
    private let barRadius: CGFloat = 1.5
    private let minimumBarHeight: CGFloat = 4
    private let fadeWidth: CGFloat = 24

    var body: some View {
        Canvas { context, size in
            let step = barWidth + barGap
            let bars = spectrum.mirroredBars(count: Int(size.width / step))

            guard !bars.isEmpty else {
                drawIdleLine(in: context, size: size)
                return
            }

            context.drawLayer { layer in
                drawBars(bars, in: layer, size: size)
                fadeEdges(of: layer, size: size)
            }
        }
        .opacity(isDimmed ? 0.4 : 1)
        .accessibilityHidden(true)
    }

    /// Draws the bars centered horizontally and vertically
    private func drawBars(_ bars: [Float], in context: GraphicsContext, size: CGSize) {
        let step = barWidth + barGap
        var barX = (size.width - CGFloat(bars.count) * step + barGap) / 2

        for level in bars {
            let height = max(minimumBarHeight, CGFloat(level) * size.height * 0.8)
            let bar = CGRect(x: barX, y: (size.height - height) / 2, width: barWidth, height: height)

            var barContext = context
            barContext.opacity = 0.4 + 0.6 * Double(level)
            barContext.fill(Path(roundedRect: bar, cornerRadius: barRadius), with: .style(.primary))
            barX += step
        }
    }

    /// Erases the bars towards both edges
    private func fadeEdges(of context: GraphicsContext, size: CGSize) {
        guard size.width > 0 else { return }
        let fadeFraction = min(0.3, fadeWidth / size.width)
        let gradient = Gradient(stops: [
            .init(color: .black, location: 0),
            .init(color: .clear, location: fadeFraction),
            .init(color: .clear, location: 1 - fadeFraction),
            .init(color: .black, location: 1)
        ])

        var eraser = context
        eraser.blendMode = .destinationOut
        eraser.fill(
            Path(CGRect(origin: .zero, size: size)),
            with: .linearGradient(gradient, startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0))
        )
    }

    /// A faint dotted line through the center
    private func drawIdleLine(in context: GraphicsContext, size: CGSize) {
        var line = Path()
        line.move(to: CGPoint(x: 1, y: size.height / 2))
        line.addLine(to: CGPoint(x: size.width - 1, y: size.height / 2))

        var lineContext = context
        lineContext.opacity = 0.2
        lineContext.stroke(
            line,
            with: .style(.primary),
            style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [0, 4])
        )
    }
}

// MARK: - Monitoring

extension View {
    /// Keeps the monitor's idle sources running while this view is on screen
    func monitorsAudioLevels(_ monitor: AudioLevelMonitor) -> some View {
        onAppear { monitor.beginMonitoring() }
            .onDisappear { monitor.endMonitoring() }
    }
}

// MARK: - Preview

#Preview {
    let spectrum = AudioSpectrum(levels: (0..<45).map { (index: Int) -> Float in
        let position = Float(index)
        let falloff: Float = max(0, 0.9 - position / 50)
        let ripple: Float = 0.6 + 0.4 * abs(sin(position / 2))
        return falloff * ripple
    })

    VStack(spacing: 16) {
        AudioLevelIndicator(spectrum: spectrum)
        AudioLevelIndicator(spectrum: spectrum, isDimmed: true)
        AudioLevelIndicator(spectrum: .none)
    }
    .frame(width: 160, height: 160)
    .padding()
}
