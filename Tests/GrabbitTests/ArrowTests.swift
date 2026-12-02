import AppKit
import Foundation
import Testing
@testable import GrabbitCore

/// Arrow styles (heads and line) and bending an arrow into a curve.
@MainActor
@Suite("Arrows")
struct ArrowTests {

    private func close(_ a: CGPoint, _ b: CGPoint, _ tol: CGFloat = 1e-9) -> Bool {
        abs(a.x - b.x) < tol && abs(a.y - b.y) < tol
    }

    // MARK: Curve geometry

    @Test func aBentArrowPassesThroughItsBendPointHalfway() {
        let s = CGPoint(x: 0, y: 0), e = CGPoint(x: 100, y: 0), m = CGPoint(x: 40, y: 30)
        #expect(close(ArrowGeometry.point(at: 0.5, start: s, end: e, bend: m), m))
        #expect(close(ArrowGeometry.point(at: 0, start: s, end: e, bend: m), s))
        #expect(close(ArrowGeometry.point(at: 1, start: s, end: e, bend: m), e))
    }

    @Test func theMiddleHandleOfAStraightArrowIsHalfwayAlong() {
        let m = ArrowGeometry.middle(start: CGPoint(x: 0, y: 0), end: CGPoint(x: 10, y: 20), bend: nil)
        #expect(m == CGPoint(x: 5, y: 10))
    }

    @Test func clicksNearTheCurveHitItAndClicksOnTheOldStraightLineDont() {
        let s = CGPoint(x: 0, y: 0), e = CGPoint(x: 100, y: 0), m = CGPoint(x: 50, y: 40)
        #expect(ArrowGeometry.distance(from: CGPoint(x: 50, y: 41), start: s, end: e, bend: m) < 2)
        #expect(ArrowGeometry.distance(from: CGPoint(x: 50, y: 0), start: s, end: e, bend: m) > 30)
        #expect(ArrowGeometry.distance(from: CGPoint(x: 50, y: 3), start: s, end: e, bend: nil) == 3)
    }

    @Test func theBoundsIncludeTheCurve() {
        let b = ArrowGeometry.bounds(start: CGPoint(x: 0, y: 0), end: CGPoint(x: 100, y: 0),
                                     bend: CGPoint(x: 50, y: 40))
        #expect(abs(b.maxY - 40) < 0.5 && b.minY == 0)
    }

