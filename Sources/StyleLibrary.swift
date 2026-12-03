import AppKit

// MARK: - Styles
//
// The look of a shape / balloon / arrow, without its position or text. Recently used
// styles (and pinned favourites) are kept app-wide in UserDefaults and shown
// as swatches in the sidebar.

/// Colour components rounded to 1/255, so two colours that look the same
/// compare equal (colour wells and colour-space round trips add float noise).
private func sameColor(_ a: CodableColor, _ b: CodableColor) -> Bool {
    func q(_ v: Double) -> Int { Int((v * 255).rounded()) }
    return q(a.r) == q(b.r) && q(a.g) == q(b.g) && q(a.b) == q(b.b) && q(a.a) == q(b.a)
}

private func sameNumber(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 0.01 }

private func shapeTypeName(_ t: ShapeType) -> String {
    switch t {
    case .rectangle:        return "Rectangle"
    case .roundedRectangle: return "Rounded"
    case .circle:           return "Round"
    }
}

/// Width a border is drawn at in a swatch: thin borders as they are, thick
/// ones capped so the preview still shows the fill.
private func previewBorderWidth(_ w: Double) -> CGFloat {
    w <= 0 ? 0 : max(1, min(4, CGFloat(w) * 0.5))
}

struct ShapeStyle: Codable, Equatable {
    var shapeType: CodableShapeType
    var borderWeight: Double
    var borderColor: CodableColor
    var fillColor: CodableColor
    var cornerRadius: Double

    init(shapeType: ShapeType, borderWeight: CGFloat, borderColor: NSColor,
         fillColor: NSColor, cornerRadius: CGFloat) {
        self.shapeType    = CodableShapeType(shapeType)
        self.borderWeight = Double(borderWeight)
        self.borderColor  = CodableColor(borderColor)
        self.fillColor    = CodableColor(fillColor)
        self.cornerRadius = Double(cornerRadius)
    }

    init(_ s: Shape) {
        self.init(shapeType: s.shapeType, borderWeight: s.borderWeight, borderColor: s.borderColor,
                  fillColor: s.fillColor, cornerRadius: s.cornerRadius)
    }

    static func == (a: ShapeStyle, b: ShapeStyle) -> Bool {
        // The corner radius only matters for rounded rectangles.
        a.shapeType == b.shapeType && sameNumber(a.borderWeight, b.borderWeight)
            && sameColor(a.borderColor, b.borderColor) && sameColor(a.fillColor, b.fillColor)
            && (a.shapeType != .roundedRectangle || sameNumber(a.cornerRadius, b.cornerRadius))
    }

    var summary: String {
        var parts = [shapeTypeName(shapeType.shapeType)]
        if shapeType == .roundedRectangle { parts.append("radius \(Int(cornerRadius.rounded()))") }
        parts.append(borderWeight > 0 ? "border \(Int(borderWeight.rounded()))" : "no border")
        if fillColor.a <= 0 { parts.append("no fill") }
        return parts.joined(separator: " · ")
    }

    func drawPreview(in r: CGRect) {
        let box = r.insetBy(dx: 5, dy: 6)
        let path: NSBezierPath
        switch shapeType.shapeType {
        case .rectangle:
            path = NSBezierPath(rect: box)
        case .roundedRectangle:
            // Scaled down with the shape, so a big radius still reads as big.
            let cr = min(CGFloat(cornerRadius) * 0.4, min(box.width, box.height) / 2)
            path = NSBezierPath(roundedRect: box, xRadius: cr, yRadius: cr)
        case .circle:
            path = NSBezierPath(ovalIn: box)
        }
        if fillColor.a > 0 { fillColor.nsColor.setFill(); path.fill() }
        let bw = previewBorderWidth(borderWeight)
        if bw > 0 { borderColor.nsColor.setStroke(); path.lineWidth = bw; path.stroke() }
    }
}

