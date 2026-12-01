#!/usr/bin/env swift
// Pure CoreGraphics icon generator. No AppKit / NSApp needed.
//
// The icon: a canvas with a page in its lower-right corner, outlined by a
// selection whose corner sits at the golden section (1/φ² ≈ 0.382) of the icon
// body. Resources/logo.svg is the same design as a 1024 px SVG.
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// Usage: swift make_icon.swift <output-iconset-dir>
let args = CommandLine.arguments
guard args.count > 1 else { print("Usage: make_icon.swift <output.iconset>"); exit(1) }
let outDir = args[1]
try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: CGColorSpaceCreateDeviceRGB(), components: [r, g, b, a])!
}

let canvasColor = rgb(0.569, 0.671, 0.949)   // #91ABF2
let pageColor   = rgb(0.957, 0.937, 0.902)   // #F4EFE6
let lineColor   = rgb(0.078, 0.090, 0.122)   // #14171F

// Geometry, as fractions of the 1024 pt canvas / of the icon body.
let bodyInset:    CGFloat = 100.0 / 1024     // macOS icon grid: 824 pt body in 1024
let cornerRadius: CGFloat = 185.4 / 824      // of the body
let goldenCut:    CGFloat = 1 / pow((1 + sqrt(5)) / 2, 2)   // 0.381966…
let lineWidth:    CGFloat = 0.021            // of the body
let overshoot:    CGFloat = 0.20             // how far the lines run past the corner, of the body

/// Draws the icon into `ctx` (top-left origin) at `size` × `size` pixels.
func drawIcon(ctx: CGContext, size s: CGFloat) {
    let inset = s * bodyInset
    let body = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let bw = body.width
    let bodyPath = CGPath(roundedRect: body, cornerWidth: bw * cornerRadius,
                          cornerHeight: bw * cornerRadius, transform: nil)

    // Drop shadow under the body. Shadow offsets are in device space
    // (y up), so a negative y moves it down.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 14 / 1024), blur: s * 32 / 1024,
                  color: rgb(0, 0, 0, 0.3))
    ctx.setFillColor(canvasColor)
    ctx.addPath(bodyPath); ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(bodyPath); ctx.clip()

    // Canvas, then the page from the golden cut to the bottom-right edge.
    // Selection line width. At small sizes a true-to-scale line would be
    // under a pixel wide, so it's thickened there and snapped to whole
    // pixels (centred on a pixel for an odd width) so it stays crisp.
    var lw = bw * lineWidth
    var cut = body.minX + bw * goldenCut
    if s <= 64 {
        lw = max(1, (lw * 2.6).rounded())
        cut = Int(lw) % 2 == 1 ? floor(cut) + 0.5 : cut.rounded()
    }

    ctx.setFillColor(canvasColor)
    ctx.fill(body)
    ctx.setFillColor(pageColor)
    ctx.fill(CGRect(x: cut, y: cut, width: body.maxX - cut, height: body.maxY - cut))

    // Selection lines along the page's top and left edges, crossing at the
    // corner and running on past it.
    let over = bw * overshoot
    ctx.setStrokeColor(lineColor)
    ctx.setLineWidth(lw)
    ctx.setLineCap(.butt)
    ctx.move(to: CGPoint(x: cut - over, y: cut)); ctx.addLine(to: CGPoint(x: body.maxX, y: cut))
    ctx.move(to: CGPoint(x: cut, y: cut - over)); ctx.addLine(to: CGPoint(x: cut, y: body.maxY))
    ctx.strokePath()

    ctx.restoreGState()
}

func writePNG(_ ctx: CGContext, size: Int, name: String) {
    guard let img = ctx.makeImage() else { return }
    let path = (outDir as NSString).appendingPathComponent(name)
    let url = URL(fileURLWithPath: path) as CFURL
    guard let dest = CGImageDestinationCreateWithURL(url, "public.png" as CFString, 1, nil) else { return }
    CGImageDestinationAddImage(dest, img, nil)
    CGImageDestinationFinalize(dest)
    print("  wrote \(name)")
}

let sizes: [(Int, String)] = [
    (16,   "icon_16x16.png"),
    (32,   "icon_16x16@2x.png"),
    (32,   "icon_32x32.png"),
    (64,   "icon_32x32@2x.png"),
    (128,  "icon_128x128.png"),
    (256,  "icon_128x128@2x.png"),
    (256,  "icon_256x256.png"),
    (512,  "icon_256x256@2x.png"),
    (512,  "icon_512x512.png"),
    (1024, "icon_512x512@2x.png"),
]

for (px, name) in sizes {
    let cs = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(data: nil, width: px, height: px,
                              bitsPerComponent: 8, bytesPerRow: 0,
                              space: cs,
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { continue }
    // Flip to top-left origin
    ctx.translateBy(x: 0, y: CGFloat(px))
    ctx.scaleBy(x: 1, y: -1)
    drawIcon(ctx: ctx, size: CGFloat(px))
    writePNG(ctx, size: px, name: name)
}
print("Icon set written to \(outDir)")
