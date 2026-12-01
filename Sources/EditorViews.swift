import AppKit

// MARK: - ZoomableScrollView

class ZoomableScrollView: NSScrollView {
    var onMagnificationChanged: (() -> Void)?

    override func scrollWheel(with event: NSEvent) {
        guard event.modifierFlags.contains(.command) else {
            super.scrollWheel(with: event); return
        }
        let delta = event.scrollingDeltaY
        guard delta != 0 else { return }
        let factor: CGFloat = delta > 0 ? 1.08 : 1 / 1.08
        let newMag = (magnification * factor).clamped(to: minMagnification...maxMagnification)
        let center = convert(event.locationInWindow, from: nil)
        setMagnification(newMag, centeredAt: center)
        onMagnificationChanged?()
    }
}

extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        max(range.lowerBound, min(range.upperBound, self))
    }
}

// MARK: - FlippedClipView

class FlippedClipView: NSClipView {
    override var isFlipped: Bool { true }
}

// MARK: - CanvasView

class CanvasView: NSView {
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        // Use the standard system under-page background — adapts to light/dark mode automatically.
        NSColor.underPageBackgroundColor.setFill()
        dirtyRect.fill()
    }
}

// MARK: - Checkerboard (makes transparent pixels visible)

/// Fills `rect` (clipped to `clip`) with a grey/white checkerboard whose squares
/// line up with `rect`'s origin, so every caller draws the same grid.
/// The squares are filled directly (not via a pattern image) so there are no
/// seams between tiles at Retina scale or when zoomed.
func drawCheckerboard(in rect: CGRect, clippedTo clip: CGRect? = nil) {
    let area = clip.map { rect.intersection($0) } ?? rect
    guard !area.isNull, area.width > 0, area.height > 0,
          let ctx = NSGraphicsContext.current?.cgContext else { return }
    let s: CGFloat = 8
    ctx.saveGState()
    ctx.clip(to: area)
    ctx.setShouldAntialias(false)
    ctx.setFillColor(NSColor(white: 1, alpha: 1).cgColor)
    ctx.fill(area)
    // Only the squares that touch `area`.
    let c0 = Int(floor((area.minX - rect.minX) / s)), c1 = Int(ceil((area.maxX - rect.minX) / s))
    let r0 = Int(floor((area.minY - rect.minY) / s)), r1 = Int(ceil((area.maxY - rect.minY) / s))
    var squares: [CGRect] = []
    squares.reserveCapacity(max(0, (c1 - c0) * (r1 - r0) / 2 + 1))
    for row in r0..<max(r0, r1) {
        var col = c0 + ((c0 + row) & 1 == 0 ? 0 : 1)   // grey where (row + col) is even
        while col < c1 {
            squares.append(CGRect(x: rect.minX + CGFloat(col) * s, y: rect.minY + CGFloat(row) * s,
                                  width: s, height: s))
            col += 2
        }
    }
    ctx.setFillColor(NSColor(white: 0.8, alpha: 1).cgColor)
    ctx.fill(squares)
    ctx.restoreGState()
}

/// Sits behind the screenshot and draws a checkerboard where the image is,
/// so transparent areas (e.g. after a cut) are visible. Display only.
final class CheckerboardView: NSView {
    weak var imageView: NSImageView?

    override init(frame: NSRect) {
        super.init(frame: frame)
        layerContentsRedrawPolicy = .duringViewResize
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        guard let iv = imageView, let img = iv.image else { return }
        let r = EditorWindowController.imageDisplayRect(for: img, in: iv)
        drawCheckerboard(in: convert(r, from: iv), clippedTo: dirtyRect)
    }
}

/// NSImageView that tells its checkerboard backdrop to redraw when the image changes.
final class CheckeredImageView: NSImageView {
    weak var checkerboard: NSView?
    override var image: NSImage? {
        didSet { checkerboard?.needsDisplay = true }
    }
}

// MARK: - CGPoint clamp helper

extension CGPoint {
    func clamped(to rect: CGRect) -> CGPoint {
        CGPoint(
            x: max(rect.minX, min(rect.maxX, x)),
            y: max(rect.minY, min(rect.maxY, y))
        )
    }
}

// MARK: - UI builder helpers

func makeToolButton(_ title: String) -> NSButton {
    let b = ToolbarToggleButton()
    b.title = title
    b.setButtonType(.toggle)
    b.bezelStyle = .rounded
    b.controlSize = .regular
    b.translatesAutoresizingMaskIntoConstraints = false
    return b
}

// MARK: - ToolbarToggleButton
// Uses the standard AppKit bezel for rendering — no custom drawing.
// When active, tints the bezel with the accent color and uses white text.
// When inactive, restores the default appearance.