struct BalloonStyle: Codable, Equatable {
    var shapeType: CodableShapeType
    var fontName: String
    var fontSize: Double
    var textColor: CodableColor
    var borderWeight: Double
    var borderColor: CodableColor
    var fillColor: CodableColor
    var opacity: Double

    init(shapeType: ShapeType, fontName: String, fontSize: CGFloat, textColor: NSColor,
         borderWeight: CGFloat, borderColor: NSColor, fillColor: NSColor, opacity: CGFloat) {
        self.shapeType    = CodableShapeType(shapeType)
        self.fontName     = fontName
        self.fontSize     = Double(fontSize)
        self.textColor    = CodableColor(textColor)
        self.borderWeight = Double(borderWeight)
        self.borderColor  = CodableColor(borderColor)
        self.fillColor    = CodableColor(fillColor)
        self.opacity      = Double(opacity)
    }

    init(_ b: Balloon) {
        self.init(shapeType: b.shapeType, fontName: b.fontName, fontSize: b.fontSize,
                  textColor: b.textColor, borderWeight: b.borderWeight, borderColor: b.borderColor,
                  fillColor: b.fillColor, opacity: b.opacity)
    }

    static func == (a: BalloonStyle, b: BalloonStyle) -> Bool {
        a.shapeType == b.shapeType && a.fontName == b.fontName && sameNumber(a.fontSize, b.fontSize)
            && sameColor(a.textColor, b.textColor) && sameNumber(a.borderWeight, b.borderWeight)
            && sameColor(a.borderColor, b.borderColor) && sameColor(a.fillColor, b.fillColor)
            && sameNumber(a.opacity, b.opacity)
    }

    var summary: String {
        var parts = [shapeTypeName(shapeType.shapeType),
                     "\(fontName.replacingOccurrences(of: "-", with: " ")) \(Int(fontSize.rounded()))"]
        parts.append(borderWeight > 0 ? "border \(Int(borderWeight.rounded()))" : "no border")
        if opacity < 0.995 { parts.append("\(Int((opacity * 100).rounded()))%") }
        return parts.joined(separator: " · ")
    }

    func drawPreview(in r: CGRect) {
        // Body in the upper part of the tile, a tail down to the lower left.
        // The swatch's coordinates are flipped, so draw in an unflipped copy.
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        ctx.saveGState()
        ctx.translateBy(x: 0, y: r.minY + r.maxY)
        ctx.scaleBy(x: 1, y: -1)
        let body = CGRect(x: r.minX + 3, y: r.minY + 9, width: r.width - 6, height: r.height - 12)
        let tip  = CGPoint(x: r.minX + r.width * 0.3, y: r.minY + 2)
        let b = Balloon(rect: body, shapeType: shapeType.shapeType, tails: [tip], text: "Aa",
                        fontName: fontName, fontSize: 10, textColor: textColor.nsColor,
                        borderWeight: previewBorderWidth(borderWeight), borderColor: borderColor.nsColor,
                        fillColor: fillColor.nsColor, opacity: CGFloat(opacity))
        // Text in a fixed small size, centred in the body (it wouldn't fit the
        // regular text area at this size).
        BalloonGeometry.draw(b, body: body, tips: [tip], scale: 1, drawText: false)
        let font = NSFont(name: fontName, size: 10) ?? .boldSystemFont(ofSize: 10)
        let s = NSAttributedString(string: "Aa", attributes:
            BalloonGeometry.textAttributes(font: font,
                                           color: textColor.nsColor.withAlphaComponent(
                                               textColor.nsColor.alphaComponent * CGFloat(opacity))))
        let h = s.size().height
        s.draw(with: CGRect(x: body.minX, y: body.midY - h / 2, width: body.width, height: h),
               options: [.usesLineFragmentOrigin])
        ctx.restoreGState()
        NSGraphicsContext.restoreGraphicsState()
    }
}

struct ArrowStyle: Codable, Equatable {
    var weight: Double
    var color: CodableColor
    var startHead: ArrowHead
    var endHead: ArrowHead
    var lineStyle: LineStyle

