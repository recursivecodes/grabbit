import AppKit
import Testing
@testable import GrabbitCore

/// Copying a region of the screenshot and pasting it back.
@MainActor
@Suite("Selection and paste")
struct SelectionAndPasteTests {

    // MARK: Copying pixels

    @Test(arguments: [
        // Normalized rect (y=0 at the bottom) → the quadrant it should copy.
        (CGRect(x: 0,   y: 0.5, width: 0.5, height: 0.5), Quadrants.topLeft),
        (CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5), Quadrants.topRight),
        (CGRect(x: 0,   y: 0,   width: 0.5, height: 0.5), Quadrants.bottomLeft),
        (CGRect(x: 0.5, y: 0,   width: 0.5, height: 0.5), Quadrants.bottomRight),
    ])
    func copiesTheSelectedPixels(rect: CGRect, expected: RGBA) throws {
        let doc = makeDocument(width: 200, height: 100)
        let copied = try #require(doc.basePixels(in: rect))
        #expect(copied.width == 100 && copied.height == 50, "real pixels, not scaled")
        #expect(pixel(copied, x: 0, y: 0) == expected)
        #expect(pixel(copied, x: 99, y: 49) == expected)
    }

    @Test func aSelectionOutsideTheImageCopiesNothing() {
        let doc = makeDocument()
        #expect(doc.basePixels(in: CGRect(x: 1.2, y: 1.2, width: 0.3, height: 0.3)) == nil)
        #expect(doc.basePixels(in: .zero) == nil)
    }

    // MARK: Where a paste lands

    @Test(arguments: [
        // (pasted pixels, image it's pasted into)
        (CGSize(width: 240, height: 60),  CGSize(width: 800,  height: 245)),
        (CGSize(width: 240, height: 60),  CGSize(width: 1000, height: 1800)),  // the stretched-paste bug
        (CGSize(width: 3000, height: 500), CGSize(width: 1000, height: 1800)), // too big: scaled down
        (CGSize(width: 50, height: 400),  CGSize(width: 1920, height: 1080)),
    ])
    func pastedImagesKeepTheirShape(pixels: CGSize, base: CGSize) {
        let r = PastePlacement.centred(pixelSize: pixels, in: base)
        let shownW = r.width * base.width, shownH = r.height * base.height
        #expect(abs(shownW / shownH - pixels.width / pixels.height) < 0.001)
        #expect(r.minX >= 0 && r.minY >= 0 && r.maxX <= 1 && r.maxY <= 1)
        #expect(abs(r.midX - 0.5) < 0.0001 && abs(r.midY - 0.5) < 0.0001, "centred")
    }

    @Test func aSmallPasteIsShownAtItsRealSize() {
        let r = PastePlacement.centred(pixelSize: CGSize(width: 240, height: 60),
                                       in: CGSize(width: 1000, height: 1800))
        #expect(abs(r.width * 1000 - 240) < 0.001 && abs(r.height * 1800 - 60) < 0.001)
    }

    @Test func aPasteBackLandsBesideTheOriginal() {
        let copied = CGRect(x: 0.2, y: 0.3, width: 0.25, height: 0.25)
        let r = PastePlacement.nearOriginal(copied, nudge: CGSize(width: 0.01, height: 0.02))
        #expect(r.size == copied.size)
        #expect(abs(r.minX - 0.21) < 0.0001 && abs(r.minY - 0.28) < 0.0001, "right and down a little")
    }

    @Test func aPasteBackStaysInsideTheImage() {
        let copied = CGRect(x: 0.75, y: 0, width: 0.25, height: 0.25)   // bottom-right corner
        let r = PastePlacement.nearOriginal(copied, nudge: CGSize(width: 0.05, height: 0.05))
        #expect(r.maxX <= 1 && r.minY >= 0)
    }

    // MARK: Pasting annotations

    @Test func pastedAnnotationsAreNewCopiesOnTop() {
        let doc = makeDocument()
        var original = arrow()
        action(doc) { doc.addArrow(original); original = doc.arrows[0] }
        action(doc) {
            doc.addShape(Shape(rect: CGRect(x: 0.5, y: 0.5, width: 0.1, height: 0.1), shapeType: .rectangle,
                               borderWeight: 2, borderColor: .red, fillColor: .clear))
        }
        let clip = doc.clipboard(for: [original.id])

        var ids = Set<UUID>()
        action(doc) { ids = doc.paste(clip, offset: CGVector(dx: 0.1, dy: -0.1)) }

        #expect(doc.arrows.count == 2)
        let pasted = doc.arrows[1]
        #expect(ids == [pasted.id] && pasted.id != original.id)
        #expect(abs(pasted.start.x - (original.start.x + 0.1)) < 0.0001)
        #expect(abs(pasted.start.y - (original.start.y - 0.1)) < 0.0001)
        #expect(pasted.zOrder > doc.shapes[0].zOrder, "above everything already there")
    }

    @Test func aPasteUndoesInOneStep() {
        let doc = makeDocument()
        action(doc) { doc.addArrow(arrow()); doc.addArrow(arrow()) }
        let clip = doc.clipboard(for: Set(doc.arrows.map(\.id)))
        action(doc) { doc.paste(clip, offset: .zero) }
        #expect(doc.arrows.count == 4)
        doc.undoManager?.undo()
        #expect(doc.arrows.count == 2)
    }

    @Test func cuttingLeavesAHoleAndALayer() throws {
        let doc = makeDocument(width: 200, height: 100)
        let topLeft = CGRect(x: 0, y: 0.5, width: 0.5, height: 0.5)
        let pixels = try #require(doc.basePixels(in: topLeft))
        action(doc) { doc.cutRegion(topLeft, toLayer: ImageLayer(rect: topLeft, image: pixels)) }

        #expect(doc.imageLayers.count == 1)
        let base = try #require(doc.pixelExactCGImage(doc.currentImage))
        #expect(pixel(base, x: 10, y: 10).a == 0, "cut area is transparent")
        #expect(pixel(base, x: 150, y: 80) == Quadrants.bottomRight, "the rest is untouched")
        #expect(doc.takeSaveSnapshot()?.newBaseImage != nil, "the cut base gets saved")
    }
}
