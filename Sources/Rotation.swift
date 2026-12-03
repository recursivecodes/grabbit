import AppKit

/// Shapes, balloons and selections can be turned about their own centre.
///
/// An item keeps its unturned rect (normalized, as before) plus a `rotation`
/// in radians, anticlockwise with y up. The turn is applied where x and y
/// have the same scale (view points in the editor, pixels for export), never
/// to normalized coordinates, whose x and y scales differ.
enum Rotation {

    /// `p` turned by `a` about `c`.
    static func rotate(_ p: CGPoint, by a: CGFloat, about c: CGPoint) -> CGPoint {
        guard a != 0 else { return p }
        let dx = p.x - c.x, dy = p.y - c.y, cs = cos(a), sn = sin(a)
        return CGPoint(x: c.x + dx * cs - dy * sn, y: c.y + dx * sn + dy * cs)
    }

    /// The box `r` covers once turned by `a` about its centre.
    static func bounds(of r: CGRect, rotatedBy a: CGFloat) -> CGRect {
        guard a != 0 else { return r }
        let c = CGPoint(x: r.midX, y: r.midY)
        let pts = [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY),
                   CGPoint(x: r.minX, y: r.maxY), CGPoint(x: r.maxX, y: r.maxY)].map { rotate($0, by: a, about: c) }
        let xs = pts.map(\.x), ys = pts.map(\.y)
        return CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
    }

    /// Runs `body` with the current graphics context turned by `a` about `c`.
    static func drawing(rotatedBy a: CGFloat, about c: CGPoint, _ body: () -> Void) {
        guard a != 0, let ctx = NSGraphicsContext.current?.cgContext else { body(); return }
        ctx.saveGState()
        ctx.translateBy(x: c.x, y: c.y)
        ctx.rotate(by: a)
        ctx.translateBy(x: -c.x, y: -c.y)
        body()
        ctx.restoreGState()
    }

    /// Resizing a turned rect `r`: `resize` resizes it unturned, given the
    /// pointer in its turned frame. The result is placed so that what the
    /// handle didn't move (the opposite corner or edge) stays put on screen.
    static func resized(_ r: CGRect, rotation a: CGFloat, pointer p: CGPoint,
                        resize: (CGPoint) -> CGRect) -> CGRect {
        guard a != 0 else { return resize(p) }
        let c = CGPoint(x: r.midX, y: r.midY)
        let local = resize(rotate(p, by: -a, about: c)).standardized
        let nc = rotate(CGPoint(x: local.midX, y: local.midY), by: a, about: c)
        return CGRect(x: nc.x - local.width / 2, y: nc.y - local.height / 2,
                      width: local.width, height: local.height)
    }

    /// The angle a rotation handle drag gives: with `steps` (Shift held),
    /// whole 15° steps; otherwise it settles on a right angle within 3°.
    /// Always in (−π, π].
    static func snapped(_ a: CGFloat, steps: Bool) -> CGFloat {
        var a = atan2(sin(a), cos(a))
        let quarter = CGFloat.pi / 2
        if steps {
            let step = CGFloat.pi / 12
            a = (a / step).rounded() * step
        } else if abs(a - (a / quarter).rounded() * quarter) < 3 * .pi / 180 {
            a = (a / quarter).rounded() * quarter
        }
        a = atan2(sin(a), cos(a))
        return abs(a) < 1e-9 ? 0 : a
    }

    /// `a` in whole degrees, for the readout while turning.
    static func degrees(_ a: CGFloat) -> Int { Int((a * 180 / .pi).rounded()) }
}