    init(weight: CGFloat, color: NSColor, startHead: ArrowHead, endHead: ArrowHead, lineStyle: LineStyle) {
        self.weight    = Double(weight)
        self.color     = CodableColor(color)
        self.startHead = startHead
        self.endHead   = endHead
        self.lineStyle = lineStyle
    }

    init(_ a: Arrow) {
        self.init(weight: a.weight, color: a.color, startHead: a.startHead, endHead: a.endHead,
                  lineStyle: a.lineStyle)
    }

    static func == (a: ArrowStyle, b: ArrowStyle) -> Bool {
        sameNumber(a.weight, b.weight) && sameColor(a.color, b.color)
            && a.startHead == b.startHead && a.endHead == b.endHead && a.lineStyle == b.lineStyle
    }

    var summary: String {
        "\(startHead.name) · \(lineStyle.name) · \(endHead.name) · weight \(Int(weight.rounded()))"
    }

    func drawPreview(in r: CGRect) {
        // A gently curved diagonal, lower left to upper right.
        let s = CGPoint(x: r.minX + 7, y: r.maxY - 8)
        let e = CGPoint(x: r.maxX - 7, y: r.minY + 8)
        let bend = CGPoint(x: (s.x + e.x) / 2 - 3, y: (s.y + e.y) / 2 - 3)
        ArrowGeometry.draw(start: s, end: e, bend: bend, startHead: startHead, endHead: endHead,
                           lineStyle: lineStyle, weight: previewBorderWidth(weight),
                           color: color.nsColor, headLength: 7)
    }
}

struct TextStyle: Codable, Equatable {
    var fontName: String
    var fontSize: Double
    var fontColor: CodableColor
    var outlineColor: CodableColor
    var outlineWeight: Double

    init(fontName: String, fontSize: CGFloat, fontColor: NSColor,
         outlineColor: NSColor, outlineWeight: CGFloat) {
        self.fontName      = fontName
        self.fontSize      = Double(fontSize)
        self.fontColor     = CodableColor(fontColor)
        self.outlineColor  = CodableColor(outlineColor)
        self.outlineWeight = Double(outlineWeight)
    }

    init(_ t: TextAnnotation) {
        self.init(fontName: t.fontName, fontSize: t.fontSize, fontColor: t.fontColor,
                  outlineColor: t.outlineColor, outlineWeight: t.outlineWeight)
    }

    static func == (a: TextStyle, b: TextStyle) -> Bool {
        // The outline colour only matters when there's an outline.
        a.fontName == b.fontName && sameNumber(a.fontSize, b.fontSize)
            && sameColor(a.fontColor, b.fontColor) && sameNumber(a.outlineWeight, b.outlineWeight)
            && (a.outlineWeight <= 0 || sameColor(a.outlineColor, b.outlineColor))
    }

    var summary: String {
        var parts = ["\(fontName.replacingOccurrences(of: "-", with: " ")) \(Int(fontSize.rounded()))"]
        parts.append(outlineWeight > 0 ? "outline \(Int(outlineWeight.rounded()))" : "no outline")
        return parts.joined(separator: " · ")
    }

    func drawPreview(in r: CGRect) {
        // "Aa" in the font and colours, at a size that fits the tile; the
        // outline is scaled down with it (but kept visible).
        let size: CGFloat = 17
        let font = NSFont(name: fontName, size: size) ?? .boldSystemFont(ofSize: size)
        let weight = outlineWeight > 0 ? max(0.6, min(2.5, CGFloat(outlineWeight) * size / CGFloat(max(fontSize, 1)))) : 0
        let fill = makeTextAttrStr("Aa", font: font, fontColor: fontColor.nsColor,
                                   outlineColor: outlineColor.nsColor, outlineWeight: weight, strokeOnly: false)
        let s = fill.size()
        let p = CGPoint(x: r.midX - s.width / 2, y: r.midY - s.height / 2)
        if weight > 0 {
            makeTextAttrStr("Aa", font: font, fontColor: fontColor.nsColor,
                            outlineColor: outlineColor.nsColor, outlineWeight: weight, strokeOnly: true).draw(at: p)
        }
        fill.draw(at: p)
    }
}

