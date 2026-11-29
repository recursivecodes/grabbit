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
