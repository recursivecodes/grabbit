import AppKit

/// Eight small square handles just outside the image: one at each corner and
/// one in the middle of each edge. Dragging one moves that edge (or corner):
/// outward adds transparent canvas, inward crops.
///
/// It lies over the scroll view, unscaled, so the handles stay the same size
/// at any zoom. Clicks anywhere but on a handle pass through to the canvas.
final class CanvasHandlesView: NSView {

    /// The image as shown, in this view's coordinates; nil shows no handles.
    var imageRectProvider: (() -> CGRect?)?
    /// The shown image's size in image units, for the size readout while dragging.
    var imageSizeProvider: (() -> CGSize?)?
    /// Called on release with where the shown image's edges should go,
    /// normalized to it (0–1, y=0 at the bottom) like the annotations.
    var onResize: ((CGRect) -> Void)?

    private static let size: CGFloat = 8      // handle side, in screen points
    private static let gap: CGFloat = 6       // handle centre's distance outside the edge
    private static let minSide: CGFloat = 8   // smallest canvas while dragging, in screen points

    /// Which edges a handle moves: x is −1 (left), 0 or 1 (right); y is −1 (bottom), 0 or 1 (top).
    private struct Handle: Equatable { let x: Int; let y: Int }
    private static let handles: [Handle] = [
        Handle(x: -1, y: -1), Handle(x: 0, y: -1), Handle(x: 1, y: -1), Handle(x: 1, y: 0),
        Handle(x: 1, y: 1), Handle(x: 0, y: 1), Handle(x: -1, y: 1), Handle(x: -1, y: 0),
    ]

    private struct Drag { let handle: Handle; let start: CGPoint; let image: CGRect; var rect: CGRect }
    private var drag: Drag?

    override var isFlipped: Bool { false }

    /// Redraw and re-place the cursor areas (after a scroll, zoom or image change).
    func refresh() {
        needsDisplay = true
        window?.invalidateCursorRects(for: self)
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        refresh()
    }

    // MARK: Geometry

    private var imageRect: CGRect? {
        guard !isHidden, let r = imageRectProvider?(), r.width > 0, r.height > 0 else { return nil }
        return r
    }

    private func centre(of h: Handle, around r: CGRect) -> CGPoint {
        let g = Self.gap
        let x = h.x < 0 ? r.minX - g : h.x > 0 ? r.maxX + g : r.midX
        let y = h.y < 0 ? r.minY - g : h.y > 0 ? r.maxY + g : r.midY
        return CGPoint(x: x, y: y)
    }

    private func square(of h: Handle, around r: CGRect, grow: CGFloat = 0) -> CGRect {
        let c = centre(of: h, around: r), s = Self.size + grow * 2
        return CGRect(x: c.x - s / 2, y: c.y - s / 2, width: s, height: s)
    }

    private func handle(at p: CGPoint) -> Handle? {
        guard let r = imageRect else { return nil }
        return Self.handles.first { square(of: $0, around: r, grow: 4).contains(p) }
    }

    // MARK: Events

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHidden, let sv = superview else { return nil }
        if drag != nil { return self }
        return handle(at: convert(point, from: sv)) != nil ? self : nil
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        guard let r = imageRect, let h = handle(at: p) else { return }
        drag = Drag(handle: h, start: p, image: r, rect: r)
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard var d = drag else { return }
        let p = convert(event.locationInWindow, from: nil)
        let dx = p.x - d.start.x, dy = p.y - d.start.y, m = Self.minSide
        var minX = d.image.minX, maxX = d.image.maxX, minY = d.image.minY, maxY = d.image.maxY
        if d.handle.x < 0 { minX = min(minX + dx, maxX - m) }
        if d.handle.x > 0 { maxX = max(maxX + dx, minX + m) }
        if d.handle.y < 0 { minY = min(minY + dy, maxY - m) }
        if d.handle.y > 0 { maxY = max(maxY + dy, minY + m) }
        d.rect = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        drag = d
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard let d = drag else { return }
        drag = nil
        refresh()
        let img = d.image, r = d.rect
        guard r != img else { return }
        onResize?(CGRect(x: (r.minX - img.minX) / img.width, y: (r.minY - img.minY) / img.height,
                         width: r.width / img.width, height: r.height / img.height))
    }

    override func resetCursorRects() {
        guard drag == nil, let r = imageRect else { return }
        for h in Self.handles { addCursorRect(square(of: h, around: r, grow: 4), cursor: Self.cursor(for: h)) }
    }

    private static func cursor(for h: Handle) -> NSCursor {
        if #available(macOS 15.0, *) {
            let position: NSCursor.FrameResizePosition
            switch (h.x, h.y) {
            case (-1, -1): position = .bottomLeft
            case (0, -1):  position = .bottom
            case (1, -1):  position = .bottomRight
            case (1, 0):   position = .right
            case (1, 1):   position = .topRight
            case (0, 1):   position = .top
            case (-1, 1):  position = .topLeft
            default:       position = .left
            }
            return NSCursor.frameResize(position: position, directions: .all)
        }
        if h.y == 0 { return .resizeLeftRight }
        if h.x == 0 { return .resizeUpDown }
        return .crosshair
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let r = drag?.rect ?? imageRect else { return }

        if let d = drag {
            // Dim the part of the image that would be cropped away.
            let cropped = NSBezierPath(rect: d.image)
            cropped.append(NSBezierPath(rect: d.rect.intersection(d.image)))
            cropped.windingRule = .evenOdd
            NSColor.black.withAlphaComponent(0.45).setFill()
            cropped.fill()

            // The new canvas edge.
            let outline = NSBezierPath(rect: r.insetBy(dx: -0.5, dy: -0.5))
            outline.lineWidth = 1
            outline.setLineDash([4, 3], count: 2, phase: 0)
            NSColor.controlAccentColor.setStroke()
            outline.stroke()

            drawSizeReadout(for: d)
        }

        for h in Self.handles {
            let sq = square(of: h, around: r)
            let path = NSBezierPath(rect: sq.insetBy(dx: 0.5, dy: 0.5))
            NSColor.white.setFill()
            path.fill()
            path.lineWidth = 1
            NSColor(white: 0.35, alpha: 1).setStroke()
            path.stroke()
        }
    }

    /// "1200 × 800" below the new canvas while dragging.
    private func drawSizeReadout(for d: Drag) {
        guard let shown = imageSizeProvider?(), d.image.width > 0, d.image.height > 0 else { return }
        let w = Int((d.rect.width / d.image.width * shown.width).rounded())
        let h = Int((d.rect.height / d.image.height * shown.height).rounded())
        let text = NSAttributedString(string: "\(w) × \(h)", attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium),
            .foregroundColor: NSColor.white,
        ])
        let ts = text.size()
        var box = CGRect(x: d.rect.midX - ts.width / 2 - 6, y: d.rect.minY - Self.gap - 12 - ts.height - 4,
                         width: ts.width + 12, height: ts.height + 4)
        // Keep it on screen when the bottom edge is near or past the view's.
        if box.minY < bounds.minY + 4 { box.origin.y = d.rect.minY + Self.gap + 12 }
        let bg = NSBezierPath(roundedRect: box, xRadius: 4, yRadius: 4)
        NSColor.black.withAlphaComponent(0.7).setFill()
        bg.fill()
        text.draw(at: CGPoint(x: box.minX + 6, y: box.minY + 2))
    }
}
