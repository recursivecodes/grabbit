import AppKit
import Foundation
import Testing
@testable import GrabbitCore

/// Turning shapes, balloons and selections about their centre.
@MainActor
@Suite("Rotation")
struct RotationTests {

    private func close(_ a: CGPoint, _ b: CGPoint, _ tol: CGFloat = 1e-9) -> Bool {
        abs(a.x - b.x) < tol && abs(a.y - b.y) < tol
    }
    private func close(_ a: CGRect, _ b: CGRect, _ tol: CGFloat = 1e-9) -> Bool {
        close(a.origin, b.origin, tol) && abs(a.width - b.width) < tol && abs(a.height - b.height) < tol
    }
    private let quarter = CGFloat.pi / 2

    // MARK: Geometry

    @Test func aQuarterTurnIsAnticlockwise() {
        #expect(close(Rotation.rotate(CGPoint(x: 2, y: 0), by: quarter, about: .zero), CGPoint(x: 0, y: 2)))
    }

    @Test func aTurnedRectCoversItsTurnedCorners() {
        // 40 × 10 turned a quarter: 10 × 40 about the same centre.
        let b = Rotation.bounds(of: CGRect(x: 0, y: 0, width: 40, height: 10), rotatedBy: quarter)
        #expect(close(b, CGRect(x: 15, y: -15, width: 10, height: 40)))
    }

    @Test func resizingATurnedRectKeepsTheOppositeCornerOnScreen() {
        // A 40 × 20 rect turned a quarter; drag its top-right handle outward.
        let r = CGRect(x: 0, y: 0, width: 40, height: 20), a = quarter
        let c = CGPoint(x: r.midX, y: r.midY)
        let bottomLeftBefore = Rotation.rotate(CGPoint(x: r.minX, y: r.minY), by: a, about: c)
        // Where the handle is on screen, pulled 10 further out along both of its edges.
        let pointer = Rotation.rotate(CGPoint(x: 50, y: 30), by: a, about: c)
        let out = Rotation.resized(r, rotation: a, pointer: pointer) { p in
            AnnotationOverlay.resized(r, handle: .topRight, to: p, square: false)
        }
        #expect(abs(out.width - 50) < 1e-9 && abs(out.height - 30) < 1e-9)
        let oc = CGPoint(x: out.midX, y: out.midY)
        let bottomLeftAfter = Rotation.rotate(CGPoint(x: out.minX, y: out.minY), by: a, about: oc)
        #expect(close(bottomLeftAfter, bottomLeftBefore))
    }

    @Test(arguments: [
        (2.0, false, 0.0),     // within 3° of upright: settles on it
        (10.0, false, 10.0),   // otherwise free
        (88.5, false, 90.0),
        (22.0, true, 15.0),    // Shift: 15° steps
        (23.0, true, 30.0),
        (190.0, false, -170.0),
    ])
    func turnsSnap(degrees: Double, steps: Bool, expected: Double) {
        let a = Rotation.snapped(CGFloat(degrees) * .pi / 180, steps: steps)
        #expect(abs(Double(a) * 180 / .pi - expected) < 1e-6)
    }

    // MARK: Document

    @Test func rotatingUndoesAndRedoes() {
        let doc = makeDocument()
        let s = Shape(rect: CGRect(x: 0.1, y: 0.1, width: 0.3, height: 0.2), shapeType: .rectangle,
                      borderWeight: 2, borderColor: .black, fillColor: .clear)
        action(doc) { doc.addShape(s) }
        action(doc) { doc.updateShape(id: s.id, rotation: 0.5) }
        #expect(doc.shapes[0].rotation == 0.5)
        #expect(doc.undoManager?.undoActionName == "Rotate Shape")
        doc.undoManager?.undo()
        #expect(doc.shapes[0].rotation == 0)
        doc.undoManager?.redo()
        #expect(doc.shapes[0].rotation == 0.5)
    }

    @Test func resizingKeepsTheTurn() {
        let doc = makeDocument()
        var b = Balloon(rect: CGRect(x: 0.4, y: 0.5, width: 0.3, height: 0.2), shapeType: .roundedRectangle,
                        tails: [CGPoint(x: 0.1, y: 0.1)], text: "Hi", fontName: "Helvetica", fontSize: 20,
                        textColor: .black, borderWeight: 2, borderColor: .black, fillColor: .white, opacity: 1)
        b.rotation = 0.3
        action(doc) { doc.addBalloon(b) }
        action(doc) { doc.updateBalloon(id: b.id, rect: CGRect(x: 0.4, y: 0.5, width: 0.4, height: 0.2)) }
        #expect(doc.balloons[0].rotation == 0.3)
    }

