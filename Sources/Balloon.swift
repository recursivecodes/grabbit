import AppKit

// MARK: - Balloon

/// A speech / callout balloon: a body (rectangle, rounded rectangle or ellipse)
/// holding centred text, with any number of tails pointing at things.
struct Balloon {
    var id = UUID()
    var zOrder: Int = 0
    var rect: CGRect          // body, normalized 0-1 relative to imageDisplayRect, y=0 at bottom
    var shapeType: ShapeType  // .circle is drawn as an ellipse filling `rect`
    var tails: [CGPoint]      // tail tips, normalized like `rect`
    var text: String
    var fontName: String
    var fontSize: CGFloat     // display points, scaled for export like text annotations
    var textColor: NSColor
    var borderWeight: CGFloat // display points, scaled for export
    var borderColor: NSColor
    var fillColor: NSColor
    var opacity: CGFloat      // 0-1, applied to the whole balloon
    /// Turn of the body about its centre, in radians (see `Rotation`). The
    /// tail tips are where they point, unturned.
    var rotation: CGFloat = 0
}

// MARK: - Geometry + drawing
//
// Everything here works in whatever coordinate space the caller uses (view
// points in the editor, pixels for export); `scale` converts the balloon's
// display-point sizes (font, border, tail width, corner radius) into it.

enum BalloonGeometry {

    static func font(for b: Balloon, scale: CGFloat) -> NSFont {
        NSFont(name: b.fontName, size: b.fontSize * scale)
            ?? NSFont.boldSystemFont(ofSize: b.fontSize * scale)
    }

    /// Corner radius of a rounded body: a quarter of the short side, capped.
    static func cornerRadius(for r: CGRect, scale: CGFloat) -> CGFloat {
        min(20 * scale, min(r.width, r.height) / 4)
    }

    static func bodyPath(_ r: CGRect, shapeType: ShapeType, scale: CGFloat) -> NSBezierPath {
        switch shapeType {
        case .rectangle:
            return NSBezierPath(rect: r)
        case .roundedRectangle:
            let cr = cornerRadius(for: r, scale: scale)
            return NSBezierPath(roundedRect: r, xRadius: cr, yRadius: cr)
        case .circle:
            return NSBezierPath(ovalIn: r)
        }
    }

    /// True if `p` lies inside the body shape (used to drop a tail back onto it).
    /// The body of a balloon drawn by dragging from what its tail points at
    /// (`tip`) to `cursor`: a body of `size` centred on the cursor, pushed
    /// further along the drag when needed so the tip stays at least `gap`
    /// outside it (so there's always a tail to see). Nil for a drag too short
    /// to be one, which counts as a click.
    static func dragOutBody(tip: CGPoint, cursor: CGPoint, size: CGSize, gap: CGFloat = 16) -> CGRect? {
        let dx = cursor.x - tip.x, dy = cursor.y - tip.y, dist = hypot(dx, dy)
        guard dist >= 12 else { return nil }
        let ux = dx / dist, uy = dy / dist
        // How far the centre must be from the tip, along the drag, for the tip
        // to be outside the body (grown by `gap`).
        let hw = size.width / 2 + gap, hh = size.height / 2 + gap
        let tx = abs(ux) > 1e-9 ? hw / abs(ux) : .greatestFiniteMagnitude
        let ty = abs(uy) > 1e-9 ? hh / abs(uy) : .greatestFiniteMagnitude
        let t = max(dist, min(tx, ty))
        return CGRect(x: tip.x + ux * t - size.width / 2, y: tip.y + uy * t - size.height / 2,
                      width: size.width, height: size.height)
    }

    static func bodyContains(_ p: CGPoint, body r: CGRect, shapeType: ShapeType) -> Bool {
        let r = r.standardized
        guard r.width > 0, r.height > 0 else { return false }
        if shapeType == .circle {
            let dx = (p.x - r.midX) / (r.width / 2), dy = (p.y - r.midY) / (r.height / 2)
            return dx * dx + dy * dy <= 1
        }
        return r.contains(p)
    }

