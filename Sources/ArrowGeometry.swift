import AppKit

// MARK: - Arrow styles

/// What an arrow has at each end.
enum ArrowHead: String, CaseIterable, Codable {
    case none, open, filled, dot, bar

    var name: String {
        switch self {
        case .none:   return "None"
        case .open:   return "Arrow"
        case .filled: return "Filled Arrow"
        case .dot:    return "Dot"
        case .bar:    return "Bar"
        }
    }
}

/// How an arrow's line is drawn.
enum LineStyle: String, CaseIterable, Codable {
    case solid, dotted, dashed, dashDot

    var name: String {
        switch self {
        case .solid:   return "Solid"
        case .dotted:  return "Dotted"
        case .dashed:  return "Dashed"
        case .dashDot: return "Dash-Dot"
        }
    }
}

// MARK: - ArrowGeometry
//
// An arrow is a straight line from start to end, or, when it has a bend
// point, a quadratic curve that passes through the bend point halfway along.
// Everything here works in whatever coordinate space the caller uses (view
// points in the editor, pixels for export).

enum ArrowGeometry {

    /// The quadratic curve's control point for a curve from `s` to `e` that
    /// passes through `through` at its halfway point.
    static func control(start s: CGPoint, end e: CGPoint, through m: CGPoint) -> CGPoint {
        CGPoint(x: 2 * m.x - (s.x + e.x) / 2, y: 2 * m.y - (s.y + e.y) / 2)
    }

    /// Where the bend handle sits: the bend point, or the middle of a straight arrow.
    static func middle(start s: CGPoint, end e: CGPoint, bend: CGPoint?) -> CGPoint {
        bend ?? CGPoint(x: (s.x + e.x) / 2, y: (s.y + e.y) / 2)
    }

    /// The point at `t` (0–1) along the arrow.
    static func point(at t: CGFloat, start s: CGPoint, end e: CGPoint, bend: CGPoint?) -> CGPoint {
        let c = bend.map { control(start: s, end: e, through: $0) } ?? middle(start: s, end: e, bend: nil)
        let u = 1 - t
        return CGPoint(x: u * u * s.x + 2 * u * t * c.x + t * t * e.x,
                       y: u * u * s.y + 2 * u * t * c.y + t * t * e.y)
    }

    /// Points along the arrow, for hit-testing and bounds.
    static func samples(start s: CGPoint, end e: CGPoint, bend: CGPoint?, count: Int = 48) -> [CGPoint] {
        guard bend != nil else { return [s, e] }
        return (0...count).map { point(at: CGFloat($0) / CGFloat(count), start: s, end: e, bend: bend) }
    }

    /// Shortest distance from `p` to the arrow's line.
    static func distance(from p: CGPoint, start s: CGPoint, end e: CGPoint, bend: CGPoint?) -> CGFloat {
        let pts = samples(start: s, end: e, bend: bend)
        var best = CGFloat.greatestFiniteMagnitude
        for i in 0..<(pts.count - 1) {
            best = min(best, segmentDistance(p, pts[i], pts[i + 1]))
        }
        return best
    }