class ToolbarToggleButton: NSButton {

    override var state: NSControl.StateValue {
        didSet { updateAppearance() }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateAppearance()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateAppearance()
    }

    private func updateAppearance() {
        if state == .on {
            bezelColor        = .controlAccentColor
            contentTintColor  = .white
            attributedTitle   = NSAttributedString(
                string: title,
                attributes: [
                    .font: NSFont.systemFont(ofSize: NSFont.systemFontSize, weight: .semibold),
                    .foregroundColor: NSColor.white,
                ])
        } else {
            bezelColor        = nil
            contentTintColor  = nil
            attributedTitle   = NSAttributedString(
                string: title,
                attributes: [
                    .font: NSFont.systemFont(ofSize: NSFont.systemFontSize, weight: .regular),
                    .foregroundColor: NSColor.labelColor,
                ])
        }
    }
}

func sld(_ min: Double, _ max: Double, _ val: Double) -> NSSlider {
    let s = NSSlider(value: val, minValue: min, maxValue: max, target: nil, action: nil)
    s.controlSize = .small; return s
}

func well(_ color: NSColor) -> NSColorWell {
    let w = NSColorWell(); w.color = color; return w
}

func vlbl(_ text: String) -> NSTextField {
    let f = NSTextField(labelWithString: text)
    f.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
    f.alignment = .right
    f.translatesAutoresizingMaskIntoConstraints = false
    f.widthAnchor.constraint(equalToConstant: 36).isActive = true
    f.setContentHuggingPriority(.required, for: .horizontal)
    return f
}

func fmt(_ v: CGFloat) -> String { "\(Int(v))" }
func fmtPct(_ v: CGFloat) -> String { "\(Int(v * 100))%" }

// MARK: - CenteringClipView
// Centers the document view in the scroll view when the document is smaller
// than the visible area. When the document is larger, normal scrolling applies.

class CenteringClipView: NSClipView {
    override var isFlipped: Bool { true }

    override func constrainBoundsRect(_ proposedBounds: NSRect) -> NSRect {
        var rect = super.constrainBoundsRect(proposedBounds)
        guard let doc = documentView else { return rect }

        let docSize = doc.frame.size
        if docSize.width < proposedBounds.width {
            rect.origin.x = floor((docSize.width - proposedBounds.width) / 2)
        }
        if docSize.height < proposedBounds.height {
            rect.origin.y = floor((docSize.height - proposedBounds.height) / 2)
        }
        return rect
    }
}

// MARK: - CenteredDocumentView
// A document view that sizes itself via Auto Layout (intrinsic content size
// driven by its subviews) rather than stretching to fill the clip view.

class CenteredDocumentView: NSView {
    override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        // After layout, tell the scroll view the document size may have changed
        // so it can recompute centering.
        enclosingScrollView?.reflectScrolledClipView(
            enclosingScrollView!.contentView)
    }
}

// MARK: - Shape type picker

/// Segment order of the shape-type picker.
let shapeTypePickerOrder: [ShapeType] = [.rectangle, .roundedRectangle, .circle]

/// A row of shape "primitives" (rectangle, rounded rectangle, circle) used in
/// place of a pop-up menu. Icons are template images, so they follow the
/// system appearance and selection colours.
func makeShapeTypePicker() -> NSSegmentedControl {
    let names = ["Rectangle", "Rounded Rectangle", "Circle"]
    let images = shapeTypePickerOrder.enumerated().map { i, type in
        shapeTypeIcon(type, accessibilityDescription: names[i])
    }
    let picker = NSSegmentedControl(images: images, trackingMode: .selectOne,
                                    target: nil, action: nil)
    picker.segmentStyle = .rounded
    for i in 0..<picker.segmentCount {
        picker.setWidth(48, forSegment: i)
        picker.setToolTip(names[i], forSegment: i)
    }
    picker.selectedSegment = 0
    return picker
}

private func shapeTypeIcon(_ type: ShapeType, accessibilityDescription: String) -> NSImage {
    let size = NSSize(width: 30, height: 20)
    let image = NSImage(size: size, flipped: false) { bounds in
        let r = bounds.insetBy(dx: 2, dy: 2)
        let path: NSBezierPath
        switch type {
        case .rectangle:        path = NSBezierPath(rect: r)
        case .roundedRectangle: path = NSBezierPath(roundedRect: r, xRadius: 5, yRadius: 5)
        case .circle:           path = NSBezierPath(ovalIn: r.insetBy(dx: (r.width - r.height) / 2, dy: 0))
        }
        path.lineWidth = 1.5
        NSColor.black.setStroke()
        path.stroke()
        return true
    }
    image.isTemplate = true
    image.accessibilityDescription = accessibilityDescription
    return image
}
