import AppKit
@testable import GrabbitCore

// Helpers shared by the tests.

/// A bitmap whose four quadrants are different colours (in image orientation:
/// top-left, top-right, bottom-left, bottom-right), so a crop shows which part
/// of the image it came from.
struct Quadrants {
    static let topLeft     = RGBA(255, 0, 0)
    static let topRight    = RGBA(0, 255, 0)
    static let bottomLeft  = RGBA(0, 0, 255)
    static let bottomRight = RGBA(255, 255, 0)

    static func image(width: Int, height: Int) -> CGImage {
        let ctx = bitmapContext(width: width, height: height)
        // CGContext's origin is the bottom-left.
        let w = CGFloat(width) / 2, h = CGFloat(height) / 2
        for (rgba, rect) in [(topLeft,     CGRect(x: 0, y: h, width: w, height: h)),
                             (topRight,    CGRect(x: w, y: h, width: w, height: h)),
                             (bottomLeft,  CGRect(x: 0, y: 0, width: w, height: h)),
                             (bottomRight, CGRect(x: w, y: 0, width: w, height: h))] {
            ctx.setFillColor(rgba.cgColor)
            ctx.fill(rect)
        }
        return ctx.makeImage()!
    }
}

/// A solid-colour bitmap.
func solidImage(width: Int, height: Int, _ rgba: RGBA = RGBA(128, 128, 128)) -> CGImage {
    let ctx = bitmapContext(width: width, height: height)
    ctx.setFillColor(rgba.cgColor)
    ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
    return ctx.makeImage()!
}

/// An NSImage whose size in points equals its size in pixels, as Grabbit's
/// library images are.
func nsImage(_ cg: CGImage) -> NSImage {
    NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
}

struct RGBA: Equatable, CustomStringConvertible {
    var r, g, b, a: UInt8
    init(_ r: UInt8, _ g: UInt8, _ b: UInt8, _ a: UInt8 = 255) { self.r = r; self.g = g; self.b = b; self.a = a }
    var cgColor: CGColor {
        CGColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: CGFloat(a) / 255)
    }
    var description: String { "rgba(\(r),\(g),\(b),\(a))" }
}

/// The colour of one pixel, x and y counted from the top-left as in an image.
func pixel(_ image: CGImage, x: Int, y: Int) -> RGBA {
    let ctx = bitmapContext(width: 1, height: 1)
    // Draw so the wanted pixel lands on the context's single pixel.
    ctx.draw(image, in: CGRect(x: -x, y: -(image.height - 1 - y), width: image.width, height: image.height))
    let p = ctx.data!.assumingMemoryBound(to: UInt8.self)
    return RGBA(p[0], p[1], p[2], p[3])
}

private func bitmapContext(width: Int, height: Int) -> CGContext {
    CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
              space: CGColorSpace(name: CGColorSpace.sRGB)!,
              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
}

/// A document holding a fresh image, already "saved" (clean), with undo
/// grouping under the test's control rather than the run loop's.
@MainActor
func makeDocument(width: Int = 200, height: Int = 100) -> GrabbitDocument {
    let doc = GrabbitDocument(image: nsImage(Quadrants.image(width: width, height: height)))
    doc.undoManager?.groupsByEvent = false
    _ = doc.takeSaveSnapshot()
    return doc
}

/// Runs `body` as one undoable user action.
@MainActor
func action(_ doc: GrabbitDocument, _ body: () -> Void) {
    doc.undoManager?.beginUndoGrouping()
    body()
    doc.undoManager?.endUndoGrouping()
}

func arrow(from start: CGPoint = CGPoint(x: 0.1, y: 0.2), to end: CGPoint = CGPoint(x: 0.6, y: 0.7)) -> Arrow {
    Arrow(start: start, end: end, weight: 3, color: .systemRed)
}

/// A unique, empty directory for a test, removed by the caller with `cleanUp`.
func makeTempDirectory() -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("GrabbitTests-\(UUID().uuidString)", isDirectory: true)
    try! FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}