    /// Width of a tail where it joins the body.
    static func tailBaseWidth(for r: CGRect, scale: CGFloat) -> CGFloat {
        let short = min(r.width, r.height)
        return max(2, min(max(short * 0.3, 10 * scale), 36 * scale, short * 0.8))
    }

    /// The tail's triangle (base, tip, base), or nil if the tip is inside the body.
    /// The base sits inside the body, so the visible tail emerges from the edge
    /// and the outline merges cleanly with the body.
    static func tailTriangle(body r: CGRect, shapeType: ShapeType, tip: CGPoint,
                             scale: CGFloat) -> [CGPoint]? {
        let r = r.standardized
        guard r.width > 0, r.height > 0,
              !bodyContains(tip, body: r, shapeType: shapeType) else { return nil }
        let c = CGPoint(x: r.midX, y: r.midY)
        let dx = tip.x - c.x, dy = tip.y - c.y
        let len = hypot(dx, dy)
        guard len > 0 else { return nil }
        let ux = dx / len, uy = dy / len
        let a = r.width / 2, b = r.height / 2

        // Distance from the centre to the body's edge along the tail direction.
        let edge: CGFloat
        if shapeType == .circle {
            edge = 1 / sqrt((ux / a) * (ux / a) + (uy / b) * (uy / b))
        } else {
            let ex = abs(ux) > 1e-6 ? a / abs(ux) : .greatestFiniteMagnitude
            let ey = abs(uy) > 1e-6 ? b / abs(uy) : .greatestFiniteMagnitude
            edge = min(ex, ey)
        }

        let w = tailBaseWidth(for: r, scale: scale)
        let baseDist = max(0, edge - w)            // base centre: one width inside the edge
        let bc = CGPoint(x: c.x + ux * baseDist, y: c.y + uy * baseDist)
        let px = -uy * w / 2, py = ux * w / 2       // half-width, perpendicular
        // Keep both base corners inside the body (matters near corners / tight curves).
        let inner = r.insetBy(dx: min(2, a / 2), dy: min(2, b / 2))
        func inside(_ p: CGPoint) -> CGPoint {
            var q = p
            for _ in 0..<12 where !bodyContains(q, body: inner, shapeType: shapeType) {
                q = CGPoint(x: c.x + (q.x - c.x) * 0.8, y: c.y + (q.y - c.y) * 0.8)  // 20% toward centre
            }
            return q
        }
        return [inside(CGPoint(x: bc.x + px, y: bc.y + py)), tip,
                inside(CGPoint(x: bc.x - px, y: bc.y - py))]
    }

    /// Body plus all tails as one path whose sub-paths share a winding
    /// direction, so a non-zero fill paints their union.
    static func outlinePath(body r: CGRect, shapeType: ShapeType, tips: [CGPoint],
                            scale: CGFloat) -> NSBezierPath {
        let path = bodyPath(r.standardized, shapeType: shapeType, scale: scale)
        let bodyCCW = signedArea(path) >= 0
        for tip in tips {
            guard var tri = tailTriangle(body: r, shapeType: shapeType, tip: tip, scale: scale)
            else { continue }
            let cross = (tri[1].x - tri[0].x) * (tri[2].y - tri[0].y)
                      - (tri[1].y - tri[0].y) * (tri[2].x - tri[0].x)
            if (cross >= 0) != bodyCCW { tri.reverse() }
            path.move(to: tri[0]); path.line(to: tri[1]); path.line(to: tri[2]); path.close()
        }
        path.windingRule = .nonZero
        return path
    }

    /// The area the text is laid out in (centred within it).
    static func textArea(body r: CGRect, shapeType: ShapeType, borderWeight: CGFloat,
                         fontSize: CGFloat) -> CGRect {
        let r = r.standardized
        // An ellipse's largest inscribed rectangle is inset by (1 - 1/√2)/2 per side.
        let base = shapeType == .circle ? r.insetBy(dx: r.width * 0.146, dy: r.height * 0.146) : r
        let pad = borderWeight + max(3, fontSize * 0.3)
        let t = base.insetBy(dx: pad, dy: pad / 2)
        return t.width >= 1 ? t : CGRect(x: r.midX - 0.5, y: t.minY, width: 1, height: max(1, t.height))
    }

