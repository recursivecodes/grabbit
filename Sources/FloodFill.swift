import AppKit

/// The paint bucket: recolours the pixels that match the one clicked.
enum FloodFill {

    /// Fills from pixel (`x`, `y`), counted from the top-left as in an image.
    ///
    /// A pixel matches when none of its channels (red, green, blue, alpha)
    /// differs from the clicked pixel's by more than `tolerance` (0–1, where 0
    /// is an exact match and 1 matches everything). Normally only matching
    /// pixels connected to the clicked one (side by side, not diagonally) are
    /// filled; with `global`, every matching pixel in the image is.
    ///
    /// Matching pixels are replaced with `color`, its alpha included, so a
    /// clear colour erases. Returns nil when (`x`, `y`) is outside the image or
    /// nothing would change.
    static func fill(_ image: CGImage, x: Int, y: Int, color: NSColor,
                     tolerance: CGFloat, global: Bool) -> CGImage? {
        let w = image.width, h = image.height
        guard x >= 0, y >= 0, x < w, y < h else { return nil }

        // Work in the image's own colour space so the pixels left alone don't change.
        let space = image.colorSpace.flatMap { $0.model == .rgb && $0.supportsOutput ? $0 : nil }
            ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = ctx.data else { return nil }
        ctx.setBlendMode(.copy)
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let px = data.bindMemory(to: UInt8.self, capacity: w * h * 4)   // RGBA, top row first

        let paint = premultipliedBytes(color, in: space)
        let seed = Int(y * w + x) * 4
        let s0 = Int(px[seed]), s1 = Int(px[seed + 1]), s2 = Int(px[seed + 2]), s3 = Int(px[seed + 3])
        let limit = Int((max(0, min(1, tolerance)) * 255).rounded())

        func matches(_ i: Int) -> Bool {
            let p = i * 4
            return abs(Int(px[p]) - s0) <= limit && abs(Int(px[p + 1]) - s1) <= limit
                && abs(Int(px[p + 2]) - s2) <= limit && abs(Int(px[p + 3]) - s3) <= limit
        }
        var changed = false
        func set(_ i: Int) {
            let p = i * 4
            if !changed {
                changed = px[p] != paint.0 || px[p + 1] != paint.1 || px[p + 2] != paint.2 || px[p + 3] != paint.3
            }
            px[p] = paint.0; px[p + 1] = paint.1; px[p + 2] = paint.2; px[p + 3] = paint.3
        }

        if global {
            for i in 0..<(w * h) where matches(i) { set(i) }
        } else {
            // Scanline fill: fill a whole run of a row, then look for runs to
            // continue in the rows above and below it.
            var done = [Bool](repeating: false, count: w * h)
            func open(_ x: Int, _ y: Int) -> Bool { let i = y * w + x; return !done[i] && matches(i) }
            var stack = [(x, y)]
            while let (sx, sy) = stack.popLast() {
                guard open(sx, sy) else { continue }
                var l = sx, r = sx
                while l > 0, open(l - 1, sy) { l -= 1 }
                while r < w - 1, open(r + 1, sy) { r += 1 }
                for cx in l...r { done[sy * w + cx] = true; set(sy * w + cx) }
                for ny in [sy - 1, sy + 1] where ny >= 0 && ny < h {
                    var cx = l
                    while cx <= r {
                        if open(cx, ny) {
                            stack.append((cx, ny))
                            while cx <= r, open(cx, ny) { cx += 1 }
                        } else {
                            cx += 1
                        }
                    }
                }
            }
        }
        return changed ? ctx.makeImage() : nil
    }

    /// `color` as premultiplied 8-bit RGBA in `space`.
    private static func premultipliedBytes(_ color: NSColor, in space: CGColorSpace)
        -> (UInt8, UInt8, UInt8, UInt8) {
        let c = NSColorSpace(cgColorSpace: space).flatMap { color.usingColorSpace($0) }
            ?? color.usingColorSpace(.sRGB) ?? .black
        func byte(_ v: CGFloat) -> UInt8 { UInt8(max(0, min(255, (v * 255).rounded()))) }
        let a = c.alphaComponent
        return (byte(c.redComponent * a), byte(c.greenComponent * a), byte(c.blueComponent * a), byte(a))
    }
}
