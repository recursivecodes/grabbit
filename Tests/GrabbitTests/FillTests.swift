import AppKit
import Foundation
import Testing
@testable import GrabbitCore

/// The paint bucket: which pixels a click fills, and filling a document.
@MainActor
@Suite("Fill")
struct FillTests {

    private let white = RGBA(255, 255, 255)
    private let black = RGBA(0, 0, 0)

    /// A white image with a black vertical line down the middle, splitting it
    /// into a left and a right half. `shade` is put at the bottom-left pixel.
    private func splitImage(shade: RGBA? = nil) -> CGImage {
        let ctx = CGContext(data: nil, width: 21, height: 10, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(white.cgColor); ctx.fill(CGRect(x: 0, y: 0, width: 21, height: 10))
        ctx.setFillColor(black.cgColor); ctx.fill(CGRect(x: 10, y: 0, width: 1, height: 10))
        if let shade { ctx.setFillColor(shade.cgColor); ctx.fill(CGRect(x: 0, y: 0, width: 1, height: 1)) }
        return ctx.makeImage()!
    }

    private let red = NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)

    @Test func aFillStopsAtADifferentColour() throws {
        let out = try #require(FloodFill.fill(splitImage(), x: 2, y: 2, color: red, tolerance: 0, global: false))
        #expect(pixel(out, x: 0, y: 0) == RGBA(255, 0, 0))
        #expect(pixel(out, x: 9, y: 9) == RGBA(255, 0, 0))
        #expect(pixel(out, x: 10, y: 5) == black, "the line isn't filled")
        #expect(pixel(out, x: 15, y: 5) == white, "nor what's past it")
    }

    @Test func globalFillsTheColourEverywhere() throws {
        let out = try #require(FloodFill.fill(splitImage(), x: 2, y: 2, color: red, tolerance: 0, global: true))
        #expect(pixel(out, x: 15, y: 5) == RGBA(255, 0, 0))
        #expect(pixel(out, x: 10, y: 5) == black)
    }

    @Test(arguments: [(0.0, false), (0.05, false), (0.1, true)])
    func toleranceTakesInNearbyColours(tolerance: CGFloat, filled: Bool) throws {
        // The corner pixel is 20 levels off white: 7.8% of the range.
        let img = splitImage(shade: RGBA(235, 235, 235))
        let out = try #require(FloodFill.fill(img, x: 2, y: 2, color: red, tolerance: tolerance, global: false))
        #expect((pixel(out, x: 0, y: 9) == RGBA(255, 0, 0)) == filled)
    }

    @Test func fillingWithClearErases() throws {
        let out = try #require(FloodFill.fill(splitImage(), x: 2, y: 2, color: .clear, tolerance: 0, global: false))
        #expect(pixel(out, x: 2, y: 2).a == 0)
        #expect(pixel(out, x: 15, y: 2) == white)
    }

    @Test func fillingWithTheSameColourChangesNothing() {
        #expect(FloodFill.fill(splitImage(), x: 2, y: 2, color: .white, tolerance: 0, global: false) == nil)
    }

