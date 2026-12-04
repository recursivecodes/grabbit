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

    // MARK: Pasting at the pointer

    private func close(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) < 1e-9 && abs(a.minY - b.minY) < 1e-9
            && abs(a.width - b.width) < 1e-9 && abs(a.height - b.height) < 1e-9
    }

    @Test func aPasteIsCentredOnThePointer() {
        let r = PastePlacement.around(CGPoint(x: 0.5, y: 0.4), size: CGSize(width: 0.2, height: 0.1))
        #expect(close(r, CGRect(x: 0.4, y: 0.35, width: 0.2, height: 0.1)))
    }

    @Test func aPasteNearAnEdgeMovesInJustEnoughToFit() {
        // Centred on the pointer it would hang 0.05 off the right and bottom.
        let r = PastePlacement.around(CGPoint(x: 0.95, y: 0.05), size: CGSize(width: 0.2, height: 0.2))
        #expect(close(r, CGRect(x: 0.8, y: 0, width: 0.2, height: 0.2)))
    }

    @Test func aPasteBiggerThanThePictureStaysCentredOnThePointer() {
        let r = PastePlacement.around(CGPoint(x: 0.5, y: 0.5), size: CGSize(width: 1.5, height: 0.2))
        #expect(close(r, CGRect(x: -0.25, y: 0.4, width: 1.5, height: 0.2)))
    }

    @Test func pastedItemsAreCentredOnThePointerAsAGroup() {
        let doc = makeDocument()
        action(doc) {
            doc.addArrow(arrow(from: CGPoint(x: 0.1, y: 0.1), to: CGPoint(x: 0.3, y: 0.2)))
            doc.addShape(Shape(rect: CGRect(x: 0.2, y: 0.2, width: 0.2, height: 0.1), shapeType: .rectangle,
                               borderWeight: 2, borderColor: .red, fillColor: .clear))
        }
        let clip = doc.clipboard(for: Set(doc.arrows.map(\.id) + doc.shapes.map(\.id)))
        // Together they span 0.1…0.4 across and 0.1…0.3 up: centre (0.25, 0.2).
        #expect(close(clip.bounds!, CGRect(x: 0.1, y: 0.1, width: 0.3, height: 0.2)))

        let offset = PastePlacement.offset(moving: clip.bounds!, to: CGPoint(x: 0.6, y: 0.5))
        action(doc) { doc.paste(clip, offset: offset) }
        #expect(abs(doc.arrows[1].start.x - 0.45) < 1e-9 && abs(doc.arrows[1].start.y - 0.4) < 1e-9)
        #expect(close(doc.shapes[1].rect, CGRect(x: 0.55, y: 0.5, width: 0.2, height: 0.1)))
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

    // MARK: Pressing on an annotation

    @Test(arguments: [
        // tool, on text, selected, picks it up
        (AnnotationTool.select,  false, false, true),    // the Selection tool picks up anything
        (AnnotationTool.none,    false, false, true),
        (AnnotationTool.balloon, false, false, false),   // drawing tools draw over others…
        (AnnotationTool.arrow,   false, false, false),
        (AnnotationTool.shape,   false, false, false),
        (AnnotationTool.step,    false, false, false),
        (AnnotationTool.balloon, false, true,  true),    // …but the selected one can still be moved
        (AnnotationTool.arrow,   true,  false, false),
        (AnnotationTool.text,    true,  false, true),    // the Text tool picks up text to edit it
        (AnnotationTool.text,    false, false, false),   // and writes over anything else
    ])
    func drawingToolsDrawOverAnnotations(tool: AnnotationTool, isText: Bool, isSelected: Bool, grabs: Bool) {
        #expect(AnnotationOverlay.grabsOnPress(tool: tool, isText: isText, isSelected: isSelected) == grabs)
    }
}
