import AppKit
import Testing
@testable import GrabbitCore

/// Dragging a resize handle: corners move two edges, the handles in the
/// middle of the edges only one.
@MainActor
@Suite("Resize handles")
struct ResizeHandleTests {

    private let rect = CGRect(x: 10, y: 20, width: 100, height: 50)   // y up

    @Test(arguments: [
        (AnnotationOverlay.ResizeCorner.right,  CGPoint(x: 150, y: 999), CGRect(x: 10, y: 20, width: 140, height: 50)),
        (.left,   CGPoint(x: 30, y: -5),  CGRect(x: 30, y: 20, width: 80, height: 50)),
        (.top,    CGPoint(x: 0, y: 100),  CGRect(x: 10, y: 20, width: 100, height: 80)),
        (.bottom, CGPoint(x: 500, y: 40), CGRect(x: 10, y: 40, width: 100, height: 30)),
    ])
    func anEdgeHandleMovesOnlyItsEdge(handle: AnnotationOverlay.ResizeCorner, to p: CGPoint, expected: CGRect) {
        #expect(AnnotationOverlay.resized(rect, handle: handle, to: p, square: false) == expected)
    }

    @Test func shiftDoesntSquareAnEdgeDrag() {
        let r = AnnotationOverlay.resized(rect, handle: .right, to: CGPoint(x: 200, y: 0), square: true)
        #expect(r == CGRect(x: 10, y: 20, width: 190, height: 50))
    }

    @Test func cornersStillMoveTwoEdges() {
        let r = AnnotationOverlay.resized(rect, handle: .topRight, to: CGPoint(x: 150, y: 100), square: false)
        #expect(r == CGRect(x: 10, y: 20, width: 140, height: 80))
    }
}
