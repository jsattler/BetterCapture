//
//  CameraOverlayResizeEdge.swift
//  BetterCapture
//

import CoreGraphics

/// The side of the camera overlay the mouse is on, for the matching resize cursor
enum CameraOverlayResizeEdge {
    case top, bottom, leading, trailing
    case topLeading, topTrailing, bottomLeading, bottomTrailing

    /// The side of `rect` in the direction of `point`, as seen from its center.
    /// - Parameters:
    ///   - point: A point in view coordinates (y grows downwards)
    ///   - rect: The overlay's bounds
    static func nearest(to point: CGPoint, in rect: CGRect) -> CameraOverlayResizeEdge {
        let angle = atan2(point.y - rect.midY, point.x - rect.midX)
        // One of eight 45° sectors, starting with the trailing side and going clockwise
        let sector = (Int((angle / (.pi / 4)).rounded()) + 8) % 8
        let clockwise: [CameraOverlayResizeEdge] = [
            .trailing, .bottomTrailing, .bottom, .bottomLeading,
            .leading, .topLeading, .top, .topTrailing
        ]
        return clockwise[sector]
    }
}