    @Test func aTurnedSelectionGrowsTheCanvasByWhatItCovers() {
        // A 100 × 20 layer at the right edge of a 200 × 100 picture fits
        // unturned; turned a quarter it's 20 wide and 100 tall about its
        // centre, so it reaches 40 above and below.
        let doc = makeDocument(width: 200, height: 100)
        let layer = ImageLayer(rect: CGRect(x: 0.5, y: 0.4, width: 0.5, height: 0.2),
                               image: solidImage(width: 100, height: 20, RGBA(0, 0, 0)))
        action(doc) { doc.addImageLayer(layer) }
        #expect(doc.currentImage.size == CGSize(width: 200, height: 100))
        action(doc) { doc.updateImageLayer(id: layer.id, rotation: .pi / 2) }
        #expect(doc.currentImage.size == CGSize(width: 200, height: 100), "100 tall: still fits")
        action(doc) { doc.updateImageLayer(id: layer.id, rect: CGRect(x: 0.5, y: 0.6, width: 0.5, height: 0.2)) }
        #expect(doc.currentImage.size == CGSize(width: 200, height: 120), "now it reaches 20 past the top")
    }

    @Test func aTurnedSelectionIsDrawnTurned() throws {
        // A black 100 × 20 layer in the middle of a white 200 × 100 picture,
        // turned a quarter: black down the middle, white at its old ends.
        let doc = GrabbitDocument(image: nsImage(solidImage(width: 200, height: 100, RGBA(255, 255, 255))))
        doc.undoManager?.groupsByEvent = false
        var layer = ImageLayer(rect: CGRect(x: 0.25, y: 0.4, width: 0.5, height: 0.2),
                               image: solidImage(width: 100, height: 20, RGBA(0, 0, 0)))
        layer.rotation = .pi / 2
        action(doc) { doc.addImageLayer(layer) }
        let out = try #require(doc.withAnnotations(doc.currentImage, displayWidth: 200)
            .cgImage(forProposedRect: nil, context: nil, hints: nil))
        #expect(pixel(out, x: 100, y: 10) == RGBA(0, 0, 0), "near the top, on the centre line")
        #expect(pixel(out, x: 60, y: 50) == RGBA(255, 255, 255), "where its left end was")
    }

    // MARK: Saving

    @Test func turnsAreSavedAndOldFilesLoadUpright() throws {
        var s = Shape(rect: CGRect(x: 0.1, y: 0.1, width: 0.3, height: 0.2), shapeType: .circle,
                      borderWeight: 2, borderColor: .black, fillColor: .clear)
        s.rotation = -0.75
        let data = try JSONEncoder().encode(CodableShape(s))
        #expect(try JSONDecoder().decode(CodableShape.self, from: data).shape.rotation == -0.75)

        // An upright shape writes no rotation key, so files look as before.
        s.rotation = 0
        let upright = String(decoding: try JSONEncoder().encode(CodableShape(s)), as: UTF8.self)
        #expect(!upright.contains("rotation"))
        #expect(try JSONDecoder().decode(CodableShape.self, from: Data(upright.utf8)).shape.rotation == 0)
    }

    @Test func balloonAndLayerTurnsRoundTrip() throws {
        var b = Balloon(rect: CGRect(x: 0.4, y: 0.5, width: 0.3, height: 0.2), shapeType: .rectangle,
                        tails: [], text: "", fontName: "Helvetica", fontSize: 20, textColor: .black,
                        borderWeight: 2, borderColor: .black, fillColor: .white, opacity: 1)
        b.rotation = 1.25
        let bd = try JSONEncoder().encode(CodableBalloon(b))
        #expect(try JSONDecoder().decode(CodableBalloon.self, from: bd).balloon.rotation == 1.25)

        var l = ImageLayer(rect: CGRect(x: 0, y: 0, width: 0.5, height: 0.5),
                           image: solidImage(width: 4, height: 4))
        l.rotation = 0.5
        let ld = try JSONEncoder().encode(try #require(CodableImageLayer(l)))
        #expect(try JSONDecoder().decode(CodableImageLayer.self, from: ld).imageLayer?.rotation == 0.5)
    }
}
