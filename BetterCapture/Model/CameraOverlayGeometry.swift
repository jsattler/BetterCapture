//
//  CameraOverlayGeometry.swift
//  BetterCapture
//

import CoreGraphics

/// Placement and sizing of BetterCapture's camera overlay, in screen coordinates (bottom-left origin).
///
/// The overlay is always square, for both shapes.
enum CameraOverlayGeometry {

    /// Small enough to stay out of the way, large enough to fit the recording controls inside
    static let minimumSize: CGFloat = 200
    static let maximumSize: CGFloat = 480
    static let defaultSize: CGFloat = 220

    /// The distance to the edges of the captured area
    static let margin: CGFloat = 24

    /// How far the resize area reaches beyond the overlay's outline, and into it
    static let resizeHandleInset: CGFloat = 8

    /// The size of the capsule with the recording controls
    static let controlsSize = CGSize(width: 148, height: 46)

    /// How far the recording controls stay away from the overlay's outline
    static let controlsMargin: CGFloat = 8

    /// The distance from the overlay's bottom edge to the recording controls: as low as they
    /// fit inside its outline, so they hide as little as possible of a face.
    static func controlsBottomInset(size: CGFloat, shape: PresenterOverlayShape) -> CGFloat {
        guard shape == .circle else { return controlsMargin }

        // The capsule's lower corners are arcs around the centers of its two ends. They stay
        // inside the circle as long as those centers are close enough to the circle's center.
        let endRadius = controlsSize.height / 2
        let endOffset = controlsSize.width / 2 - endRadius
        let reach = size / 2 - controlsMargin - endRadius
        let drop = max(reach * reach - endOffset * endOffset, 0).squareRoot()
        return (size / 2 - drop - endRadius).rounded(.up)
    }

    /// The overlay's frame when it appears.
    ///
    /// The saved frame is kept if it lies within the captured area and has an allowed size.
    /// Otherwise the overlay moves to the bottom-right corner of the area, where it's recorded.
    /// - Parameters:
    ///   - saved: The frame the overlay had last time, if any
    ///   - area: The captured area
    static func initialFrame(saved: CGRect?, in area: CGRect) -> CGRect {
        if let saved, area.contains(saved), (minimumSize...maximumSize).contains(saved.width) {
            return saved
        }

        let preferredSize = clamp(saved?.width ?? defaultSize)
        let size = max(min(preferredSize, min(area.width, area.height) / 2), minimumSize)
        let insetX = min(margin, max(area.width - size, 0))
        let insetY = min(margin, max(area.height - size, 0))

        return CGRect(x: area.maxX - size - insetX, y: area.minY + insetY, width: size, height: size)
    }

    /// Resizes the overlay around its center, so its outline follows the mouse.
    /// - Parameters:
    ///   - frame: The frame when the drag started
    ///   - shape: The overlay's shape, which decides how the distance to its outline is measured
    ///   - start: The mouse location when the drag started
    ///   - current: The current mouse location
    static func resizedFrame(
        _ frame: CGRect,
        shape: PresenterOverlayShape,
        from start: CGPoint,
        to current: CGPoint
    ) -> CGRect {
        let center = CGPoint(x: frame.midX, y: frame.midY)
        let growth = distance(from: center, to: current, shape: shape) - distance(from: center, to: start, shape: shape)
        let size = clamp(frame.width + 2 * growth)
        return CGRect(x: center.x - size / 2, y: center.y - size / 2, width: size, height: size)
    }

    /// The distance from the center, measured so that the overlay's outline is at an equal
    /// distance all around: straight for a circle, along the larger axis for a square.
    private static func distance(from center: CGPoint, to point: CGPoint, shape: PresenterOverlayShape) -> CGFloat {
        let deltaX = abs(point.x - center.x)
        let deltaY = abs(point.y - center.y)
        return switch shape {
        case .circle: hypot(deltaX, deltaY)
        case .roundedSquare: max(deltaX, deltaY)
        }
    }

    private static func clamp(_ size: CGFloat) -> CGFloat {
        min(max(size, minimumSize), maximumSize)
    }
}
