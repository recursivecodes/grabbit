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

/// Toolbar tool button. With a symbol, the icon sits above a small label
/// (centred), on a resizable bezel so it can be taller than a push button.
func makeToolButton(_ title: String, symbol: String? = nil) -> NSButton {
    let b = ToolbarToggleButton()
    b.title = title
    b.setButtonType(.toggle)
    b.bezelStyle = .rounded
    if let symbol, let image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)?
        .withSymbolConfiguration(.init(pointSize: 15, weight: .regular)) {
        b.image = image
        b.imagePosition = .imageAbove
        b.labelFontSize = NSFont.smallSystemFontSize
        b.drawsOwnBackground = true     // any height; accent fill when active
    }
    b.controlSize = .regular
    b.translatesAutoresizingMaskIntoConstraints = false
    return b
}

// MARK: - ToolbarToggleButton
// Uses the standard AppKit bezel for rendering — no custom drawing.
// When active, tints the bezel with the accent color and uses white text.
// When inactive, restores the default appearance.

class ToolbarToggleButton: NSButton {

    /// Label size (smaller when the icon sits above the label).
    var labelFontSize: CGFloat = NSFont.systemFontSize { didSet { updateAppearance() } }

    /// Borderless, drawing its own rounded fill: subtle when off, accent when
    /// on, darker while pressed. Used for the taller icon-above-label buttons,
    /// since push-button bezels have a fixed height.
    var drawsOwnBackground = false {
        didSet {
            isBordered = !drawsOwnBackground
            (cell as? NSButtonCell)?.highlightsBy = drawsOwnBackground ? [] : [.pushInCellMask, .changeGrayCellMask]
            needsDisplay = true
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        if drawsOwnBackground {
            let fill: NSColor
            if state == .on {
                fill = isHighlighted ? NSColor.controlAccentColor.blended(withFraction: 0.2, of: .black) ?? .controlAccentColor
                                     : .controlAccentColor
            } else {
                fill = NSColor.labelColor.withAlphaComponent(isHighlighted ? 0.16 : (isEnabled ? 0.07 : 0.04))
            }
            fill.setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 7, yRadius: 7).fill()
            drawIconAndLabel()
            return
        }
        super.draw(dirtyRect)
    }

    /// Icon in a fixed-height slot above the label, the pair centred, so every
    /// button's icon and label line up whatever the symbol's own size.
    private func drawIconAndLabel() {
        let color: NSColor = state == .on ? .white : (isEnabled ? .labelColor : .tertiaryLabelColor)
        let font = NSFont.systemFont(ofSize: labelFontSize, weight: state == .on ? .semibold : .regular)
        let label = NSAttributedString(string: title, attributes: [.font: font, .foregroundColor: color])
        let labelSize = label.size()
        let iconSlot: CGFloat = 20, gap: CGFloat = 3
        let blockH = (image == nil ? 0 : iconSlot + gap) + ceil(labelSize.height)
        let top = floor((bounds.height - blockH) / 2)      // distance from the top edge
        func rect(fromTop y: CGFloat, height h: CGFloat, width w: CGFloat) -> CGRect {
            CGRect(x: floor((bounds.width - w) / 2),
                   y: isFlipped ? y : bounds.height - y - h, width: w, height: h)
        }
        if let image {
            let s = image.size
            let scale = min(1, iconSlot / max(s.height, 1))
            let w = s.width * scale, h = s.height * scale
            let r = rect(fromTop: top + (iconSlot - h) / 2, height: h, width: w)
            let tinted = NSImage(size: s, flipped: false) { b in
                image.draw(in: b); color.set(); b.fill(using: .sourceAtop); return true
            }
            tinted.draw(in: r, from: .zero, operation: .sourceOver, fraction: 1,
                        respectFlipped: true, hints: nil)
        }
        let labelTop = top + (image == nil ? 0 : iconSlot + gap)
        label.draw(in: rect(fromTop: labelTop, height: ceil(labelSize.height), width: ceil(labelSize.width)))
    }