struct FillStyle: Codable, Equatable {
    var color: CodableColor
    var tolerance: Double   // 0–1
    var global: Bool

    init(color: NSColor, tolerance: CGFloat, global: Bool) {
        self.color     = CodableColor(color)
        self.tolerance = Double(tolerance)
        self.global    = global
    }

    static func == (a: FillStyle, b: FillStyle) -> Bool {
        sameColor(a.color, b.color) && sameNumber(a.tolerance, b.tolerance) && a.global == b.global
    }

    var summary: String {
        "tolerance \(Int((tolerance * 100).rounded()))%" + (global ? " · global" : "")
    }

    func drawPreview(in r: CGRect) {
        // A swatch of the colour (on a checkerboard when it's see-through),
        // with a small globe in the corner for a global fill.
        let box = r.insetBy(dx: 7, dy: 7)
        let path = NSBezierPath(roundedRect: box, xRadius: 4, yRadius: 4)
        if color.a < 1 {
            NSGraphicsContext.saveGraphicsState()
            path.addClip()
            NSColor.white.setFill(); box.fill()
            NSColor(white: 0.8, alpha: 1).setFill()
            let s: CGFloat = 4
            for row in 0...Int(box.height / s) {
                for col in 0...Int(box.width / s) where (row + col) % 2 == 0 {
                    CGRect(x: box.minX + CGFloat(col) * s, y: box.minY + CGFloat(row) * s, width: s, height: s).fill()
                }
            }
            NSGraphicsContext.restoreGraphicsState()
        }
        color.nsColor.setFill(); path.fill()
        NSColor.labelColor.withAlphaComponent(0.25).setStroke()
        path.lineWidth = 1; path.stroke()
        if global, let img = NSImage(systemSymbolName: "globe", accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 8, weight: .semibold)
                .applying(NSImage.SymbolConfiguration(paletteColors: [.white]))) {
            let d: CGFloat = 12
            let c = CGRect(x: box.maxX - d + 3, y: box.maxY - d + 3, width: d, height: d)
            NSColor.black.withAlphaComponent(0.55).setFill()
            NSBezierPath(ovalIn: c).fill()
            let s = img.size
            img.draw(in: CGRect(x: c.midX - s.width / 2, y: c.midY - s.height / 2, width: s.width, height: s.height))
        }
    }
}

// MARK: - StyleLibrary

struct StyleEntry<S: Codable>: Codable {
    var style: S
    var pinned: Bool
}

/// Recently used styles plus pinned ones, kept in display order: pinned first
/// (in the order they were pinned), then recent ones, newest first.
final class StyleLibrary<S: Codable & Equatable> {
    private(set) var entries: [StyleEntry<S>] = []
    private let key: String
    let maxRecent: Int
    let maxPinned: Int
    var onChange: (() -> Void)?

    init(key: String, maxRecent: Int = 8, maxPinned: Int = 24) {
        self.key = key; self.maxRecent = maxRecent; self.maxPinned = maxPinned
        if let data = UserDefaults.standard.data(forKey: key),
           let saved = try? JSONDecoder().decode([StyleEntry<S>].self, from: data) {
            entries = saved.filter { $0.pinned } + saved.filter { !$0.pinned }
        }
    }

    private var pinnedCount: Int { entries.filter { $0.pinned }.count }

    /// Notes that `style` was just used: it moves to the top of the recent
    /// styles (a pinned style stays where it is).
    func record(_ style: S) {
        if let i = entries.firstIndex(where: { $0.style == style }) {
            if entries[i].pinned { return }
            if i == pinnedCount { return }     // already the newest
            entries.remove(at: i)
        }
        entries.insert(StyleEntry(style: style, pinned: false), at: pinnedCount)
        trim(); changed()
    }