    @Test func aFillReachesRoundCorners() throws {
        // A white U inside black: the fill has to go down one arm, along the
        // bottom and up the other.
        let ctx = CGContext(data: nil, width: 7, height: 7, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(black.cgColor); ctx.fill(CGRect(x: 0, y: 0, width: 7, height: 7))
        ctx.setFillColor(white.cgColor)
        ctx.fill(CGRect(x: 1, y: 1, width: 1, height: 5))   // left arm
        ctx.fill(CGRect(x: 1, y: 1, width: 5, height: 1))   // bottom
        ctx.fill(CGRect(x: 5, y: 1, width: 1, height: 5))   // right arm
        let out = try #require(FloodFill.fill(ctx.makeImage()!, x: 1, y: 1, color: red, tolerance: 0, global: false))
        #expect(pixel(out, x: 5, y: 1) == RGBA(255, 0, 0), "the top of the other arm")
        #expect(pixel(out, x: 3, y: 3) == black)
    }

    // MARK: Document

    /// `doc.fill` as one undoable action.
    private func fill(_ doc: GrabbitDocument, at p: CGPoint, global: Bool = false) -> Bool {
        var done = false
        action(doc) { done = doc.fill(at: p, color: red, tolerance: 0, global: global) }
        return done
    }

    @Test func fillingTheDocumentChangesThePictureAndUndoes() throws {
        let doc = makeDocument(width: 200, height: 100)
        // Bottom-right quadrant (normalized y=0 is the bottom).
        #expect(fill(doc, at: CGPoint(x: 0.75, y: 0.25)))
        #expect(doc.undoManager?.undoActionName == "Fill")

        let img = try #require(doc.takeSaveSnapshot()?.newBaseImage, "the picture is saved")
        #expect(pixel(img, x: 150, y: 75) == RGBA(255, 0, 0))
        #expect(pixel(img, x: 50, y: 75) == Quadrants.bottomLeft)
        #expect(pixel(img, x: 150, y: 25) == Quadrants.topRight)

        doc.undoManager?.undo()
        let back = try #require(doc.takeSaveSnapshot()?.newBaseImage)
        #expect(pixel(back, x: 150, y: 75) == Quadrants.bottomRight)
    }

    @Test func theLensAndTheFillAgreeOnThePixel() throws {
        // 200 × 100 with a 10 border: shown 220 × 120, y up; pixels y down.
        let doc = makeDocument(width: 200, height: 100)
        doc.borderEnabled = true; doc.borderWeight = 10
        let corner = try #require(doc.basePixel(at: CGPoint(x: 10.5 / 220, y: 109.5 / 120)))
        #expect(corner.x == 0 && corner.y == 0, "top-left pixel")
        let last = try #require(doc.basePixel(at: CGPoint(x: 209.5 / 220, y: 10.5 / 120)))
        #expect(last.x == 199 && last.y == 99, "bottom-right pixel")
        #expect(doc.basePixel(at: CGPoint(x: 5.0 / 220, y: 0.5)) == nil, "on the border")
    }

    @Test func clicksOnTheBorderFillNothing() {
        let doc = makeDocument(width: 200, height: 100)
        doc.borderEnabled = true; doc.borderWeight = 10   // shown: 220 × 120
        #expect(!fill(doc, at: CGPoint(x: 0.02, y: 0.5)))
        #expect(!doc.isDirty)
        // Just inside the border is the picture's left edge (its blue
        // bottom-left quarter; the fill is red).
        #expect(fill(doc, at: CGPoint(x: 11.0 / 220, y: 0.25)))
    }

    @Test func highDensityImagesKeepTheirPixels() throws {
        let doc = GrabbitDocument(image: NSImage(cgImage: Quadrants.image(width: 400, height: 200),
                                                 size: NSSize(width: 200, height: 100)))
        doc.undoManager?.groupsByEvent = false
        #expect(fill(doc, at: CGPoint(x: 0.75, y: 0.75)))   // the green top-right
        let cg = try #require(doc.currentImage.cgImage(forProposedRect: nil, context: nil, hints: nil))
        #expect(doc.currentImage.size == CGSize(width: 200, height: 100))
        #expect(cg.width == 400 && cg.height == 200)
        #expect(pixel(cg, x: 390, y: 10) == RGBA(255, 0, 0))
        #expect(pixel(cg, x: 199, y: 10) == Quadrants.topLeft)
        #expect(pixel(cg, x: 390, y: 101) == Quadrants.bottomRight)
    }

    // MARK: Recent styles

    @Test func recentFillStylesKeepColourToleranceAndGlobal() {
        let key = "test.fillStyles.\(UUID().uuidString)"
        defer { UserDefaults.standard.removeObject(forKey: key) }
        let lib = StyleLibrary<FillStyle>(key: key)
        let a = FillStyle(color: .systemBlue, tolerance: 0.1, global: false)
        let b = FillStyle(color: .systemBlue, tolerance: 0.1, global: true)
        lib.record(a); lib.record(b); lib.record(a)
        #expect(lib.entries.map(\.style) == [a, b])
        #expect(StyleLibrary<FillStyle>(key: key).entries.map(\.style) == [a, b])
    }
}
