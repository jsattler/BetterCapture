//
//  CameraOverlayGeometryTests.swift
//  BetterCaptureTests
//

import Testing
import CoreGraphics
@testable import BetterCapture

@MainActor
struct CameraOverlayGeometryTests {

    private let display = CGRect(x: 0, y: 0, width: 1440, height: 900)

    // MARK: - Initial Frame

    @Test func keepsSavedFrameInsideArea() {
        let saved = CGRect(x: 100, y: 100, width: 300, height: 300)
        #expect(CameraOverlayGeometry.initialFrame(saved: saved, in: display) == saved)
    }

    @Test func defaultsToBottomRightCorner() {
        let frame = CameraOverlayGeometry.initialFrame(saved: nil, in: display)
        let size = CameraOverlayGeometry.defaultSize
        let margin = CameraOverlayGeometry.margin
        #expect(frame == CGRect(x: 1440 - size - margin, y: margin, width: size, height: size))
    }

    @Test func movesSavedFrameOutsideAreaIntoCornerKeepingSize() {
        let saved = CGRect(x: 2000, y: 100, width: 300, height: 300)
        let frame = CameraOverlayGeometry.initialFrame(saved: saved, in: display)
        #expect(frame.size == saved.size)
        #expect(display.contains(frame))
    }

    @Test func shrinksToFitSmallArea() {
        let area = CGRect(x: 500, y: 500, width: 400, height: 300)
        let saved = CGRect(x: 0, y: 0, width: 400, height: 400)
        let frame = CameraOverlayGeometry.initialFrame(saved: saved, in: area)
        #expect(frame.width == CameraOverlayGeometry.minimumSize)
        #expect(area.contains(frame))
    }

    @Test func clampsSavedFrameOutsideAllowedSize() {
        let saved = CGRect(x: 100, y: 100, width: 600, height: 600)
        let frame = CameraOverlayGeometry.initialFrame(saved: saved, in: display)
        #expect((CameraOverlayGeometry.minimumSize...CameraOverlayGeometry.maximumSize).contains(frame.width))
        #expect(display.contains(frame))
    }

    // MARK: - Recording Controls

    @Test(arguments: [CameraOverlayGeometry.minimumSize, CameraOverlayGeometry.defaultSize, CameraOverlayGeometry.maximumSize])
    func controlsStayInsideCircle(size: CGFloat) {
        let controls = CameraOverlayGeometry.controlsSize
        let inset = CameraOverlayGeometry.controlsBottomInset(size: size, shape: .circle)

        // The point of the capsule farthest from the circle's center: straight out through
        // the center of one of its round ends
        let endRadius = controls.height / 2
        let farthest = hypot(controls.width / 2 - endRadius, size / 2 - inset - endRadius) + endRadius

        #expect(farthest <= size / 2 - CameraOverlayGeometry.controlsMargin)
        #expect(farthest > size / 2 - CameraOverlayGeometry.controlsMargin - 2)
    }

    @Test func controlsSitAtTheBottomOfSquare() {
        let inset = CameraOverlayGeometry.controlsBottomInset(size: 300, shape: .roundedSquare)
        #expect(inset == CameraOverlayGeometry.controlsMargin)
    }

    // MARK: - Resizing

    private let start = CGRect(x: 100, y: 100, width: 300, height: 300)

    /// Drags from the right edge's midpoint by the given offset
    private func resized(_ shape: PresenterOverlayShape, by offset: CGVector) -> CGRect {
        let grab = CGPoint(x: start.maxX, y: start.midY)
        let current = CGPoint(x: grab.x + offset.dx, y: grab.y + offset.dy)
        return CameraOverlayGeometry.resizedFrame(start, shape: shape, from: grab, to: current)
    }

    @Test(arguments: PresenterOverlayShape.allCases)
    func outlineFollowsMouse(shape: PresenterOverlayShape) {
        let frame = resized(shape, by: CGVector(dx: 40, dy: 0))
        #expect(frame.maxX == start.maxX + 40)
        #expect(frame.width == frame.height)
    }

    @Test(arguments: PresenterOverlayShape.allCases)
    func keepsCenter(shape: PresenterOverlayShape) {
        let frame = resized(shape, by: CGVector(dx: -30, dy: 0))
        #expect(frame.midX == start.midX)
        #expect(frame.midY == start.midY)
        #expect(frame.width == 240)
    }

    @Test func squareMeasuresAlongLargerAxis() {
        // Moving along the edge doesn't change the distance to a square's outline
        #expect(resized(.roundedSquare, by: CGVector(dx: 0, dy: 100)).width == start.width)
        #expect(resized(.circle, by: CGVector(dx: 0, dy: 100)).width > start.width)
    }

    @Test func clampsToMinimumAndMaximumSize() {
        #expect(resized(.circle, by: CGVector(dx: -140, dy: 0)).width == CameraOverlayGeometry.minimumSize)
        #expect(resized(.circle, by: CGVector(dx: 5000, dy: 0)).width == CameraOverlayGeometry.maximumSize)
    }

    // MARK: - Resize Edge

    @Test func picksEdgeInDirectionOfPoint() {
        let rect = CGRect(x: 0, y: 0, width: 100, height: 100)
        // View coordinates, y grows downwards
        #expect(CameraOverlayResizeEdge.nearest(to: CGPoint(x: 100, y: 50), in: rect) == .trailing)
        #expect(CameraOverlayResizeEdge.nearest(to: CGPoint(x: 0, y: 50), in: rect) == .leading)
        #expect(CameraOverlayResizeEdge.nearest(to: CGPoint(x: 50, y: 0), in: rect) == .top)
        #expect(CameraOverlayResizeEdge.nearest(to: CGPoint(x: 50, y: 100), in: rect) == .bottom)
        #expect(CameraOverlayResizeEdge.nearest(to: CGPoint(x: 95, y: 95), in: rect) == .bottomTrailing)
        #expect(CameraOverlayResizeEdge.nearest(to: CGPoint(x: 5, y: 5), in: rect) == .topLeading)
    }
}
