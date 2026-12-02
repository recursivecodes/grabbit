import AppKit

/// The Fill tool's lens: a round magnifier centred on the pointer, showing the
/// picture's pixels enlarged, with a fine crosshair around the pixel a click
/// would fill from.
///
/// It lies over the scroll view, unscaled, so it's the same size at any zoom,
/// and never takes clicks: they go through to the canvas below.
final class LoupeView: NSView {

    static let diameter: CGFloat = 120
    /// Size of one picture pixel in the lens, in screen points.
    static let cell: CGFloat = 5

    private var image: CGImage?
    private var target = (x: 0, y: 0)

    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: Self.diameter, height: Self.diameter))
        isHidden = true
    }

    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// Shows the lens centred on `center` (in the superview's coordinates),
    /// magnifying `image` around pixel (`x`, `y`), counted from the top-left.
    func show(at center: CGPoint, image: CGImage, x: Int, y: Int) {
        let d = Self.diameter
        setFrameOrigin(CGPoint(x: (center.x - d / 2).rounded(), y: (center.y - d / 2).rounded()))
        if self.image !== image || target != (x, y) {
            self.image = image; target = (x, y)
            needsDisplay = true
        }
        isHidden = false
    }

    func hide() {
        isHidden = true
        image = nil
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let image, let ctx = NSGraphicsContext.current?.cgContext else { return }
        let lens = bounds.insetBy(dx: 0.5, dy: 0.5)
        let circle = NSBezierPath(ovalIn: lens)
        let c = Self.cell
        // The target pixel's cell sits in the middle; enough pixels around it
        // to fill the lens.
        let mid = CGPoint(x: bounds.midX, y: bounds.midY)
        let reach = Int((Self.diameter / 2 / c).rounded(.up)) + 1

        NSGraphicsContext.saveGraphicsState()
        circle.addClip()
        // Checkerboard under see-through pixels.
        NSColor.white.setFill(); bounds.fill()
        NSColor(white: 0.85, alpha: 1).setFill()
        for row in -reach...reach {
            for col in -reach...reach where (row + col) & 1 == 0 {
                CGRect(x: mid.x - c / 2 + CGFloat(col) * c, y: mid.y - c / 2 + CGFloat(row) * c,
                       width: c, height: c).fill()
            }
        }
        // The pixels: crop to the ones that show (clamped to the image), and
        // draw them enlarged without smoothing.
        let x0 = max(0, target.x - reach), x1 = min(image.width - 1, target.x + reach)
        let y0 = max(0, target.y - reach), y1 = min(image.height - 1, target.y + reach)
        if x0 <= x1, y0 <= y1,
           let part = image.cropping(to: CGRect(x: x0, y: y0, width: x1 - x0 + 1, height: y1 - y0 + 1)) {
            ctx.interpolationQuality = .none
            // Image rows count down from the top; the view's y counts up.
            let left = mid.x - c / 2 - CGFloat(target.x - x0) * c
            let top  = mid.y + c / 2 + CGFloat(target.y - y0) * c
            ctx.draw(part, in: CGRect(x: left, y: top - CGFloat(part.height) * c,
                                      width: CGFloat(part.width) * c, height: CGFloat(part.height) * c))
        }

        // Fine crosshair, stopping short of the target pixel, which gets a
        // thin outline so its own colour stays visible. Dark or light,
        // whichever shows against that pixel.
        let ink = Self.inkColor(for: image, x: target.x, y: target.y)
        ink.setStroke()
        let px = 1 / (window?.backingScaleFactor ?? 2)   // one screen pixel
        let cellRect = CGRect(x: mid.x - c / 2, y: mid.y - c / 2, width: c, height: c)
        let hair = NSBezierPath()
        hair.lineWidth = px
        let gap = c / 2 + 3
        hair.move(to: CGPoint(x: lens.minX, y: mid.y)); hair.line(to: CGPoint(x: mid.x - gap, y: mid.y))
        hair.move(to: CGPoint(x: mid.x + gap, y: mid.y)); hair.line(to: CGPoint(x: lens.maxX, y: mid.y))
        hair.move(to: CGPoint(x: mid.x, y: lens.minY)); hair.line(to: CGPoint(x: mid.x, y: mid.y - gap))
        hair.move(to: CGPoint(x: mid.x, y: mid.y + gap)); hair.line(to: CGPoint(x: mid.x, y: lens.maxY))
        hair.stroke()
        let box = NSBezierPath(rect: cellRect.insetBy(dx: -px / 2, dy: -px / 2))
        box.lineWidth = px
        box.stroke()
        NSGraphicsContext.restoreGraphicsState()

        // The rim: a thin line, no shadow.
        NSColor(white: 0.3, alpha: 0.9).setStroke()
        circle.lineWidth = 1
        circle.stroke()
    }

    /// Black over light pixels, white over dark ones.
    private static func inkColor(for image: CGImage, x: Int, y: Int) -> NSColor {
        guard let one = image.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)),
              let ctx = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = ctx.data else { return .black }
        // Over white, so a see-through pixel counts as light.
        ctx.setFillColor(.white); ctx.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
        ctx.draw(one, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        let p = data.assumingMemoryBound(to: UInt8.self)
        let luma = 0.299 * Double(p[0]) + 0.587 * Double(p[1]) + 0.114 * Double(p[2])
        return luma > 140 ? .black : .white
    }
}