    /// Pins an unpinned entry (it moves to the end of the pinned ones) or
    /// unpins a pinned one (it goes to the top of the recent ones).
    func togglePin(at index: Int) {
        guard entries.indices.contains(index) else { return }
        var e = entries.remove(at: index)
        if e.pinned {
            e.pinned = false
            entries.insert(e, at: pinnedCount)
        } else {
            guard pinnedCount < maxPinned else { entries.insert(e, at: index); NSSound.beep(); return }
            e.pinned = true
            entries.insert(e, at: pinnedCount)
        }
        trim(); changed()
    }

    private func trim() {
        var recent = 0
        entries = entries.filter { e in
            if e.pinned { return true }
            recent += 1
            return recent <= maxRecent
        }
    }

    private func changed() {
        if let data = try? JSONEncoder().encode(entries) { UserDefaults.standard.set(data, forKey: key) }
        onChange?()
    }
}

/// The app-wide style libraries.
enum StyleLibraries {
    static let shapes   = StyleLibrary<ShapeStyle>(key: Prefs.shapeStyles)
    static let balloons = StyleLibrary<BalloonStyle>(key: Prefs.balloonStyles)
    static let arrows   = StyleLibrary<ArrowStyle>(key: Prefs.arrowStyles)
    static let fills    = StyleLibrary<FillStyle>(key: Prefs.fillStyles)
    static let texts    = StyleLibrary<TextStyle>(key: Prefs.textStyles)
}

// MARK: - StyleSwatchPanel

/// A grid of style swatches. Click a swatch to apply it. Hovering shows a pin
/// badge on its top-right corner; pinned swatches keep a pin badge, which
/// turns into an × (unpin) on hover.
final class StyleSwatchPanel: NSView, NSViewToolTipOwner {
    struct Item {
        var pinned: Bool
        var tooltip: String
        var draw: (CGRect) -> Void
    }

    var items: [Item] = [] {
        didSet { hover = nil; invalidateIntrinsicContentSize(); needsLayout = true; needsDisplay = true }
    }
    var emptyText = "Styles you use appear here."
    var onApply: ((Int) -> Void)?
    var onTogglePin: ((Int) -> Void)?

    private let tileSize = CGSize(width: 40, height: 34)
    private let gap: CGFloat = 8
    private let inset = NSEdgeInsets(top: 8, left: 14, bottom: 10, right: 14)
    private let badgeRadius: CGFloat = 7
    private var hover: (index: Int, onBadge: Bool)? { didSet { if hover?.index != oldValue?.index || hover?.onBadge != oldValue?.onBadge { needsDisplay = true } } }
    private var lastWidth: CGFloat = 0

    override var isFlipped: Bool { true }

    private func columns(for width: CGFloat) -> Int {
        max(1, Int((width - inset.left - inset.right + gap) / (tileSize.width + gap)))
    }

    override var intrinsicContentSize: NSSize {
        let w = bounds.width > 0 ? bounds.width : 219
        guard !items.isEmpty else { return NSSize(width: NSView.noIntrinsicMetric, height: 34) }
        let rows = (items.count + columns(for: w) - 1) / columns(for: w)
        let h = inset.top + CGFloat(rows) * tileSize.height + CGFloat(rows - 1) * gap + inset.bottom
        return NSSize(width: NSView.noIntrinsicMetric, height: h)
    }

    private func tileRect(_ i: Int) -> CGRect {
        let cols = columns(for: bounds.width)
        let col = i % cols, row = i / cols
        return CGRect(x: inset.left + CGFloat(col) * (tileSize.width + gap),
                      y: inset.top + CGFloat(row) * (tileSize.height + gap),
                      width: tileSize.width, height: tileSize.height)
    }

    private func badgeCenter(_ i: Int) -> CGPoint {
        let r = tileRect(i)
        return CGPoint(x: r.maxX - 2, y: r.minY + 2)
    }