    @Test(arguments: [
        // Stretching the arrow stretches the bend with it.
        (CGPoint(x: 0, y: 0), CGPoint(x: 20, y: 0), CGPoint(x: 10, y: 6)),
        // Turning it a quarter turn turns the bend too.
        (CGPoint(x: 0, y: 0), CGPoint(x: 0, y: 10), CGPoint(x: -3, y: 5)),
        // Moving it moves the bend the same way.
        (CGPoint(x: 5, y: 5), CGPoint(x: 15, y: 5), CGPoint(x: 10, y: 8)),
    ])
    func theBendKeepsItsPlaceWhenTheEndsMove(s1: CGPoint, e1: CGPoint, expected: CGPoint) {
        let moved = ArrowGeometry.movedBend(CGPoint(x: 5, y: 3), from: CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0),
                                            to: s1, e1)
        #expect(close(moved, expected))
    }

    // MARK: Document

    @Test func bendingAndStylingUndoAsOneStepEach() {
        let doc = makeDocument()
        let a = arrow()
        action(doc) { doc.addArrow(a) }
        action(doc) { doc.updateArrow(id: a.id, bend: CGPoint(x: 0.5, y: 0.9)) }
        action(doc) { doc.updateArrow(id: a.id, startHead: .dot, endHead: .filled, lineStyle: .dashed) }

        let styled = doc.arrows[0]
        #expect(styled.bend == CGPoint(x: 0.5, y: 0.9))
        #expect(styled.startHead == .dot && styled.endHead == .filled && styled.lineStyle == .dashed)

        doc.undoManager?.undo()
        #expect(doc.arrows[0].startHead == .none && doc.arrows[0].lineStyle == .solid)
        #expect(doc.arrows[0].bend != nil, "only the style change undone")
        doc.undoManager?.undo()
        #expect(doc.arrows[0].bend == nil)
        doc.undoManager?.redo()
        #expect(doc.arrows[0].bend == CGPoint(x: 0.5, y: 0.9))
    }

    @Test func passingNilStraightensButLeavingBendOutKeepsIt() {
        let doc = makeDocument()
        var a = arrow(); a.bend = CGPoint(x: 0.3, y: 0.8)
        action(doc) { doc.addArrow(a) }
        action(doc) { doc.updateArrow(id: a.id, weight: 9) }
        #expect(doc.arrows[0].bend == CGPoint(x: 0.3, y: 0.8))
        let straight: CGPoint? = nil
        action(doc) { doc.updateArrow(id: a.id, bend: straight) }
        #expect(doc.arrows[0].bend == nil)
    }

    @Test func theCanvasGrowingKeepsTheCurveInPlace() {
        let doc = makeDocument(width: 200, height: 100)
        var a = arrow(); a.bend = CGPoint(x: 0.5, y: 0.9)
        action(doc) { doc.addArrow(a) }
        action(doc) { doc.setCanvas(shownRect: CGRect(x: -0.25, y: 0, width: 1.25, height: 1)) }
        #expect(close(doc.arrows[0].bend!, CGPoint(x: 150.0 / 250, y: 0.9)))
    }

    @Test func pastedArrowsKeepTheirBendAndStyle() {
        let doc = makeDocument()
        var a = arrow(); a.bend = CGPoint(x: 0.3, y: 0.8); a.lineStyle = .dotted; a.startHead = .bar
        var clip = AnnotationClipboard(); clip.arrows = [a]
        action(doc) { doc.paste(clip, offset: CGVector(dx: 0.1, dy: -0.1)) }
        let pasted = doc.arrows[0]
        #expect(close(pasted.bend!, CGPoint(x: 0.4, y: 0.7)))
        #expect(pasted.lineStyle == .dotted && pasted.startHead == .bar)
    }

    // MARK: Saving

    @Test func stylesAndBendsRoundTrip() throws {
        var a = arrow(); a.bend = CGPoint(x: 0.25, y: 0.75)
        a.startHead = .filled; a.endHead = .dot; a.lineStyle = .dashDot
        let data = try JSONEncoder().encode(CodableArrow(a))
        let back = try JSONDecoder().decode(CodableArrow.self, from: data).arrow
        #expect(back.bend == a.bend)
        #expect(back.startHead == .filled && back.endHead == .dot && back.lineStyle == .dashDot)
    }

    @Test func arrowsSavedBeforeStylesExistedLoadAsPlainArrows() throws {
        // A sidecar from an earlier version has none of the new keys.
        let old = #"""
        {"id":"\#(UUID().uuidString)","zOrder":1,"start":{"x":0.1,"y":0.2},"end":{"x":0.6,"y":0.7},
         "weight":3,"color":{"r":1,"g":0,"b":0,"a":1}}
        """#
        let a = try JSONDecoder().decode(CodableArrow.self, from: Data(old.utf8)).arrow
        #expect(a.startHead == .none && a.endHead == .open && a.lineStyle == .solid && a.bend == nil)
    }

    // MARK: Recent styles

    @Test func recentArrowStylesIgnoreColourNoiseAndPutTheNewestFirst() {
        let key = "test.arrowStyles.\(UUID().uuidString)"
        defer { UserDefaults.standard.removeObject(forKey: key) }
        let lib = StyleLibrary<ArrowStyle>(key: key)
        let red = ArrowStyle(weight: 3, color: .systemRed, startHead: .none, endHead: .open, lineStyle: .solid)
        let dashed = ArrowStyle(weight: 3, color: .systemRed, startHead: .none, endHead: .open, lineStyle: .dashed)
        lib.record(red)
        lib.record(dashed)
        lib.record(ArrowStyle(weight: 3.001, color: .systemRed, startHead: .none, endHead: .open, lineStyle: .solid))
        #expect(lib.entries.map(\.style) == [red, dashed])

        // And they're kept for next time.
        #expect(StyleLibrary<ArrowStyle>(key: key).entries.map(\.style) == [red, dashed])
    }
}