    override var isHighlighted: Bool {
        didSet { if drawsOwnBackground { needsDisplay = true } }
    }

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
                    .font: NSFont.systemFont(ofSize: labelFontSize, weight: .semibold),
                    .foregroundColor: NSColor.white,
                ])
        } else {
            bezelColor        = nil
            contentTintColor  = nil
            attributedTitle   = NSAttributedString(
                string: title,
                attributes: [
                    .font: NSFont.systemFont(ofSize: labelFontSize, weight: .regular),
                    .foregroundColor: NSColor.labelColor,
                ])
        }
        // The title weight changes the button's width.
        superview?.needsLayout = true
    }
}

// MARK: - ZoomTile
// Zoom out / zoom in and the zoom % as one toolbar tile, styled and sized like
// the tool buttons: the two magnifier icons share the icon row, the % sits in
// the label row.

final class ZoomTile: NSView {
    let zoomOutButton = TileIconButton()
    let zoomInButton  = TileIconButton()
    let percentLabel  = NSTextField(labelWithString: "100%")

    override init(frame: NSRect) {
        super.init(frame: frame)
        zoomOutButton.image = NSImage(systemSymbolName: "minus.magnifyingglass", accessibilityDescription: "Zoom Out")?
            .withSymbolConfiguration(.init(pointSize: 15, weight: .regular))
        zoomInButton.image = NSImage(systemSymbolName: "plus.magnifyingglass", accessibilityDescription: "Zoom In")?
            .withSymbolConfiguration(.init(pointSize: 15, weight: .regular))
        zoomOutButton.toolTip = "Zoom Out (⌘−)"
        zoomInButton.toolTip  = "Zoom In (⌘+)"
        percentLabel.font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        percentLabel.alignment = .center
        percentLabel.toolTip = "Zoom level"
        for v in [zoomOutButton, zoomInButton, percentLabel] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = true
            addSubview(v)
        }
    }
    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize { NSSize(width: 96, height: 46) }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.labelColor.withAlphaComponent(0.07).setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 7, yRadius: 7).fill()
    }

    override func layout() {
        super.layout()
        // Same vertical metrics as ToolbarToggleButton's icon + label.
        let iconSlot: CGFloat = 20, gap: CGFloat = 3
        let labelH = ceil(NSLayoutManager().defaultLineHeight(for: percentLabel.font!))
        let top = floor((bounds.height - (iconSlot + gap + labelH)) / 2)
        let iconY = bounds.height - top - iconSlot
        let half = floor(bounds.width / 2)
        zoomOutButton.frame = CGRect(x: 4, y: iconY - 2, width: half - 5, height: iconSlot + 4)
        zoomInButton.frame  = CGRect(x: half + 1, y: iconY - 2, width: bounds.width - half - 5, height: iconSlot + 4)
        percentLabel.frame  = CGRect(x: 0, y: iconY - gap - labelH, width: bounds.width, height: labelH)
    }
}

/// Borderless icon-only button with a rounded fill while pressed.
final class TileIconButton: NSButton {
    override init(frame: NSRect) {
        super.init(frame: frame)
        title = ""
        isBordered = false
        imagePosition = .imageOnly
        setButtonType(.momentaryPushIn)
        (cell as? NSButtonCell)?.highlightsBy = []
        contentTintColor = .labelColor   // same weight as the tool icons (borderless defaults to grey)
    }
    required init?(coder: NSCoder) { fatalError() }

    override var isHighlighted: Bool { didSet { needsDisplay = true } }

    override func draw(_ dirtyRect: NSRect) {
        if isHighlighted {
            NSColor.labelColor.withAlphaComponent(0.14).setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 5, yRadius: 5).fill()
        }
        super.draw(dirtyRect)
    }
}