    static func textAttributes(font: NSFont, color: NSColor) -> [NSAttributedString.Key: Any] {
        let para = NSMutableParagraphStyle()
        para.alignment = .center
        para.lineBreakMode = .byWordWrapping
        return [.font: font, .foregroundColor: color, .paragraphStyle: para]
    }

    /// Where the text block is drawn: full text-area width, vertically centred.
    /// An empty balloon still reserves one line (that's where the caret goes).
    static func textDrawRect(_ text: String, font: NSFont, in area: CGRect) -> CGRect {
        let lineHeight = NSLayoutManager().defaultLineHeight(for: font)
        var h = lineHeight
        if !text.isEmpty {
            let s = NSAttributedString(string: text, attributes: textAttributes(font: font, color: .black))
            h = max(lineHeight, ceil(s.boundingRect(
                with: CGSize(width: area.width, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading]).height))
        }
        return CGRect(x: area.minX, y: area.midY - h / 2, width: area.width, height: h)
    }

    /// Draws the balloon into the current NSGraphicsContext.
    /// - Parameters:
    ///   - r: body rect, and `tips` tail tips, in the context's coordinates.
    ///   - drawText: false while the text is being edited in place.
    static func draw(_ b: Balloon, body r: CGRect, tips: [CGPoint], scale: CGFloat,
                     drawText: Bool = true) {
        guard let nsCtx = NSGraphicsContext.current else { return }
        let ctx = nsCtx.cgContext
        let r = r.standardized
        let path = outlinePath(body: r, shapeType: b.shapeType, tips: tips, scale: scale)
        let border = b.borderWeight * scale

        ctx.saveGState()
        ctx.setAlpha(max(0, min(1, b.opacity)))
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)

        // Border: stroke the union at twice the width, then paint the fill over
        // its inside with "copy". That leaves only the outer half — so there's
        // no line where a tail joins the body — and a clear fill stays clear.
        if border > 0, b.borderColor.alphaComponent > 0 {
            path.lineWidth = border * 2
            path.lineJoinStyle = .miter
            b.borderColor.setStroke()
            path.stroke()
        }
        let prevOp = nsCtx.compositingOperation
        nsCtx.compositingOperation = .copy
        b.fillColor.setFill()
        path.fill()
        nsCtx.compositingOperation = prevOp

        if drawText, !b.text.isEmpty {
            let font = font(for: b, scale: scale)
            let area = textArea(body: r, shapeType: b.shapeType, borderWeight: border,
                                fontSize: b.fontSize * scale)
            let rect = textDrawRect(b.text, font: font, in: area)
            NSAttributedString(string: b.text, attributes: textAttributes(font: font, color: b.textColor))
                .draw(with: rect, options: [.usesLineFragmentOrigin, .usesFontLeading])
        }

        ctx.endTransparencyLayer()
        ctx.restoreGState()
    }

    /// Bounding box of the body and all tail tips.
    static func bounds(body r: CGRect, tips: [CGPoint]) -> CGRect {
        tips.reduce(r.standardized) { $0.union(CGRect(origin: $1, size: .zero)) }
    }

    private static func signedArea(_ path: NSBezierPath) -> CGFloat {
        let flat = path.flattened
        var pts = [CGPoint](repeating: .zero, count: 3)
        var area: CGFloat = 0
        var first: CGPoint?, prev: CGPoint?
        for i in 0..<flat.elementCount {
            switch flat.element(at: i, associatedPoints: &pts) {
            case .moveTo:
                first = pts[0]; prev = pts[0]
            case .lineTo:
                if let p = prev { area += p.x * pts[0].y - pts[0].x * p.y }
                prev = pts[0]
            case .closePath:
                if let p = prev, let f = first { area += p.x * f.y - f.x * p.y }
                prev = first
            default:
                break
            }
        }
        return area / 2
    }
}