    private static func segmentDistance(_ p: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x - a.x, dy = b.y - a.y, len2 = dx * dx + dy * dy
        guard len2 > 0 else { return hypot(p.x - a.x, p.y - a.y) }
        let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / len2))
        return hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy))
    }

    /// Bounding box of the arrow's line.
    static func bounds(start s: CGPoint, end e: CGPoint, bend: CGPoint?) -> CGRect {
        let pts = samples(start: s, end: e, bend: bend)
        let xs = pts.map(\.x), ys = pts.map(\.y)
        return CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
    }

    /// Where the bend point goes when the ends move from (`s0`, `e0`) to
    /// (`s1`, `e1`): it keeps its place relative to the line between them
    /// (moved, turned and stretched with it), so the curve keeps its shape.
    static func movedBend(_ m: CGPoint, from s0: CGPoint, _ e0: CGPoint,
                          to s1: CGPoint, _ e1: CGPoint) -> CGPoint {
        let ax = e0.x - s0.x, ay = e0.y - s0.y, len2 = ax * ax + ay * ay
        guard len2 > 0 else {
            return CGPoint(x: m.x + s1.x - s0.x, y: m.y + s1.y - s0.y)
        }
        // m = s0 + u·a + v·a⊥, in the old line's frame…
        let rx = m.x - s0.x, ry = m.y - s0.y
        let u = (rx * ax + ry * ay) / len2
        let v = (ry * ax - rx * ay) / len2
        // …and the same u, v in the new one.
        let bx = e1.x - s1.x, by = e1.y - s1.y
        return CGPoint(x: s1.x + u * bx - v * by, y: s1.y + u * by + v * bx)
    }

    // MARK: Drawing

    /// Length of an arrow head for a line `weight` wide.
    static func headLength(weight: CGFloat) -> CGFloat { max(weight * 3.5, 12) }

    /// Draws an arrow into the current graphics context.
    /// `headLength` overrides the usual size (for small previews).
    static func draw(start s: CGPoint, end e: CGPoint, bend: CGPoint?,
                     startHead: ArrowHead, endHead: ArrowHead, lineStyle: LineStyle,
                     weight: CGFloat, color: NSColor, headLength: CGFloat? = nil) {
        guard hypot(e.x - s.x, e.y - s.y) > 3 || bend != nil else { return }
        let w = max(weight, 0.5)
        let len = headLength ?? Self.headLength(weight: w)
        let table = ArcTable(start: s, end: e, bend: bend)
        guard table.length > 1 else { return }

        // A filled head covers the end of the line; stop the line inside it so
        // its cap doesn't poke out past the tip.
        func trim(_ h: ArrowHead) -> CGFloat { h == .filled ? min(len * 0.8, table.length / 2) : 0 }
        let t0 = table.t(atDistance: trim(startHead))
        let t1 = table.t(atDistance: table.length - trim(endHead))

        let line = NSBezierPath()
        line.lineWidth = w
        line.lineJoinStyle = .round
        if let bend {
            let c = control(start: s, end: e, through: bend)
            // The part of the curve between t0 and t1, as a cubic.
            let q0 = point(at: t0, start: s, end: e, bend: bend)
            let q2 = point(at: t1, start: s, end: e, bend: bend)
            let a = (1 - t0) * (1 - t1), b = (1 - t0) * t1 + t0 * (1 - t1), d = t0 * t1
            let q1 = CGPoint(x: a * s.x + b * c.x + d * e.x, y: a * s.y + b * c.y + d * e.y)
            line.move(to: q0)
            line.curve(to: q2,
                       controlPoint1: CGPoint(x: q0.x + 2 / 3 * (q1.x - q0.x), y: q0.y + 2 / 3 * (q1.y - q0.y)),
                       controlPoint2: CGPoint(x: q2.x + 2 / 3 * (q1.x - q2.x), y: q2.y + 2 / 3 * (q1.y - q2.y)))
        } else {
            line.move(to: point(at: t0, start: s, end: e, bend: nil))
            line.line(to: point(at: t1, start: s, end: e, bend: nil))
        }
        switch lineStyle {
        case .solid:
            line.lineCapStyle = .round
        case .dotted:
            line.lineCapStyle = .round
            line.setLineDash([0, w * 2.2], count: 2, phase: 0)
        case .dashed:
            line.lineCapStyle = .butt
            line.setLineDash([w * 4, w * 2.5], count: 2, phase: 0)
        case .dashDot:
            line.lineCapStyle = .butt
            line.setLineDash([w * 4, w * 2, w, w * 2], count: 4, phase: 0)
        }
        color.setStroke()
        line.stroke()

        // Heads point along the line's last stretch (the chord over the head's
        // length), which looks right on tight curves too.
        let back = min(len, table.length / 2)
        drawHead(endHead, tip: e, from: table.point(atDistance: table.length - back),
                 length: len, weight: w, color: color)
        drawHead(startHead, tip: s, from: table.point(atDistance: back),
                 length: len, weight: w, color: color)
    }

    private static func drawHead(_ head: ArrowHead, tip: CGPoint, from: CGPoint,
                                 length len: CGFloat, weight w: CGFloat, color: NSColor) {
        let angle = atan2(tip.y - from.y, tip.x - from.x)
        func back(_ a: CGFloat, _ l: CGFloat) -> CGPoint {
            CGPoint(x: tip.x - l * cos(angle + a), y: tip.y - l * sin(angle + a))
        }
        switch head {
        case .none:
            return
        case .open:
            let p = NSBezierPath()
            p.move(to: back(-.pi / 6, len)); p.line(to: tip); p.line(to: back(.pi / 6, len))
            p.lineWidth = w; p.lineCapStyle = .round; p.lineJoinStyle = .round
            color.setStroke(); p.stroke()
        case .filled:
            let p = NSBezierPath()
            p.move(to: tip); p.line(to: back(-.pi / 7, len)); p.line(to: back(.pi / 7, len)); p.close()
            p.lineWidth = max(1, w / 2); p.lineJoinStyle = .round
            color.setFill(); p.fill()
            color.setStroke(); p.stroke()
        case .dot:
            let r = max(w * 1.6, len * 0.28)
            color.setFill()
            NSBezierPath(ovalIn: CGRect(x: tip.x - r, y: tip.y - r, width: r * 2, height: r * 2)).fill()
        case .bar:
            let half = len * 0.45
            let p = NSBezierPath()
            p.move(to: CGPoint(x: tip.x - half * cos(angle + .pi / 2), y: tip.y - half * sin(angle + .pi / 2)))
            p.line(to: CGPoint(x: tip.x + half * cos(angle + .pi / 2), y: tip.y + half * sin(angle + .pi / 2)))
            p.lineWidth = w; p.lineCapStyle = .round
            color.setStroke(); p.stroke()
        }
    }

    /// Distance along the arrow ↔ its curve parameter, from sampled points.
    private struct ArcTable {
        let ts: [CGFloat], ds: [CGFloat], pts: [CGPoint]
        var length: CGFloat { ds.last ?? 0 }

        init(start s: CGPoint, end e: CGPoint, bend: CGPoint?) {
            let n = bend == nil ? 1 : 64
            var ts: [CGFloat] = [], ds: [CGFloat] = [], pts: [CGPoint] = []
            var total: CGFloat = 0
            for i in 0...n {
                let t = CGFloat(i) / CGFloat(n)
                let p = ArrowGeometry.point(at: t, start: s, end: e, bend: bend)
                if let last = pts.last { total += hypot(p.x - last.x, p.y - last.y) }
                ts.append(t); ds.append(total); pts.append(p)
            }
            self.ts = ts; self.ds = ds; self.pts = pts
        }

        func t(atDistance d: CGFloat) -> CGFloat {
            guard length > 0 else { return 0 }
            let d = max(0, min(length, d))
            guard let i = ds.firstIndex(where: { $0 >= d }), i > 0 else { return 0 }
            let f = (d - ds[i - 1]) / max(ds[i] - ds[i - 1], 1e-9)
            return ts[i - 1] + f * (ts[i] - ts[i - 1])
        }

        func point(atDistance d: CGFloat) -> CGPoint {
            guard length > 0 else { return pts[0] }
            let d = max(0, min(length, d))
            guard let i = ds.firstIndex(where: { $0 >= d }), i > 0 else { return pts[0] }
            let f = (d - ds[i - 1]) / max(ds[i] - ds[i - 1], 1e-9)
            return CGPoint(x: pts[i - 1].x + f * (pts[i].x - pts[i - 1].x),
                           y: pts[i - 1].y + f * (pts[i].y - pts[i - 1].y))
        }
    }
}