// MARK: - OverflowToolbar
// Lays tool buttons out left to right. When they don't all fit, the ones at
// the end are hidden and listed in a "»" menu instead (like NSToolbar's
// overflow). Buttons keep working while hidden: the menu toggles them and
// sends their action, so their state and checkmarks stay in sync.

final class OverflowToolbar: NSView {
    private let buttons: [NSButton]
    private let overflowButton: ToolbarToggleButton
    private let spacing: CGFloat = 6
    /// Height of every button; widths are each label's natural width, at least `minButtonWidth`.
    var buttonHeight: CGFloat = 46 { didSet { needsLayout = true; invalidateIntrinsicContentSize() } }
    private let minButtonWidth: CGFloat = 56

    init(buttons: [NSButton]) {
        self.buttons = buttons
        overflowButton = makeToolButton("More", symbol: "chevron.right.2") as! ToolbarToggleButton
        overflowButton.setButtonType(.momentaryPushIn)
        super.init(frame: .zero)
        overflowButton.toolTip = "More tools"
        overflowButton.target = self
        overflowButton.action = #selector(showOverflowMenu(_:))
        for b in buttons {
            b.translatesAutoresizingMaskIntoConstraints = true
            addSubview(b)
        }
        overflowButton.translatesAutoresizingMaskIntoConstraints = true
        addSubview(overflowButton)
    }
    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: buttonHeight)
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        needsLayout = true   // re-centre / re-flow whenever the width changes
    }

    private func width(of b: NSButton) -> CGFloat {
        max(minButtonWidth, ceil(b.fittingSize.width) + 10)
    }

    /// Width needed to show every button.
    var fullWidth: CGFloat {
        buttons.map(width(of:)).reduce(0, +) + spacing * CGFloat(max(0, buttons.count - 1))
    }

    override func layout() {
        super.layout()
        let widths = buttons.map(width(of:))
        let total  = widths.reduce(0, +) + spacing * CGFloat(max(0, widths.count - 1))
        let fitsAll = total <= bounds.width

        // How many fit, leaving room for the » button when some don't.
        var shown = buttons.count
        if !fitsAll {
            let available = bounds.width - width(of: overflowButton) - spacing
            var used: CGFloat = 0
            shown = 0
            for w in widths {
                let next = used + (shown > 0 ? spacing : 0) + w
                if next > available { break }
                used = next; shown += 1
            }
        }

        // Centre the row when everything fits; otherwise pack it from the left.
        var x: CGFloat = fitsAll ? floor((bounds.width - total) / 2) : 0
        for (i, b) in buttons.enumerated() {
            b.isHidden = i >= shown
            guard i < shown else { continue }
            let h = buttonHeight
            b.frame = CGRect(x: x, y: floor((bounds.height - h) / 2), width: widths[i], height: h)
            x += widths[i] + spacing
        }
        overflowButton.isHidden = fitsAll
        if !fitsAll {
            overflowButton.frame = CGRect(x: x, y: floor((bounds.height - buttonHeight) / 2),
                                          width: width(of: overflowButton), height: buttonHeight)
        }
    }

    @objc private func showOverflowMenu(_ sender: NSButton) {
        let menu = NSMenu()
        menu.autoenablesItems = false
        for b in buttons where b.isHidden {
            let item = NSMenuItem(title: b.title, action: #selector(overflowItemChosen(_:)), keyEquivalent: "")
            item.image = b.image
            item.state = b.state == .on ? .on : .off
            item.isEnabled = b.isEnabled
            item.representedObject = b
            item.target = self
            menu.addItem(item)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 4), in: sender)
    }

    @objc private func overflowItemChosen(_ item: NSMenuItem) {
        guard let b = item.representedObject as? NSButton, let action = b.action else { return }
        // What a click would do: flip the toggle, then send the action.
        b.state = b.state == .on ? .off : .on
        NSApp.sendAction(action, to: b.target, from: b)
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
