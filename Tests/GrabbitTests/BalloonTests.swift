import AppKit
import Testing
@testable import GrabbitCore

/// Drawing a balloon by dragging out from what it points at, and moving its
/// body while the tails stay put.
@MainActor
@Suite("Balloons")
struct BalloonTests {

    private let size = CGSize(width: 140, height: 64)

    @Test func aShortDragIsAClick() {
        #expect(BalloonGeometry.dragOutBody(tip: .zero, cursor: CGPoint(x: 5, y: 5), size: size) == nil)
    }

    @Test func theBodyGoesWhereTheDragEnds() throws {
        let body = try #require(BalloonGeometry.dragOutBody(tip: .zero, cursor: CGPoint(x: 300, y: 40), size: size))
        #expect(body.midX == 300 && body.midY == 40)
        #expect(body.size == size)
    }

    @Test(arguments: [CGPoint(x: 30, y: 0), CGPoint(x: 0, y: -20), CGPoint(x: -25, y: 25)])
    func aShortDragStillLeavesATail(cursor: CGPoint) throws {
        // Centred on the pointer, the body would cover the tip: it's pushed
        // along the drag until the tip is clear of it.
        let body = try #require(BalloonGeometry.dragOutBody(tip: .zero, cursor: cursor, size: size))
        #expect(!body.insetBy(dx: -15, dy: -15).contains(CGPoint.zero))
        // Still in the direction of the drag.
        #expect((body.midX - 0) * cursor.x >= 0 && (body.midY - 0) * cursor.y >= 0)
    }

    @Test func movingTheBodyLeavesTheTailsWhereTheyPoint() {
        let doc = makeDocument()
        let tails = [CGPoint(x: 0.1, y: 0.1), CGPoint(x: 0.9, y: 0.2)]
        let b = Balloon(rect: CGRect(x: 0.4, y: 0.5, width: 0.3, height: 0.2), shapeType: .roundedRectangle,
                        tails: tails, text: "Hi", fontName: "Helvetica", fontSize: 20,
                        textColor: .black, borderWeight: 2, borderColor: .black, fillColor: .white,
                        opacity: 1)
        action(doc) { doc.addBalloon(b) }
        action(doc) {
            doc.updateBalloon(id: b.id, rect: CGRect(x: 0.1, y: 0.6, width: 0.3, height: 0.2),
                              actionName: "Move Balloon")
        }
        #expect(doc.balloons[0].rect.origin == CGPoint(x: 0.1, y: 0.6))
        #expect(doc.balloons[0].tails == tails)

        doc.undoManager?.undo()
        #expect(doc.balloons[0].rect.origin == CGPoint(x: 0.4, y: 0.5))
    }
}