    /// The swatch under `p`, and whether `p` is on its badge.
    private func hit(_ p: CGPoint) -> (index: Int, onBadge: Bool)? {
        for i in items.indices {
            let c = badgeCenter(i)
            if hypot(p.x - c.x, p.y - c.y) <= badgeRadius + 1 { return (i, true) }
        }
        for i in items.indices where tileRect(i).contains(p) { return (i, false) }
        return nil
    }

    override func layout() {
        super.layout()
        if bounds.width != lastWidth { lastWidth = bounds.width; invalidateIntrinsicContentSize() }
        removeAllToolTips()
        for i in items.indices { addToolTip(tileRect(i), owner: self, userData: nil) }
    }

    func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag,
              point: NSPoint, userData data: UnsafeMutableRawPointer?) -> String {
        guard let h = hit(point) else { return "" }
        let item = items[h.index]
        return item.tooltip + (item.pinned ? "\nClick to apply · × to unpin" : "\nClick to apply · pin to keep")
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero,
                                       options: [.mouseMoved, .mouseEnteredAndExited,
                                                 .activeInActiveApp, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    override func mouseMoved(with event: NSEvent) { hover = hit(convert(event.locationInWindow, from: nil)) }
    override func mouseEntered(with event: NSEvent) { hover = hit(convert(event.locationInWindow, from: nil)) }
    override func mouseExited(with event: NSEvent) { hover = nil }

    override func mouseDown(with event: NSEvent) {
        guard let h = hit(convert(event.locationInWindow, from: nil)) else { return }
        // An unpinned swatch's badge only exists while hovered — which it is,
        // since the pointer is on it.
        if h.onBadge { onTogglePin?(h.index) } else { onApply?(h.index) }
    }

    override func draw(_ dirtyRect: NSRect) {
        if items.isEmpty {
            let s = NSAttributedString(string: emptyText, attributes: [
                .font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.tertiaryLabelColor])
            s.draw(at: CGPoint(x: inset.left, y: 8))
            return
        }
        for (i, item) in items.enumerated() {
            let r = tileRect(i)
            let hovered = hover?.index == i
            let tile = NSBezierPath(roundedRect: r, xRadius: 6, yRadius: 6)
            NSColor.labelColor.withAlphaComponent(hovered ? 0.14 : 0.06).setFill()
            tile.fill()
            if item.pinned {
                NSColor.controlAccentColor.withAlphaComponent(0.7).setStroke()
                tile.lineWidth = 1
                tile.stroke()
            }
            NSGraphicsContext.saveGraphicsState()
            tile.addClip()
            item.draw(r)
            NSGraphicsContext.restoreGraphicsState()

            // Badge: pinned → pin (× on hover); unpinned → pin, on hover only.
            guard item.pinned || hovered else { continue }
            let onBadge = hovered && hover?.onBadge == true
            let c = badgeCenter(i)
            let circle = NSBezierPath(ovalIn: CGRect(x: c.x - badgeRadius, y: c.y - badgeRadius,
                                                     width: badgeRadius * 2, height: badgeRadius * 2))
            let fill: NSColor = item.pinned
                ? (hovered ? (onBadge ? .systemRed : NSColor.darkGray) : .controlAccentColor)
                : (onBadge ? .controlAccentColor : NSColor.darkGray)
            fill.setFill(); circle.fill()
            NSColor.white.withAlphaComponent(0.9).setStroke()
            circle.lineWidth = 1; circle.stroke()

            let symbol = item.pinned && hovered ? "xmark" : "pin.fill"
            let config = NSImage.SymbolConfiguration(pointSize: 7, weight: .bold)
                .applying(NSImage.SymbolConfiguration(paletteColors: [.white]))
            if let img = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(config) {
                let s = img.size
                img.draw(in: CGRect(x: c.x - s.width / 2, y: c.y - s.height / 2,
                                    width: s.width, height: s.height))
            }
        }
    }
}
