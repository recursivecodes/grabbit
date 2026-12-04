import AppKit

// MARK: - Tool

enum AnnotationTool { case none, arrow, text, fill, shape, blur, highlight, ocr, spotlight, step, select, balloon }

// MARK: - ShapeType

enum ShapeType {
    case circle
    case rectangle
    case roundedRectangle
}

// MARK: - Shape

struct Shape {
    var id = UUID()
    var zOrder: Int = 0
    var rect: CGRect      // normalized 0-1 relative to imageDisplayRect, y=0 at bottom
    var shapeType: ShapeType
    var borderWeight: CGFloat
    var borderColor: NSColor
    var fillColor: NSColor
    /// Corner radius for `.roundedRectangle`, in display points (scaled for
    /// export like `borderWeight`). Clamped to half the shorter side when drawn.
    var cornerRadius: CGFloat = 10
    /// Turn about the centre of `rect`, in radians (see `Rotation`).
    var rotation: CGFloat = 0
}

// MARK: - BlurRegion

enum BlurStyle { case blur, pixelate }

struct BlurRegion {
    var id = UUID()
    var zOrder: Int = 0
    var rect: CGRect      // normalized 0-1 relative to imageDisplayRect, y=0 at bottom
    var intensity: CGFloat // 0-100
    var style: BlurStyle
}

// MARK: - Highlight

struct Highlight {
    var id = UUID()
    var zOrder: Int = 0
    var rect: CGRect      // normalized 0-1 relative to imageDisplayRect, y=0 at bottom
    var color: NSColor
    var opacity: CGFloat  // 0-1
}

// MARK: - Spotlight

struct Spotlight {
    var id = UUID()
    var zOrder: Int = 0
    var rect: CGRect      // normalized 0-1 relative to imageDisplayRect, y=0 at bottom
    var overlayColor: NSColor
    var overlayOpacity: CGFloat  // 0-1
    var shapeType: ShapeType
}

// MARK: - StepBadge

struct StepBadge {
    var id = UUID()
    var zOrder: Int = 0
    var center: CGPoint   // normalized 0-1, y=0 at bottom
    var number: Int
    var diameter: CGFloat // display points, scaled for export like fontSize
    var fillColor: NSColor
    var textColor: NSColor
}

// MARK: - ImageLayer

/// A bitmap layer — typically a region copied from the base screenshot (or an
/// image pasted from another app) that can be moved, resized and z-ordered
/// like any other annotation.
struct ImageLayer {
    var id = UUID()
    var zOrder: Int = 0
    var rect: CGRect      // normalized 0-1 relative to imageDisplayRect, y=0 at bottom
    var image: CGImage
    /// Turn about the centre of `rect`, in radians (see `Rotation`).
    var rotation: CGFloat = 0
}

// MARK: - Arrow

struct Arrow {
    var id = UUID()
    var zOrder: Int = 0
    var start: CGPoint  // normalized 0-1 relative to imageDisplayRect, y=0 at bottom
    var end: CGPoint
    var weight: CGFloat
    var color: NSColor
    var startHead: ArrowHead = .none
    var endHead: ArrowHead = .open
    var lineStyle: LineStyle = .solid
    /// Where the line passes halfway along when it's bent into a curve
    /// (normalized like `start`); nil for a straight arrow.
    var bend: CGPoint? = nil
}

// MARK: - TextAnnotation

struct TextAnnotation {
    var id = UUID()
    var zOrder: Int = 0
    var position: CGPoint   // normalized 0-1, y=0 at bottom; baseline-left of text
    var content: String
    var fontName: String
    var fontSize: CGFloat
    var fontColor: NSColor
    var outlineColor: NSColor
    var outlineWeight: CGFloat
}

// MARK: - Attributed string helper

func makeTextAttrStr(_ content: String, font: NSFont,
                      fontColor: NSColor, outlineColor: NSColor,
                      outlineWeight: CGFloat, strokeOnly: Bool) -> NSAttributedString {
    var attrs: [NSAttributedString.Key: Any] = [.font: font]
    if strokeOnly && outlineWeight > 0 {
        let pct = (outlineWeight * 2.0 / font.pointSize) * 100.0
        attrs[.strokeColor]     = outlineColor
        attrs[.strokeWidth]     = pct
        attrs[.foregroundColor] = NSColor.clear
    } else {
        attrs[.foregroundColor] = fontColor
    }
    return NSAttributedString(string: content, attributes: attrs)
}

// MARK: - AnnotationOverlay
//
// Pure view — owns no model state. All annotation data is read from `document`
// and all mutations go through document methods (which register undo).

class AnnotationOverlay: NSView {

    // MARK: Document reference
    weak var document: GrabbitDocument?

    var arrows:          [Arrow]          { document?.arrows          ?? [] }
    var textAnnotations: [TextAnnotation] { document?.textAnnotations ?? [] }
    var shapes:          [Shape]          { document?.shapes          ?? [] }
    var blurRegions:     [BlurRegion]     { document?.blurRegions     ?? [] }
    var highlights:      [Highlight]      { document?.highlights      ?? [] }
    var spotlights:      [Spotlight]      { document?.spotlights      ?? [] }
    var stepBadges:      [StepBadge]      { document?.stepBadges      ?? [] }
    var imageLayers:     [ImageLayer]     { document?.imageLayers     ?? [] }
    var balloons:        [Balloon]        { document?.balloons        ?? [] }

    // MARK: Current tool defaults (set by EditorWindowController from sidebar)
    var currentWeight:        CGFloat   = 2
    var currentColor:         NSColor   = .systemRed
    var currentStartHead:     ArrowHead = .none
    var currentEndHead:       ArrowHead = .open
    var currentLineStyle:     LineStyle = .solid
    var currentFontName:      String    = "Helvetica-Bold"
    var currentFontSize:      CGFloat   = 24
    var currentFontColor:     NSColor   = .white
    var currentOutlineColor:  NSColor   = .black
    var currentOutlineWeight: CGFloat   = 2
    var currentShapeType:     ShapeType = .rectangle
    var currentBorderWeight:  CGFloat   = 2
    var currentBorderColor:   NSColor   = .black
    var currentFillColor:     NSColor   = .clear
    /// Radius for new rounded rectangles — follows the last radius the user set.
    var currentCornerRadius:  CGFloat   = 10
    var currentBlurIntensity: CGFloat   = 80
    var currentBlurStyle:     BlurStyle = .blur
    var currentHighlightColor:       NSColor = NSColor(red: 1.0, green: 0.95, blue: 0.0, alpha: 1.0)
    var currentHighlightOpacity:     CGFloat = 0.4
    var currentSpotlightOverlayColor:   NSColor = .black
    var currentSpotlightOverlayOpacity: CGFloat = 0.5
    var currentSpotlightShapeType:      ShapeType = .rectangle
    var currentStepDiameter:  CGFloat = 32
    var currentStepFillColor: NSColor = .systemBlue
    var currentStepTextColor: NSColor = .white
    var currentBalloonShapeType:    ShapeType = .roundedRectangle
    var currentBalloonFontName:     String    = "Helvetica"
    var currentBalloonFontSize:     CGFloat   = 24
    var currentBalloonTextColor:    NSColor   = .black
    var currentBalloonBorderWeight: CGFloat   = 2
    var currentBalloonBorderColor:  NSColor   = .systemRed
    var currentBalloonFillColor:    NSColor   = .white
    var currentBalloonOpacity:      CGFloat   = 1

    // MARK: Active tool
    var activeTool: AnnotationTool = .none {
        didSet {
            window?.invalidateCursorRects(for: self)
            if activeTool != .arrow     { selectedArrowID = nil }
            if activeTool != .text      { if editingID != nil { finalizeEditing() }; selectedTextID = nil }
            if activeTool != .balloon   { if editingBalloonID != nil { finalizeEditing() }; selectedBalloonID = nil }
            if activeTool != .shape     { selectedShapeID = nil }
            if activeTool != .blur      { selectedBlurID = nil }
            if activeTool != .highlight { selectedHighlightID = nil }
            if activeTool != .spotlight { selectedSpotlightID = nil }
            if activeTool != .step      { selectedStepID = nil }
            if activeTool != .select    { selectedImageLayerID = nil; selectionRect = nil }
            if activeTool != .fill      { onFillHover?(nil) }
            extraSelectedIDs.removeAll()
            needsDisplay = true
        }
    }

    // MARK: Callbacks
    var imageDisplayRectProvider: (() -> CGRect)?
    var onCopy:                   (() -> Void)?
    var onTextSelectionChanged:   ((TextAnnotation?) -> Void)?
    var onStepSelectionChanged:   ((StepBadge?) -> Void)?
    var onShapeSelectionChanged:  ((Shape?) -> Void)?
    var onBalloonSelectionChanged: ((Balloon?) -> Void)?
    /// Fire when the user draws a new shape / balloon (for the recent styles).
    var onShapeCreated:           ((Shape) -> Void)?
    var onArrowCreated:           ((Arrow) -> Void)?
    var onArrowSelectionChanged:  ((Arrow?) -> Void)?
    var onBalloonCreated:         ((Balloon) -> Void)?
    /// Fires when typing a text ends and it has something in it.
    var onTextFinished:           ((TextAnnotation) -> Void)?
    var onActivateTool:           ((AnnotationTool) -> Void)?
    var onSelectionChanged:       ((AnnotationTool) -> Void)?  // fires when a hit-test selects an annotation
    var imageProvider:            (() -> NSImage?)?
    /// Fires with a normalized (0-1) rect when the user finishes dragging an OCR region.
    var onOCRRegionSelected:      ((CGRect) -> Void)?
    /// Fires with the normalized point clicked with the Fill tool.
    var onFill:                   ((CGPoint) -> Void)?
    /// With the Fill tool, fires as the pointer moves over this view (its
    /// location here), and with nil when it leaves or the tool changes.
    var onFillHover:              ((CGPoint?) -> Void)?
    /// Set while the Fill tool's lens shows, which replaces the pointer.
    var fillLensShowing = false

    /// An invisible pointer, for when the lens stands in for it.
    private static let noCursor = NSCursor(image: NSImage(size: NSSize(width: 16, height: 16)),
                                           hotSpot: NSPoint(x: 8, y: 8))

    /// The Fill tool's pointer without the lens: a fine crosshair that stops
    /// short of a small square around the point a click fills from. Black on
    /// a thin white edge, so it shows on dark and light pictures alike.
    static let fillCursor: NSCursor = {
        let s: CGFloat = 25, c: CGFloat = 12.5, half: CGFloat = 3, gap: CGFloat = 6
        let image = NSImage(size: NSSize(width: s, height: s), flipped: false) { _ in
            let p = NSBezierPath()
            p.move(to: CGPoint(x: 1, y: c));      p.line(to: CGPoint(x: c - gap, y: c))
            p.move(to: CGPoint(x: c + gap, y: c)); p.line(to: CGPoint(x: s - 1, y: c))
            p.move(to: CGPoint(x: c, y: 1));      p.line(to: CGPoint(x: c, y: c - gap))
            p.move(to: CGPoint(x: c, y: c + gap)); p.line(to: CGPoint(x: c, y: s - 1))
            p.append(NSBezierPath(rect: CGRect(x: c - half, y: c - half, width: half * 2, height: half * 2)))
            NSColor.white.withAlphaComponent(0.9).setStroke()
            p.lineWidth = 2.5; p.stroke()
            NSColor.black.setStroke()
            p.lineWidth = 1; p.stroke()
            return true
        }
        return NSCursor(image: image, hotSpot: NSPoint(x: c, y: c))
    }()

    /// Sets the pointer for wherever the mouse is now (after the lens is
    /// switched on or off).
    func refreshCursor() {
        guard let win = window else { return }
        let loc = convert(win.mouseLocationOutsideOfEventStream, from: nil)
        if bounds.contains(loc) { updateCursor(at: loc) }
    }

    // MARK: Selection state (view-only, not model)
    private var selectedArrowID: UUID? {
        didSet {
            guard selectedArrowID != oldValue else { return }
            onArrowSelectionChanged?(selectedArrowID.flatMap { id in arrows.first { $0.id == id } })
        }
    }
    private var selectedTextID:  UUID? {
        didSet {
            let ann = selectedTextID.flatMap { id in textAnnotations.first { $0.id == id } }
            onTextSelectionChanged?(ann)
        }
    }
    private var selectedShapeID:      UUID? {
        didSet {
            guard selectedShapeID != oldValue else { return }
            onShapeSelectionChanged?(selectedShapeID.flatMap { id in shapes.first { $0.id == id } })
        }
    }
    private var selectedBalloonID:    UUID? {
        didSet {
            guard selectedBalloonID != oldValue else { return }
            onBalloonSelectionChanged?(selectedBalloonID.flatMap { id in balloons.first { $0.id == id } })
        }
    }
    private var selectedBlurID:       UUID?
    private var selectedHighlightID:  UUID?
    private var selectedSpotlightID:  UUID?
    private var selectedImageLayerID: UUID?
    /// Items added to the selection with ⇧/⌘-click, on top of the primary
    /// (single-typed) selection above. Used for multi-item actions such as Delete.
    private var extraSelectedIDs: Set<UUID> = []
    /// The marquee drawn with the Select tool (normalized, y=0 at bottom), or nil.
    private(set) var selectionRect:   CGRect?
    private var selectedStepID:       UUID? {
        didSet {
            let badge = selectedStepID.flatMap { id in stepBadges.first { $0.id == id } }
            onStepSelectionChanged?(badge)
        }
    }

    /// A resize handle: a corner, or (for shapes, balloons and selections)
    /// the middle of an edge, which moves only that edge.
    enum ResizeCorner {
        case topLeft, topRight, bottomLeft, bottomRight
        case top, bottom, left, right
        var isEdge: Bool {
            switch self {
            case .top, .bottom, .left, .right: return true
            default: return false
            }
        }
    }

    fileprivate enum DragState {
        case none
        case newArrow(start: CGPoint, current: CGPoint)
        case movingArrowWhole(id: UUID, origStart: CGPoint, origEnd: CGPoint, lastLoc: CGPoint)
        case movingArrowTail(id: UUID, origStart: CGPoint)
        case movingArrowHead(id: UUID)
        /// Dragging the middle handle to bend the arrow.
        case bendingArrow(id: UUID)
        case movingText(id: UUID, origPos: CGPoint, lastLoc: CGPoint)
        case newShape(start: CGPoint, current: CGPoint)
        case movingShapeWhole(id: UUID, origRect: CGRect, lastLoc: CGPoint)
        case resizingShape(id: UUID, corner: ResizeCorner, originalRect: CGRect)
        case adjustingCornerRadius(id: UUID)
        case newBlur(start: CGPoint, current: CGPoint)
        case movingBlurWhole(id: UUID, origRect: CGRect, lastLoc: CGPoint)
        case resizingBlur(id: UUID, corner: ResizeCorner, originalRect: CGRect)
        case newHighlight(start: CGPoint, current: CGPoint)
        case movingHighlightWhole(id: UUID, origRect: CGRect, lastLoc: CGPoint)
        case resizingHighlight(id: UUID, corner: ResizeCorner, originalRect: CGRect)
        case newOCR(start: CGPoint, current: CGPoint)
        case newSpotlight(start: CGPoint, current: CGPoint)
        case movingSpotlightWhole(id: UUID, origRect: CGRect, lastLoc: CGPoint)
        case resizingSpotlight(id: UUID, corner: ResizeCorner, originalRect: CGRect)
        case newStep(position: CGPoint)
        case movingStep(id: UUID, origCenter: CGPoint, currentCenter: CGPoint)
        case newSelection(start: CGPoint, current: CGPoint)
        case movingImageLayerWhole(id: UUID, origRect: CGRect, lastLoc: CGPoint)
        /// Dragging from inside the region selection. `image` is the copied
        /// pixels, taken once the pointer has actually moved (nil until then).
        /// With `cut` (⌘-drag), dropping also clears the area to transparent.
        case liftingSelection(rect: CGRect, start: CGPoint, image: CGImage?, cut: Bool)
        case resizingImageLayer(id: UUID, corner: ResizeCorner, originalRect: CGRect)
        case newBalloon(start: CGPoint, current: CGPoint)
        case movingBalloonWhole(id: UUID, origRect: CGRect)
        /// Dragging the middle handle: the body moves, the tail tips stay put.
        case movingBalloonBody(id: UUID, origRect: CGRect)
        case resizingBalloon(id: UUID, corner: ResizeCorner, originalRect: CGRect)
        /// Dragging a tail tip (`index`), or a new tail out of the + handle (nil).
        case draggingBalloonTail(id: UUID, index: Int?)
        /// Dragging the rotation handle of a shape, balloon or selection about
        /// `center`; `startAngle` is the pointer's angle when it was pressed.
        case rotating(id: UUID, center: CGPoint, startAngle: CGFloat, origRotation: CGFloat)
    }
    private var dragState: DragState = .none

    // Live drag scratch vars — updated each mouseDragged tick, committed at mouseUp.
    private var liveDragArrowStart: CGPoint?
    private var liveDragArrowEnd:   CGPoint?
    private var liveDragArrowBend:  CGPoint?   // while dragging the middle handle
    private var liveDragRect:       CGRect?
    private var liveDragTextPos:    CGPoint?   // for text move preview
    private var liveCornerRadius:   CGFloat?   // for corner-radius drag preview
    private var liveRotation:       CGFloat?   // while dragging a rotation handle
    private var liveTailTip:        CGPoint?   // view coords, for tail drag preview
    // Anchor point (view coords) captured at mouseDown for whole-move drags.
    private var dragAnchor:         CGPoint = .zero

    // Inline text editing
    private var editingScrollView: NSScrollView?
    private var editingTextView:   EscapableTextView?
    private var editingID:         UUID?
    private var editingBalloonID:  UUID?

    override var isFlipped: Bool { false }
    override var acceptsFirstResponder: Bool { true }

    var imageDisplayRect: CGRect { imageDisplayRectProvider?() ?? bounds }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        struct DrawItem { let zOrder: Int; let draw: () -> Void }
        var items: [DrawItem] = []

        // While cutting, show the area being lifted as already empty (under
        // the annotations, which stay where they are).
        if case .liftingSelection(let rect, _, _?, true) = dragState {
            let img = imageDisplayRect
            drawCheckerboard(in: img, clippedTo: normRectToView(rect).standardized)
        }

        for arrow in arrows {
            let a = arrow
            let (ns, ne) = liveEnds(of: a)
            let drawStart = toView(ns), drawEnd = toView(ne)
            let drawBend = liveBend(of: a).map(toView)
            items.append(DrawItem(zOrder: a.zOrder) {
                ArrowGeometry.draw(start: drawStart, end: drawEnd, bend: drawBend,
                                   startHead: a.startHead, endHead: a.endHead, lineStyle: a.lineStyle,
                                   weight: a.weight, color: a.color)
                if self.selectedArrowID == a.id {
                    self.drawArrowTailHandle(at: drawStart)
                    self.drawArrowTailHandle(at: drawEnd)    // the tip can be dragged too
                    self.drawArrowBendHandle(at: ArrowGeometry.middle(start: drawStart, end: drawEnd,
                                                                      bend: drawBend))
                }
            })
        }

        for ann in textAnnotations {
            let a = ann
            guard a.id != editingID else { continue }
            items.append(DrawItem(zOrder: a.zOrder) {
                var drawAnn = a
                if case .movingText(let id, _, _) = self.dragState,
                   id == a.id, let lp = self.liveDragTextPos {
                    drawAnn.position = lp
                }
                self.drawTextAnnotation(drawAnn, selected: self.selectedTextID == a.id)
            })
        }

        for shape in shapes {
            let s = shape
            let drawRect: CGRect
            if dragState.isMovingOrResizingShape(id: s.id), let lr = liveDragRect {
                drawRect = lr
            } else {
                let viewOrigin = toView(s.rect.origin)
                let viewSize = CGSize(width: s.rect.width * imageDisplayRect.width,
                                     height: s.rect.height * imageDisplayRect.height)
                drawRect = CGRect(origin: viewOrigin, size: viewSize)
            }
            let radius: CGFloat
            if case .adjustingCornerRadius(let id) = dragState, id == s.id, let lr = liveCornerRadius {
                radius = lr
            } else {
                radius = s.cornerRadius
            }
            let turn = rotation(of: s.id), dr = drawRect.standardized
            items.append(DrawItem(zOrder: s.zOrder) {
                Rotation.drawing(rotatedBy: turn, about: CGPoint(x: dr.midX, y: dr.midY)) {
                    self.drawShapeRect(dr, shapeType: s.shapeType,
                                       borderWeight: s.borderWeight, borderColor: s.borderColor,
                                       fillColor: s.fillColor, cornerRadius: radius,
                                       selected: self.selectedShapeID == s.id)
                    if self.selectedShapeID == s.id {
                        self.drawCornerHandles(for: dr, edges: true)
                        self.drawRotationHandle(for: dr)
                        if s.shapeType == .roundedRectangle {
                            self.drawCornerRadiusHandle(
                                at: self.cornerRadiusHandlePoint(for: drawRect, radius: radius))
                        }
                    }
                }
            })
        }

        for region in blurRegions {
            let r = region
            let drawRect: CGRect
            let sampleRect: CGRect  // normalized rect used to sample pixels from the source image
            if dragState.isMovingOrResizingBlur(id: r.id), let lr = liveDragRect {
                drawRect   = lr
                sampleRect = viewRectToNorm(lr.standardized)
            } else {
                let viewOrigin = toView(r.rect.origin)
                let viewSize = CGSize(width: r.rect.width * imageDisplayRect.width,
                                     height: r.rect.height * imageDisplayRect.height)
                drawRect   = CGRect(origin: viewOrigin, size: viewSize)
                sampleRect = r.rect
            }
            items.append(DrawItem(zOrder: r.zOrder) {
                var drawRegion = r
                drawRegion.rect = sampleRect
                self.drawBlurRegion(drawRegion, viewRect: drawRect.standardized,
                                    selected: self.selectedBlurID == r.id)
            })
        }

        for highlight in highlights {
            let h = highlight
            let drawRect: CGRect
            if dragState.isMovingOrResizingHighlight(id: h.id), let lr = liveDragRect {
                drawRect = lr
            } else {
                let viewOrigin = toView(h.rect.origin)
                let viewSize = CGSize(width: h.rect.width * imageDisplayRect.width,
                                     height: h.rect.height * imageDisplayRect.height)
                drawRect = CGRect(origin: viewOrigin, size: viewSize)
            }
            items.append(DrawItem(zOrder: h.zOrder) {
                self.drawHighlightRect(drawRect.standardized, color: h.color,
                                       opacity: h.opacity,
                                       selected: self.selectedHighlightID == h.id)
                if self.selectedHighlightID == h.id {
                    self.drawCornerHandles(for: drawRect.standardized)
                }
            })
        }

        // Spotlights are drawn together in a single overlay pass (via drawAllSpotlights)
        // so that multiple spotlights don't mask each other. We insert one DrawItem at
        // the lowest zOrder among all spotlights so the combined overlay sorts correctly.
        if !spotlights.isEmpty {
            let minZ = spotlights.map { $0.zOrder }.min() ?? 0
            // Capture the live-drag state for the spotlight currently being moved/resized.
            let liveDragSpotlightID: UUID? = {
                for s in spotlights {
                    if dragState.isMovingOrResizingSpotlight(id: s.id) { return s.id }
                }
                return nil
            }()
            let capturedLiveDragRect = liveDragRect
            items.append(DrawItem(zOrder: minZ) {
                self.drawAllSpotlights(liveDragRect: capturedLiveDragRect,
                                       liveDragID: liveDragSpotlightID)
            })
        }

        for badge in stepBadges {
            let b = badge
            var drawBadge = b
            if case .movingStep(let id, _, let current) = dragState, id == b.id {
                drawBadge.center = current
            }
            items.append(DrawItem(zOrder: b.zOrder) {
                self.drawStepBadge(drawBadge, selected: self.selectedStepID == b.id)
            })
        }

        for layer in imageLayers {
            let l = layer
            let drawRect: CGRect
            if dragState.isMovingOrResizingImageLayer(id: l.id), let lr = liveDragRect {
                drawRect = lr.standardized
            } else {
                drawRect = normRectToView(l.rect).standardized
            }
            let turn = rotation(of: l.id)
            items.append(DrawItem(zOrder: l.zOrder) {
                Rotation.drawing(rotatedBy: turn, about: CGPoint(x: drawRect.midX, y: drawRect.midY)) {
                    self.drawImageLayer(l, viewRect: drawRect,
                                        selected: self.selectedImageLayerID == l.id)
                }
            })
        }

        for balloon in balloons {
            let b = balloon
            var body = viewRect(for: b.rect).standardized
            var tips = b.tails.map { toView($0) }
            if dragState.isMovingOrResizingBalloon(id: b.id), let lr = liveDragRect?.standardized {
                if case .movingBalloonWhole = dragState {
                    let dx = lr.minX - body.minX, dy = lr.minY - body.minY
                    tips = tips.map { CGPoint(x: $0.x + dx, y: $0.y + dy) }
                }
                body = lr
            }
            if case .draggingBalloonTail(let id, let index) = dragState, id == b.id, let tip = liveTailTip {
                if let index, tips.indices.contains(index) { tips[index] = tip }
                else if index == nil { tips.append(tip) }
            }
            let selected = selectedBalloonID == b.id
            let editing  = editingBalloonID == b.id
            // Drawn turned, with the tips turned back into its frame so they
            // still land where they point.
            let turn = rotation(of: b.id), centre = CGPoint(x: body.midX, y: body.midY)
            let localTips = tips.map { Rotation.rotate($0, by: -turn, about: centre) }
            items.append(DrawItem(zOrder: b.zOrder) {
                Rotation.drawing(rotatedBy: turn, about: centre) {
                    BalloonGeometry.draw(b, body: body, tips: localTips, scale: 1, drawText: !editing)
                    if selected { self.drawBalloonSelection(body: body, tips: localTips, editing: editing) }
                }
            })
        }

        items.sorted { $0.zOrder < $1.zOrder }.forEach { $0.draw() }

        // The angle, next to the rotation handle, while it's being turned.
        if case .rotating(let id, let centre, _, _) = dragState, let a = liveRotation,
           let vr = (shapes.first(where: { $0.id == id })?.rect
                     ?? balloons.first(where: { $0.id == id })?.rect
                     ?? imageLayers.first(where: { $0.id == id })?.rect).map({ viewRect(for: $0).standardized }) {
            let h = Rotation.rotate(rotationHandlePoint(for: vr), by: a, about: centre)
            let text = NSAttributedString(string: "\(Rotation.degrees(a))°", attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 11 * ui, weight: .medium),
                .foregroundColor: NSColor.white])
            let ts = text.size()
            let box = CGRect(x: h.x + 10 * ui, y: h.y + 6 * ui, width: ts.width + 10 * ui, height: ts.height + 4 * ui)
            NSColor.black.withAlphaComponent(0.7).setFill()
            NSBezierPath(roundedRect: box, xRadius: 4 * ui, yRadius: 4 * ui).fill()
            text.draw(at: CGPoint(x: box.minX + 5 * ui, y: box.minY + 2 * ui))
        }

        // Outlines for items added to the selection with ⇧/⌘-click.
        for id in extraSelectedIDs {
            guard let r = viewBounds(of: id) else { continue }
            let path = NSBezierPath(rect: r)
            path.lineWidth = 1.5 * ui
            NSColor.selectedControlColor.withAlphaComponent(0.9).setStroke()
            path.setLineDash([5 * ui, 3 * ui], count: 2, phase: 0); path.stroke()
        }

        // Region selection marquee (Select tool) — drawn above all annotations.
        if case .newSelection(let s, let c) = dragState {
            drawSelectionMarquee(CGRect(origin: s, size: CGSize(width: c.x-s.x, height: c.y-s.y)).standardized)
        } else if case .liftingSelection(_, _, let img?, _) = dragState, let lr = liveDragRect {
            // The lifted copy follows the pointer until it's dropped.
            drawImageLayer(ImageLayer(rect: .zero, image: img), viewRect: lr.standardized, selected: true)
        } else if let sel = selectionRect {
            drawSelectionMarquee(normRectToView(sel).standardized)
        }

        // In-progress new annotations drawn on top.
        if case .newArrow(let s, let c) = dragState {
            ArrowGeometry.draw(start: s, end: c, bend: nil, startHead: currentStartHead,
                               endHead: currentEndHead, lineStyle: currentLineStyle,
                               weight: currentWeight, color: currentColor)
        }
        if case .newShape(let s, let c) = dragState {
            let rect = CGRect(origin: s, size: CGSize(width: c.x-s.x, height: c.y-s.y)).standardized
            drawShapeRect(rect, shapeType: currentShapeType,
                         borderWeight: currentBorderWeight, borderColor: currentBorderColor,
                         fillColor: currentFillColor, cornerRadius: currentCornerRadius,
                         selected: false)
        }
        if case .newBlur(let s, let c) = dragState {
            let rect = CGRect(origin: s, size: CGSize(width: c.x-s.x, height: c.y-s.y)).standardized
            let normRect = viewRectToNorm(rect)
            var preview = BlurRegion(rect: normRect,
                                     intensity: currentBlurIntensity,
                                     style: currentBlurStyle)
            drawBlurRegion(preview, viewRect: rect, selected: false)
            // Draw the placing border on top of the blur preview.
            drawBlurRegionBorder(rect, selected: false, placing: true)
        }
        if case .newHighlight(let s, let c) = dragState {
            let rect = CGRect(origin: s, size: CGSize(width: c.x-s.x, height: c.y-s.y)).standardized
            drawHighlightRect(rect, color: currentHighlightColor,
                              opacity: currentHighlightOpacity, selected: false)
        }
        if case .newOCR(let s, let c) = dragState {
            let rect = CGRect(origin: s, size: CGSize(width: c.x-s.x, height: c.y-s.y)).standardized
            drawOCRRegion(rect)
        }
        if case .newSpotlight(let s, let c) = dragState {
            let rect = CGRect(origin: s, size: CGSize(width: c.x-s.x, height: c.y-s.y)).standardized
            drawSpotlightRect(rect, overlayColor: currentSpotlightOverlayColor,
                              opacity: currentSpotlightOverlayOpacity,
                              shapeType: currentSpotlightShapeType, selected: false)
        }
        if case .newBalloon(let s, let c) = dragState,
           let body = BalloonGeometry.dragOutBody(tip: s, cursor: c, size: newBalloonSize) {
            BalloonGeometry.draw(newBalloonTemplate(rect: .zero), body: body, tips: [s], scale: 1)
        }
        if case .newStep(let position) = dragState {
            let norm = toNorm(position)
            let nextNum = min(99, (document?.stepBadges.map { $0.number }.max() ?? 0) + 1)
            let preview = StepBadge(center: norm, number: nextNum,
                                    diameter: currentStepDiameter,
                                    fillColor: currentStepFillColor,
                                    textColor: currentStepTextColor)
            drawStepBadge(preview, selected: false)
        }
    }

    // MARK: - Draw helpers

    private func drawTextAnnotation(_ ann: TextAnnotation, selected: Bool) {
        let pt = toView(ann.position)
        let font = NSFont(name: ann.fontName, size: ann.fontSize)
                   ?? NSFont.boldSystemFont(ofSize: ann.fontSize)
        if !ann.content.isEmpty {
            if ann.outlineWeight > 0 {
                makeTextAttrStr(ann.content, font: font, fontColor: .clear,
                                outlineColor: ann.outlineColor,
                                outlineWeight: ann.outlineWeight, strokeOnly: true).draw(at: pt)
            }
            makeTextAttrStr(ann.content, font: font, fontColor: ann.fontColor,
                            outlineColor: ann.outlineColor,
                            outlineWeight: ann.outlineWeight, strokeOnly: false).draw(at: pt)
        }
        if selected {
            let path = NSBezierPath(rect: textHitRect(ann))
            path.lineWidth = 1.5 * ui
            NSColor.selectedControlColor.withAlphaComponent(0.9).setStroke()
            path.setLineDash([5 * ui, 3 * ui], count: 2, phase: 0); path.stroke()
        }
    }

    /// An arrow's ends (normalized), following the pointer while they're dragged.
    private func liveEnds(of a: Arrow) -> (CGPoint, CGPoint) {
        if dragState.isMovingArrow(id: a.id) || dragState.isMovingArrowTail(id: a.id)
            || dragState.isMovingArrowHead(id: a.id),
           let ls = liveDragArrowStart, let le = liveDragArrowEnd {
            return (ls, le)
        }
        return (a.start, a.end)
    }

    /// An arrow's bend point (normalized): following the pointer while the
    /// middle handle is dragged, and keeping the curve's shape while an end
    /// or the whole arrow moves.
    private func liveBend(of a: Arrow) -> CGPoint? {
        if dragState.isBendingArrow(id: a.id) { return liveDragArrowBend }
        guard let bend = a.bend else { return nil }
        let (ls, le) = liveEnds(of: a)
        guard ls != a.start || le != a.end else { return bend }
        // In view space, where the image's x and y scales are the same.
        return toNorm(ArrowGeometry.movedBend(toView(bend), from: toView(a.start), toView(a.end),
                                              to: toView(ls), toView(le)))
    }

    /// The middle handle that bends an arrow: a small square, so it reads
    /// differently from the round end handles.
    private func drawArrowBendHandle(at point: CGPoint) {
        let r: CGFloat = 5 * ui
        let sq = NSBezierPath(rect: CGRect(x: point.x - r, y: point.y - r, width: r * 2, height: r * 2))
        NSColor.systemBlue.setFill(); sq.fill()
        NSColor.white.setStroke(); sq.lineWidth = 1.5 * ui; sq.stroke()
    }

    private func drawArrowTailHandle(at point: CGPoint) {
        let r: CGFloat = 7 * ui
        let circle = NSBezierPath(ovalIn: CGRect(x: point.x-r, y: point.y-r,
                                                  width: r*2, height: r*2))
        NSColor.white.setFill(); circle.fill()
        NSColor.systemBlue.setStroke(); circle.lineWidth = 2 * ui; circle.stroke()
    }

    private func drawShapeRect(_ rect: CGRect, shapeType: ShapeType,
                               borderWeight: CGFloat, borderColor: NSColor,
                               fillColor: NSColor, cornerRadius: CGFloat, selected: Bool) {
        let r = rect.standardized
        let path = NSBezierPath()
        switch shapeType {
        case .circle:           path.appendOval(in: r)
        case .rectangle:        path.appendRect(r)
        case .roundedRectangle:
            let cr = clampedCornerRadius(cornerRadius, for: r)
            path.appendRoundedRect(r, xRadius: cr, yRadius: cr)
        }
        if fillColor.alphaComponent > 0 { fillColor.setFill(); path.fill() }
        // A 0-width stroke would still draw a hairline, so skip it entirely.
        if borderWeight > 0 { borderColor.setStroke(); path.lineWidth = borderWeight; path.stroke() }
        if selected {
            let pad = 4 * ui
            let selPath = NSBezierPath(rect: r.insetBy(dx: -pad, dy: -pad))
            selPath.lineWidth = 1.5 * ui
            NSColor.selectedControlColor.withAlphaComponent(0.9).setStroke()
            selPath.setLineDash([5 * ui, 3 * ui], count: 2, phase: 0); selPath.stroke()
        }
    }

    // MARK: Corner radius handle

    /// Smallest distance of the diamond from the top-right corner, so it never
    /// sits on top of that corner's resize handle when the radius is small.
    private var cornerRadiusHandleMinInset: CGFloat { 18 * ui }

    private func clampedCornerRadius(_ radius: CGFloat, for rect: CGRect) -> CGFloat {
        let r = rect.standardized
        return max(0, min(radius, min(r.width, r.height) / 2))
    }

    /// Where the diamond sits: on the top edge, where the top-right curve begins.
    private func cornerRadiusHandlePoint(for rect: CGRect, radius: CGFloat) -> CGPoint {
        let r = rect.standardized
        let inset = max(clampedCornerRadius(radius, for: r), cornerRadiusHandleMinInset)
        return CGPoint(x: max(r.minX, r.maxX - inset), y: r.maxY)
    }

    /// The classic yellow diamond used for corner-radius adjustment.
    private func drawCornerRadiusHandle(at p: CGPoint) {
        let d: CGFloat = 8 * ui   // half-diagonal: 16 pt tip to tip on screen
        let diamond = NSBezierPath()
        diamond.move(to: CGPoint(x: p.x, y: p.y + d))
        diamond.line(to: CGPoint(x: p.x + d, y: p.y))
        diamond.line(to: CGPoint(x: p.x, y: p.y - d))
        diamond.line(to: CGPoint(x: p.x - d, y: p.y))
        diamond.close()
        NSColor.systemYellow.setFill(); diamond.fill()
        NSColor.black.withAlphaComponent(0.8).setStroke()
        diamond.lineWidth = 1.5 * ui; diamond.stroke()
    }

    /// If `pt` is on the selected rounded rectangle's diamond, returns that shape.
    private func hitCornerRadiusHandle(at pt: CGPoint) -> Shape? {
        guard let id = selectedShapeID,
              let s = shapes.first(where: { $0.id == id }),
              s.shapeType == .roundedRectangle else { return nil }
        let vr = viewRect(for: s.rect)
        let h = cornerRadiusHandlePoint(for: vr, radius: s.cornerRadius), lp = unturned(pt, s.rotation, in: vr)
        return hypot(lp.x - h.x, lp.y - h.y) <= handleRadius ? s : nil
    }

    private func drawResizeHandle(at point: CGPoint) {
        let r: CGFloat = 5 * ui
        let circle = NSBezierPath(ovalIn: CGRect(x: point.x-r, y: point.y-r,
                                                  width: r*2, height: r*2))
        NSColor.white.setFill(); circle.fill()
        NSColor.systemBlue.setStroke(); circle.lineWidth = 2 * ui; circle.stroke()
    }

    /// The corner handles, and with `edges` the smaller ones in the middle of
    /// each edge.
    private func drawCornerHandles(for viewRect: CGRect, edges: Bool = false) {
        let r = viewRect.standardized
        drawResizeHandle(at: CGPoint(x: r.minX, y: r.minY))
        drawResizeHandle(at: CGPoint(x: r.maxX, y: r.minY))
        drawResizeHandle(at: CGPoint(x: r.minX, y: r.maxY))
        drawResizeHandle(at: CGPoint(x: r.maxX, y: r.maxY))
        guard edges else { return }
        for p in [CGPoint(x: r.midX, y: r.minY), CGPoint(x: r.midX, y: r.maxY),
                  CGPoint(x: r.minX, y: r.midY), CGPoint(x: r.maxX, y: r.midY)] {
            let k: CGFloat = 3.5 * ui
            let dot = NSBezierPath(ovalIn: CGRect(x: p.x - k, y: p.y - k, width: k * 2, height: k * 2))
            NSColor.white.setFill(); dot.fill()
            NSColor.systemBlue.setStroke(); dot.lineWidth = 1.5 * ui; dot.stroke()
        }
    }

    // MARK: Rotation

    /// How far a shape, balloon or selection is turned (live while its
    /// rotation handle is dragged); 0 for anything else.
    private func rotation(of id: UUID) -> CGFloat {
        if case .rotating(let rid, _, _, _) = dragState, rid == id, let a = liveRotation { return a }
        return shapes.first(where: { $0.id == id })?.rotation
            ?? balloons.first(where: { $0.id == id })?.rotation
            ?? imageLayers.first(where: { $0.id == id })?.rotation ?? 0
    }

    /// `pt` in the frame of an item drawn in `vr` and turned by `a`, where
    /// the item is upright: what its unturned hit tests need.
    private func unturned(_ pt: CGPoint, _ a: CGFloat, in vr: CGRect) -> CGPoint {
        let r = vr.standardized
        return Rotation.rotate(pt, by: -a, about: CGPoint(x: r.midX, y: r.midY))
    }

    /// The rotation handle: outside the top-right corner (in the item's own,
    /// turned frame).
    private func rotationHandlePoint(for vr: CGRect) -> CGPoint {
        let r = vr.standardized
        return CGPoint(x: r.maxX + 16 * ui, y: r.maxY + 16 * ui)
    }

    /// Draws the rotation handle for an item drawn in `vr` (call while the
    /// item's turn is applied to the context).
    private func drawRotationHandle(for vr: CGRect) {
        let r = vr.standardized, p = rotationHandlePoint(for: r)
        let stem = NSBezierPath()
        stem.move(to: CGPoint(x: r.maxX + 3 * ui, y: r.maxY + 3 * ui))
        stem.line(to: CGPoint(x: p.x - 4 * ui, y: p.y - 4 * ui))
        stem.lineWidth = 1 * ui
        NSColor.systemBlue.withAlphaComponent(0.8).setStroke(); stem.stroke()
        let k = 6 * ui
        let dot = NSBezierPath(ovalIn: CGRect(x: p.x - k, y: p.y - k, width: k * 2, height: k * 2))
        NSColor.white.setFill(); dot.fill()
        NSColor.systemBlue.setStroke(); dot.lineWidth = 1.5 * ui; dot.stroke()
        let config = NSImage.SymbolConfiguration(pointSize: 7 * ui, weight: .bold)
            .applying(NSImage.SymbolConfiguration(paletteColors: [.systemBlue]))
        if let img = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: "Rotate")?
            .withSymbolConfiguration(config) {
            let sz = img.size
            img.draw(in: CGRect(x: p.x - sz.width / 2, y: p.y - sz.height / 2, width: sz.width, height: sz.height))
        }
    }

    /// The selected shape, balloon (not being typed in) or selection whose
    /// rotation handle is under `pt`: its id, view rect and turn.
    private func hitRotationHandle(at pt: CGPoint) -> (id: UUID, rect: CGRect, rotation: CGFloat)? {
        var candidates: [(UUID, CGRect, CGFloat)] = []
        if let id = selectedShapeID, let s = shapes.first(where: { $0.id == id }) {
            candidates.append((id, viewRect(for: s.rect).standardized, s.rotation))
        }
        if let id = selectedBalloonID, editingBalloonID != id, let b = balloons.first(where: { $0.id == id }) {
            candidates.append((id, viewRect(for: b.rect).standardized, b.rotation))
        }
        if let id = selectedImageLayerID, let l = imageLayers.first(where: { $0.id == id }) {
            candidates.append((id, viewRect(for: l.rect).standardized, l.rotation))
        }
        for (id, vr, a) in candidates {
            let h = rotationHandlePoint(for: vr), lp = unturned(pt, a, in: vr)
            if hypot(lp.x - h.x, lp.y - h.y) <= handleRadius { return (id, vr, a) }
        }
        return nil
    }

    /// Where a resize handle sits on a view rect.
    private func handlePoint(_ h: ResizeCorner, of r: CGRect) -> CGPoint {
        switch h {
        case .bottomLeft:  return CGPoint(x: r.minX, y: r.minY)
        case .bottomRight: return CGPoint(x: r.maxX, y: r.minY)
        case .topLeft:     return CGPoint(x: r.minX, y: r.maxY)
        case .topRight:    return CGPoint(x: r.maxX, y: r.maxY)
        case .bottom:      return CGPoint(x: r.midX, y: r.minY)
        case .top:         return CGPoint(x: r.midX, y: r.maxY)
        case .left:        return CGPoint(x: r.minX, y: r.midY)
        case .right:       return CGPoint(x: r.maxX, y: r.midY)
        }
    }

    // MARK: Balloon handles

    /// Where the "+" (drag out a new tail) handle sits: just below the middle
    /// of the bottom edge, clear of the edge's resize handle.
    private func balloonAddTailHandlePoint(body r: CGRect) -> CGPoint {
        CGPoint(x: r.midX, y: r.minY - 18 * ui)
    }

    private func drawBalloonSelection(body r: CGRect, tips: [CGPoint], editing: Bool) {
        let selPath = NSBezierPath(rect: r.insetBy(dx: -4 * ui, dy: -4 * ui))
        selPath.lineWidth = 1.5 * ui
        NSColor.selectedControlColor.withAlphaComponent(0.9).setStroke()
        selPath.setLineDash([5 * ui, 3 * ui], count: 2, phase: 0); selPath.stroke()
        drawCornerHandles(for: r, edges: true)
        // Tail tips (drag to aim; drop back on the balloon to remove).
        for tip in tips where !BalloonGeometry.bodyContains(tip, body: r, shapeType: .rectangle) {
            let c = NSBezierPath(ovalIn: CGRect(x: tip.x - 6 * ui, y: tip.y - 6 * ui,
                                                width: 12 * ui, height: 12 * ui))
            NSColor.white.setFill(); c.fill()
            NSColor.systemOrange.setStroke(); c.lineWidth = 2 * ui; c.stroke()
        }
        // Middle handle: drag it to move the body while the tails keep pointing
        // where they point. Not while typing, when it would sit on the text.
        if !editing {
            drawBalloonMoveHandle(at: CGPoint(x: r.midX, y: r.midY))
            drawRotationHandle(for: r)
        }
        // "+" handle: drag it out to add a tail.
        let p = balloonAddTailHandlePoint(body: r)
        let plus = NSBezierPath(ovalIn: CGRect(x: p.x - 7 * ui, y: p.y - 7 * ui,
                                               width: 14 * ui, height: 14 * ui))
        NSColor.systemGreen.setFill(); plus.fill()
        NSColor.white.setStroke(); plus.lineWidth = 1.5 * ui; plus.stroke()
        let cross = NSBezierPath(), k = 4 * ui
        cross.move(to: CGPoint(x: p.x - k, y: p.y)); cross.line(to: CGPoint(x: p.x + k, y: p.y))
        cross.move(to: CGPoint(x: p.x, y: p.y - k)); cross.line(to: CGPoint(x: p.x, y: p.y + k))
        cross.lineWidth = 2 * ui; cross.lineCapStyle = .round
        NSColor.white.setStroke(); cross.stroke()
    }

    private func drawBalloonMoveHandle(at p: CGPoint) {
        let r = 9 * ui
        let circle = NSBezierPath(ovalIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2))
        NSColor.systemBlue.setFill(); circle.fill()
        NSColor.white.setStroke(); circle.lineWidth = 1.5 * ui; circle.stroke()
        let config = NSImage.SymbolConfiguration(pointSize: 9 * ui, weight: .bold)
            .applying(NSImage.SymbolConfiguration(paletteColors: [.white]))
        if let img = NSImage(systemSymbolName: "arrow.up.and.down.and.arrow.left.and.right",
                             accessibilityDescription: "Move balloon")?.withSymbolConfiguration(config) {
            let s = img.size
            img.draw(in: CGRect(x: p.x - s.width / 2, y: p.y - s.height / 2, width: s.width, height: s.height))
        }
    }

    /// The selected balloon (not being edited), if `pt` is on its middle move handle.
    private func hitBalloonMoveHandle(at pt: CGPoint) -> Balloon? {
        guard let id = selectedBalloonID, editingBalloonID != id,
              let b = balloons.first(where: { $0.id == id }) else { return nil }
        let body = viewRect(for: b.rect).standardized
        return hypot(pt.x - body.midX, pt.y - body.midY) <= max(handleRadius, 9 * ui) ? b : nil
    }

    /// Size of a new balloon's body (view points) for the current font size.
    private var newBalloonSize: CGSize {
        CGSize(width: max(220, currentBalloonFontSize * 9), height: max(100, currentBalloonFontSize * 4))
    }

    /// A tail tip or the "+" handle of the selected balloon under `pt`.
    /// Returns the balloon and the tail index (nil for the "+" handle).
    private func hitBalloonTailHandle(at pt: CGPoint) -> (Balloon, Int?)? {
        guard let id = selectedBalloonID, editingBalloonID != id,
              let b = balloons.first(where: { $0.id == id }) else { return nil }
        let body = viewRect(for: b.rect).standardized
        let lp = unturned(pt, b.rotation, in: body)   // everything in the balloon's frame
        for (i, t) in b.tails.enumerated().reversed() {
            let v = unturned(toView(t), b.rotation, in: body)
            if !BalloonGeometry.bodyContains(v, body: body, shapeType: .rectangle),
               hypot(lp.x - v.x, lp.y - v.y) <= handleRadius { return (b, i) }
        }
        let plus = balloonAddTailHandlePoint(body: body)
        return hypot(lp.x - plus.x, lp.y - plus.y) <= handleRadius ? (b, nil) : nil
    }

    /// True if `pt` is on the balloon's body or one of its tails.
    private func balloonHit(_ b: Balloon, at pt: CGPoint) -> Bool {
        let body = viewRect(for: b.rect).standardized
        let pt = unturned(pt, b.rotation, in: body)   // in the balloon's frame
        if body.contains(pt) { return true }
        for t in b.tails {
            guard let tri = BalloonGeometry.tailTriangle(body: body, shapeType: b.shapeType,
                                                         tip: unturned(toView(t), b.rotation, in: body),
                                                         scale: 1) else { continue }
            let path = NSBezierPath()
            path.move(to: tri[0]); path.line(to: tri[1]); path.line(to: tri[2]); path.close()
            if path.contains(pt) { return true }
        }
        return false
    }

    /// A balloon with the current tool settings (content filled in by the caller).
    private func newBalloonTemplate(rect: CGRect) -> Balloon {
        Balloon(zOrder: 0, rect: rect, shapeType: currentBalloonShapeType, tails: [], text: "",
                fontName: currentBalloonFontName, fontSize: currentBalloonFontSize,
                textColor: currentBalloonTextColor, borderWeight: currentBalloonBorderWeight,
                borderColor: currentBalloonBorderColor, fillColor: currentBalloonFillColor,
                opacity: currentBalloonOpacity)
    }

    /// A spot for a new tail that isn't next to an existing one (view coords),
    /// trying below-left, below-right, above-right, above-left, left, right.
    private func defaultTailTip(body r: CGRect, existing: [CGPoint]) -> CGPoint? {
        let img = imageDisplayRect
        let off = max(30, min(r.height * 0.6, 80))
        let candidates = [
            CGPoint(x: r.minX + r.width * 0.25, y: r.minY - off),
            CGPoint(x: r.maxX - r.width * 0.25, y: r.minY - off),
            CGPoint(x: r.maxX - r.width * 0.25, y: r.maxY + off),
            CGPoint(x: r.minX + r.width * 0.25, y: r.maxY + off),
            CGPoint(x: r.minX - off, y: r.midY),
            CGPoint(x: r.maxX + off, y: r.midY),
        ].map { $0.clamped(to: img) }
        return candidates.first { c in
            !r.insetBy(dx: -8, dy: -8).contains(c)
                && !existing.contains { hypot($0.x - c.x, $0.y - c.y) < 30 }
        }
    }

    private func drawBlurRegion(_ region: BlurRegion, viewRect: CGRect, selected: Bool) {
        if let image = imageProvider?(),
           let baseCG = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            let cgW = CGFloat(baseCG.width), cgH = CGFloat(baseCG.height)
            let pixelRect = CGRect(x: region.rect.origin.x * cgW,
                                   y: region.rect.origin.y * cgH,
                                   width: region.rect.width * cgW,
                                   height: region.rect.height * cgH).standardized
            if pixelRect.width > 1, pixelRect.height > 1,
               let offCtx = CGContext(data: nil, width: Int(cgW), height: Int(cgH),
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
                offCtx.draw(baseCG, in: CGRect(x: 0, y: 0, width: cgW, height: cgH))
                let ciCtx = CIContext(cgContext: offCtx, options: nil)
                if let filtered = blurFilter(ciImage: CIImage(cgImage: baseCG),
                                             pixelRect: pixelRect, style: region.style,
                                             intensity: region.intensity,
                                             imageSize: CGSize(width: cgW, height: cgH)) {
                    ciCtx.draw(filtered, in: pixelRect, from: pixelRect)
                }
                if let resultCG = offCtx.makeImage() {
                    let resultNS = NSImage(cgImage: resultCG,
                                          size: NSSize(width: cgW, height: cgH))
                    resultNS.draw(in: viewRect, from: pixelRect,
                                  operation: .sourceOver, fraction: 1.0)
                    drawBlurRegionBorder(viewRect, selected: selected)
                    if selected { drawCornerHandles(for: viewRect) }
                    return
                }
            }
        }
        drawBlurRegionBorder(viewRect, selected: selected)
        if selected { drawCornerHandles(for: viewRect) }
    }

    private func drawBlurRegionBorder(_ rect: CGRect, selected: Bool, placing: Bool = false) {
        let path = NSBezierPath(rect: rect)
        if placing {
            // Solid, clearly visible border while the user is dragging to place the blur region.
            path.lineWidth = 2 * ui
            NSColor.controlAccentColor.setStroke()
            path.stroke()
        } else {
            path.lineWidth = (selected ? 2 : 1.5) * ui
            (selected ? NSColor.selectedControlColor
                      : NSColor.white.withAlphaComponent(0.6)).setStroke()
            path.setLineDash([6 * ui, 3 * ui], count: 2, phase: 0); path.stroke()
        }
    }

    private func drawHighlightRect(_ rect: CGRect, color: NSColor,
                                    opacity: CGFloat, selected: Bool) {
        color.withAlphaComponent(min(max(opacity, 0.05), 0.85)).setFill()
        NSBezierPath(rect: rect).fill()
        if selected {
            let pad = 4 * ui
            let selPath = NSBezierPath(rect: rect.insetBy(dx: -pad, dy: -pad))
            selPath.lineWidth = 1.5 * ui
            NSColor.selectedControlColor.withAlphaComponent(0.9).setStroke()
            selPath.setLineDash([5 * ui, 3 * ui], count: 2, phase: 0); selPath.stroke()
        }
    }

    private func drawSpotlightRect(_ rect: CGRect, overlayColor: NSColor,
                                    opacity: CGFloat, shapeType: ShapeType, selected: Bool) {
        // Single-spotlight variant — delegates to the multi-spotlight path so that
        // the overlay is always drawn as one combined pass (see drawAllSpotlights).
        // This path is only reached for the live in-progress drag preview, where
        // there is no existing spotlight to combine with.
        let outer = NSBezierPath(rect: imageDisplayRect)
        switch shapeType {
        case .rectangle:        outer.appendRect(rect)
        case .circle:           outer.appendOval(in: rect)
        case .roundedRectangle: outer.appendRoundedRect(rect, xRadius: 10, yRadius: 10)
        }
        outer.windingRule = .evenOdd
        overlayColor.withAlphaComponent(min(max(opacity, 0.05), 0.95)).setFill()
        outer.fill()
        // Border around the spotlight window.
        let border: NSBezierPath
        switch shapeType {
        case .rectangle:        border = NSBezierPath(rect: rect)
        case .circle:           border = NSBezierPath(ovalIn: rect)
        case .roundedRectangle: border = NSBezierPath(roundedRect: rect, xRadius: 10, yRadius: 10)
        }
        if selected {
            border.lineWidth = 1.5 * ui
            NSColor.selectedControlColor.withAlphaComponent(0.9).setStroke()
            border.setLineDash([5 * ui, 3 * ui], count: 2, phase: 0)
            border.stroke()
        } else {
            border.lineWidth = 1
            NSColor.white.withAlphaComponent(0.5).setStroke()
            border.stroke()
        }
    }

    /// Draws all placed spotlights in a single overlay pass so they don't mask each other.
    /// The overlay color/opacity of the first spotlight (by zOrder) is used for the combined layer.
    private func drawAllSpotlights(liveDragRect: CGRect?, liveDragID: UUID?) {
        guard !spotlights.isEmpty else { return }

        // Build the list of (viewRect, spotlight) pairs in zOrder.
        var entries: [(CGRect, Spotlight)] = []
        for s in spotlights.sorted(by: { $0.zOrder < $1.zOrder }) {
            let drawRect: CGRect
            if s.id == liveDragID, let lr = liveDragRect {
                drawRect = lr
            } else {
                let viewOrigin = toView(s.rect.origin)
                let viewSize = CGSize(width: s.rect.width * imageDisplayRect.width,
                                     height: s.rect.height * imageDisplayRect.height)
                drawRect = CGRect(origin: viewOrigin, size: viewSize)
            }
            entries.append((drawRect.standardized, s))
        }

        // One overlay path covering the whole image, with all spotlight holes punched out.
        let overlay = NSBezierPath(rect: imageDisplayRect)
        for (rect, s) in entries {
            switch s.shapeType {
            case .rectangle:        overlay.appendRect(rect)
            case .circle:           overlay.appendOval(in: rect)
            case .roundedRectangle: overlay.appendRoundedRect(rect, xRadius: 10, yRadius: 10)
            }
        }
        overlay.windingRule = .evenOdd
        // Use the first spotlight's color/opacity for the combined overlay.
        let first = entries[0].1
        first.overlayColor.withAlphaComponent(min(max(first.overlayOpacity, 0.05), 0.95)).setFill()
        overlay.fill()

        // Draw borders and selection handles for each spotlight individually.
        for (rect, s) in entries {
            let border: NSBezierPath
            switch s.shapeType {
            case .rectangle:        border = NSBezierPath(rect: rect)
            case .circle:           border = NSBezierPath(ovalIn: rect)
            case .roundedRectangle: border = NSBezierPath(roundedRect: rect, xRadius: 10, yRadius: 10)
            }
            if selectedSpotlightID == s.id {
                border.lineWidth = 1.5 * ui
                NSColor.selectedControlColor.withAlphaComponent(0.9).setStroke()
                border.setLineDash([5 * ui, 3 * ui], count: 2, phase: 0)
                border.stroke()
                drawCornerHandles(for: rect)
            } else {
                border.lineWidth = 1
                NSColor.white.withAlphaComponent(0.5).setStroke()
                border.stroke()
            }
        }
    }

    private func drawImageLayer(_ layer: ImageLayer, viewRect: CGRect, selected: Bool) {
        if let ctx = NSGraphicsContext.current?.cgContext {
            ctx.saveGState()
            ctx.interpolationQuality = .high
            ctx.draw(layer.image, in: viewRect)
            ctx.restoreGState()
        }
        if selected {
            let border = NSBezierPath(rect: viewRect)
            border.lineWidth = 1.5 * ui
            NSColor.selectedControlColor.withAlphaComponent(0.9).setStroke()
            border.setLineDash([5 * ui, 3 * ui], count: 2, phase: 0)
            border.stroke()
            drawCornerHandles(for: viewRect, edges: true)
            drawRotationHandle(for: viewRect)
        }
    }

    /// "Marching ants" style marquee: alternating black/white dashes so it stays
    /// visible on both light and dark screenshots.
    private func drawSelectionMarquee(_ rect: CGRect) {
        guard rect.width > 0, rect.height > 0 else { return }
        let path = NSBezierPath(rect: rect.insetBy(dx: 0.5, dy: 0.5))
        path.lineWidth = 1 * ui
        NSColor.black.setStroke()
        path.setLineDash([4 * ui, 4 * ui], count: 2, phase: 0); path.stroke()
        NSColor.white.setStroke()
        path.setLineDash([4 * ui, 4 * ui], count: 2, phase: 4 * ui); path.stroke()
    }

    private func drawOCRRegion(_ rect: CGRect) {
        // Semi-transparent teal fill to distinguish from other tools.
        NSColor.systemTeal.withAlphaComponent(0.15).setFill()
        NSBezierPath(rect: rect).fill()
        // Dashed teal border.
        let border = NSBezierPath(rect: rect)
        border.lineWidth = 1.5 * ui
        NSColor.systemTeal.withAlphaComponent(0.9).setStroke()
        border.setLineDash([6 * ui, 3 * ui], count: 2, phase: 0)
        border.stroke()
    }

    private func drawStepBadge(_ badge: StepBadge, selected: Bool) {
        let center = toView(badge.center)
        let r = badge.diameter / 2
        let rect = CGRect(x: center.x - r, y: center.y - r,
                          width: badge.diameter, height: badge.diameter)
        let circle = NSBezierPath(ovalIn: rect)
        badge.fillColor.setFill(); circle.fill()

        if selected {
            let selRect = rect.insetBy(dx: -4 * ui, dy: -4 * ui)
            let selCircle = NSBezierPath(ovalIn: selRect)
            selCircle.lineWidth = 1.5 * ui
            NSColor.selectedControlColor.withAlphaComponent(0.9).setStroke()
            selCircle.setLineDash([5 * ui, 3 * ui], count: 2, phase: 0); selCircle.stroke()
        }

        let numStr = "\(badge.number)"
        let fontSize = badge.diameter * 0.45
        let font = NSFont.boldSystemFont(ofSize: fontSize)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: badge.textColor]
        let attrStr = NSAttributedString(string: numStr, attributes: attrs)
        let sz = attrStr.size()
        attrStr.draw(at: CGPoint(x: center.x - sz.width / 2, y: center.y - sz.height / 2))
    }

    // MARK: - Cursor

    override func resetCursorRects() {
        // Base cursor for the active tool — overridden dynamically in mouseMoved.
        let cursor: NSCursor
        switch activeTool {
        case .arrow, .shape, .blur, .highlight, .ocr, .spotlight, .step, .select, .balloon: cursor = .crosshair
        case .fill:  cursor = Self.fillCursor
        case .text:  cursor = .iBeam
        case .none:  cursor = .arrow
        }
        addCursorRect(bounds, cursor: cursor)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach { removeTrackingArea($0) }
        addTrackingArea(NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self, userInfo: nil))
    }

    override func mouseMoved(with event: NSEvent) {
        let loc = convert(event.locationInWindow, from: nil)
        if activeTool == .fill { onFillHover?(loc) }
        updateCursor(at: loc)
    }

    override func mouseExited(with event: NSEvent) {
        if activeTool == .fill { onFillHover?(nil) }
    }

    /// Pressing / releasing ⌘ over the region selection swaps hand ↔ scissors.
    override func flagsChanged(with event: NSEvent) {
        super.flagsChanged(with: event)
        guard case .none = dragState, let win = window else { return }
        let loc = convert(win.mouseLocationOutsideOfEventStream, from: nil)
        if bounds.contains(loc) { updateCursor(at: loc) }
    }

    private func updateCursor(at loc: CGPoint) {
        if activeTool == .fill {
            (fillLensShowing ? Self.noCursor : Self.fillCursor).set()
            return
        }
        if let cursor = resizeCursor(at: loc) {
            cursor.set()
        } else {
            // Restore the tool's default cursor.
            switch activeTool {
            case .arrow, .shape, .blur, .highlight, .ocr, .spotlight, .step, .select, .balloon, .fill: NSCursor.crosshair.set()
            case .text:  NSCursor.iBeam.set()
            case .none:  NSCursor.arrow.set()
            }
        }
    }

    /// Returns the appropriate resize cursor if `pt` is over a corner handle
    /// of any selected rect-based annotation, otherwise nil.
    private func resizeCursor(at pt: CGPoint) -> NSCursor? {
        if hitRotationHandle(at: pt) != nil { return Self.rotateCursor }
        if hitCornerRadiusHandle(at: pt) != nil { return .resizeLeftRight }
        if hitBalloonTailHandle(at: pt) != nil { return .pointingHand }
        if hitBalloonMoveHandle(at: pt) != nil { return .openHand }
        if let id = selectedArrowID, hitArrowTail(at: pt) == id || hitSelectedArrowHead(at: pt) != nil
            || hitSelectedArrowBend(at: pt) != nil {
            return .pointingHand
        }
        // Inside the region selection: it can be dragged to copy it.
        // Inside the region selection: drag to copy it, ⌘-drag to cut it.
        if let sel = selectionRect, normRectToView(sel).standardized.contains(pt) {
            return NSEvent.modifierFlags.contains(.command) ? Self.scissorsCursor : .openHand
        }
        // Collect all rect-based annotations that have a selected state.
        // (rect, whether it has edge handles too, its turn)
        var rects: [(CGRect, Bool, CGFloat)] = []
        if let id = selectedShapeID,
           let s = shapes.first(where: { $0.id == id }) {
            rects.append((viewRect(for: s.rect), true, s.rotation))
        }
        if let id = selectedBlurID,
           let r = blurRegions.first(where: { $0.id == id }) {
            rects.append((viewRect(for: r.rect), false, 0))
        }
        if let id = selectedHighlightID,
           let h = highlights.first(where: { $0.id == id }) {
            rects.append((viewRect(for: h.rect), false, 0))
        }
        if let id = selectedSpotlightID,
           let s = spotlights.first(where: { $0.id == id }) {
            rects.append((viewRect(for: s.rect), false, 0))
        }
        if let id = selectedImageLayerID,
           let l = imageLayers.first(where: { $0.id == id }) {
            rects.append((viewRect(for: l.rect), true, l.rotation))
        }
        if let id = selectedBalloonID, editingBalloonID != id,
           let b = balloons.first(where: { $0.id == id }) {
            rects.append((viewRect(for: b.rect), true, b.rotation))
        }

        for (vr, edges, turn) in rects {
            guard let corner = hitCorner(of: vr, at: unturned(pt, turn, in: vr), edges: edges) else { continue }
            // The direction the handle pulls, turned with the item, picks the
            // closest of the four resize cursors.
            let r = vr.standardized, h = handlePoint(corner, of: r)
            let angle = atan2(h.y - r.midY, h.x - r.midX) + turn
            var deg = (angle * 180 / .pi).truncatingRemainder(dividingBy: 180)
            if deg < 0 { deg += 180 }
            switch deg {
            case ..<22.5, 157.5...: return .resizeLeftRight
            case ..<67.5:           return nesw()
            case ..<112.5:          return .resizeUpDown
            default:                return nwse()
            }
        }

        // Also show a move cursor over an annotation body a press would pick
        // up (with a drawing tool, most are drawn over instead).
        for x in shapes where grabsOnPress(x.id) {
            let vr = viewRect(for: x.rect).standardized
            if vr.contains(unturned(pt, x.rotation, in: vr)) { return .openHand }
        }
        for x in imageLayers where grabsOnPress(x.id) {
            let vr = viewRect(for: x.rect).standardized
            if vr.contains(unturned(pt, x.rotation, in: vr)) { return .openHand }
        }
        let allAnnotations: [(UUID, CGRect)] = blurRegions.map { ($0.id, viewRect(for: $0.rect)) }
            + highlights.map  { ($0.id, viewRect(for: $0.rect)) }
            + spotlights.map  { ($0.id, viewRect(for: $0.rect)) }
        for (id, vr) in allAnnotations where grabsOnPress(id) {
            if vr.standardized.contains(pt) { return .openHand }
        }
        for b in balloons where b.id != editingBalloonID && grabsOnPress(b.id) && balloonHit(b, at: pt) {
            return .openHand
        }
        // Text can be dragged too (except the box currently being edited).
        for t in textAnnotations where t.id != editingID && grabsOnPress(t.id, isText: true)
            && textHitRect(t).contains(pt) {
            return .openHand
        }
        return nil
    }

    /// Fallback: draw a simple diagonal arrow cursor at `angle` radians.
    private func resizeCursorFallback(angle: CGFloat) -> NSCursor {
        // Use the system's built-in resize cursors via private names as a last resort.
        // In practice the named cursor lookup above should always succeed on macOS 10.15+.
        return .arrow
    }

    // macOS doesn't expose diagonal resize cursors publicly. We load them from
    // the system cursor bundle, which has shipped since at least macOS 10.15.
    private func nesw() -> NSCursor {
        // NE-SW diagonal (↗↙) — used for top-right and bottom-left corners.
        if let c = loadSystemCursor("resizenortheastsouthwest") { return c }
        return .resizeLeftRight   // reasonable fallback
    }
    private func nwse() -> NSCursor {
        // NW-SE diagonal (↖↘) — used for top-left and bottom-right corners.
        if let c = loadSystemCursor("resizenorthwestsoutheast") { return c }
        return .resizeLeftRight
    }
    /// Scissors (SF Symbol, black with a white halo so it shows on any image).
    private static let scissorsCursor = haloCursor(symbol: "scissors", description: "Cut")
    /// Over and while dragging a rotation handle.
    private static let rotateCursor = haloCursor(symbol: "arrow.trianglehead.clockwise", fallback: "arrow.clockwise",
                                                 description: "Rotate")

    /// An SF Symbol as a pointer: black with a white halo, so it shows on any image.
    private static func haloCursor(symbol name: String, fallback: String? = nil, description: String) -> NSCursor {
        let size = NSSize(width: 24, height: 24)
        let config = NSImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
        guard let symbol = (NSImage(systemSymbolName: name, accessibilityDescription: description)
                            ?? fallback.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: description) })?
                .withSymbolConfiguration(config) else { return .crosshair }
        func tinted(_ color: NSColor) -> NSImage {
            NSImage(size: symbol.size, flipped: false) { r in
                symbol.draw(in: r); color.set(); r.fill(using: .sourceAtop); return true
            }
        }
        let black = tinted(.black), white = tinted(.white)
        let image = NSImage(size: size, flipped: false) { bounds in
            let s = symbol.size
            let r = CGRect(x: (bounds.width - s.width) / 2, y: (bounds.height - s.height) / 2,
                           width: s.width, height: s.height)
            for dx in [-1, 0, 1] { for dy in [-1, 0, 1] where dx != 0 || dy != 0 {
                white.draw(in: r.offsetBy(dx: CGFloat(dx), dy: CGFloat(dy)))
            } }
            black.draw(in: r)
            return true
        }
        return NSCursor(image: image, hotSpot: NSPoint(x: 12, y: 12))
    }

    private func loadSystemCursor(_ name: String) -> NSCursor? {
        let url = URL(fileURLWithPath:
            "/System/Library/Frameworks/ApplicationServices.framework/Versions/A/" +
            "Frameworks/HIServices.framework/Versions/A/Resources/cursors/\(name)/cursor.pdf")
        guard let img = NSImage(contentsOf: url) else { return nil }
        img.size = NSSize(width: 16, height: 16)
        return NSCursor(image: img, hotSpot: NSPoint(x: 8, y: 8))
    }

    // MARK: - Coordinate helpers
    // All stored coordinates are normalized (0-1) with y=0 at the bottom of the
    // image rect (matching Core Graphics / image pixel convention).
    // View coordinates have y=0 at the top (NSView is not flipped here).

    /// Convert a normalized image-space point to view coordinates.
    func toView(_ norm: CGPoint) -> CGPoint {
        let r = imageDisplayRect
        // norm.y=0 is the bottom of the image; in view coords bottom = r.minY
        return CGPoint(x: r.minX + norm.x * r.width,
                       y: r.minY + norm.y * r.height)
    }

    /// Convert a view-space point to normalized image coordinates.
    func toNorm(_ view: CGPoint) -> CGPoint {
        let r = imageDisplayRect
        guard r.width > 0, r.height > 0 else { return .zero }
        return CGPoint(x: (view.x - r.minX) / r.width,
                       y: (view.y - r.minY) / r.height)
    }

    /// Convert a normalized rect to view coordinates.
    private func normRectToView(_ norm: CGRect) -> CGRect {
        let origin = toView(norm.origin)
        let r = imageDisplayRect
        return CGRect(origin: origin,
                      size: CGSize(width: norm.width * r.width,
                                   height: norm.height * r.height))
    }

    /// Convert a view-space rect to normalized image coordinates.
    private func viewRectToNorm(_ viewRect: CGRect) -> CGRect {
        let r = imageDisplayRect
        guard r.width > 0, r.height > 0 else { return .zero }
        return CGRect(x: (viewRect.minX - r.minX) / r.width,
                      y: (viewRect.minY - r.minY) / r.height,
                      width: viewRect.width  / r.width,
                      height: viewRect.height / r.height)
    }

    // MARK: - Hit testing

    /// Grab distance for handles, kept constant on screen at any zoom.
    private var handleRadius: CGFloat { 8 * ui }

    /// Converts on-screen points to this view's points. The overlay is drawn
    /// inside the zoomed scroll view, so handles and selection outlines are
    /// sized by this to stay the same on screen at every zoom level.
    var ui: CGFloat {
        let m = enclosingScrollView?.magnification ?? 1
        return m > 0 ? 1 / m : 1
    }

    /// Returns the arrow whose tail handle is within handleRadius of `pt`, or nil.
    /// Checks in descending z-order so the topmost arrow wins.
    private func hitArrowTail(at pt: CGPoint) -> UUID? {
        for arrow in arrows.sorted(by: { $0.zOrder > $1.zOrder }) {
            let tail = toView(arrow.start)
            if hypot(pt.x - tail.x, pt.y - tail.y) <= handleRadius { return arrow.id }
        }
        return nil
    }

    /// The selected arrow, if `pt` is on its tip handle.
    private func hitSelectedArrowHead(at pt: CGPoint) -> Arrow? {
        guard let id = selectedArrowID, let a = arrows.first(where: { $0.id == id }) else { return nil }
        let tip = toView(a.end)
        return hypot(pt.x - tip.x, pt.y - tip.y) <= handleRadius ? a : nil
    }

    /// The selected arrow, if `pt` is on its middle (bend) handle.
    private func hitSelectedArrowBend(at pt: CGPoint) -> Arrow? {
        guard let id = selectedArrowID, let a = arrows.first(where: { $0.id == id }) else { return nil }
        let m = ArrowGeometry.middle(start: toView(a.start), end: toView(a.end), bend: a.bend.map(toView))
        return hypot(pt.x - m.x, pt.y - m.y) <= handleRadius ? a : nil
    }

    /// Whether `pt` is on (or within a few points of) the arrow's line.
    private func arrowLineHit(_ a: Arrow, at pt: CGPoint) -> Bool {
        ArrowGeometry.distance(from: pt, start: toView(a.start), end: toView(a.end),
                               bend: a.bend.map(toView)) <= max(a.weight / 2 + 4, 8)
    }

    /// Returns the arrow whose body is within a few points of `pt`, or nil.
    /// Checks in descending z-order so the topmost arrow wins.
    private func hitArrowBody(at pt: CGPoint) -> UUID? {
        arrows.sorted(by: { $0.zOrder > $1.zOrder }).first { arrowLineHit($0, at: pt) }?.id
    }

    /// Returns the corner being hit for a view-space rect, or nil. With
    /// `edges`, the handles in the middle of the edges count too (corners win
    /// where they're close, on a small rect).
    private func hitCorner(of viewRect: CGRect, at pt: CGPoint, edges: Bool = false) -> ResizeCorner? {
        let r = viewRect.standardized
        func near(_ h: ResizeCorner, _ radius: CGFloat) -> Bool {
            let p = handlePoint(h, of: r)
            return hypot(pt.x - p.x, pt.y - p.y) <= radius
        }
        if let c = [ResizeCorner.bottomLeft, .bottomRight, .topLeft, .topRight].first(where: { near($0, handleRadius) }) {
            return c
        }
        guard edges else { return nil }
        return [ResizeCorner.bottom, .top, .left, .right].first { near($0, handleRadius * 0.8) }
    }

    private func viewRect(for normRect: CGRect) -> CGRect {
        normRectToView(normRect)
    }

    // MARK: - Universal hit-test

    /// Whether pressing on an annotation's body picks it up. The Selection
    /// tool (or no tool) picks up anything. A drawing tool draws over
    /// annotations, so you can point a balloon or arrow at them, put a step on
    /// them and so on; only the selected one can still be moved (to adjust
    /// what you just drew), and the Text tool still picks up text to edit it.
    /// The selected item's handles always work.
    static func grabsOnPress(tool: AnnotationTool, isText: Bool, isSelected: Bool) -> Bool {
        switch tool {
        case .select, .none: return true
        case .text:          return isText || isSelected
        default:             return isSelected
        }
    }

    private func grabsOnPress(_ id: UUID, isText: Bool = false) -> Bool {
        Self.grabsOnPress(tool: activeTool, isText: isText,
                          isSelected: selectedAnnotationIDs.contains(id)
                              || id == editingID || id == editingBalloonID)
    }

    /// Checks all annotation types for a hit at `loc`. If found, selects the
    /// annotation, sets up the appropriate drag state, and returns true.
    /// Returns false if nothing was hit (caller should proceed with tool logic).
    @discardableResult
    private func hitTestAndStartDrag(at loc: CGPoint, clickCount: Int = 1) -> Bool {
        // Arrow tail handle (only when an arrow is already selected).
        if let selID = selectedArrowID, hitArrowTail(at: loc) == selID,
           let arrow = arrows.first(where: { $0.id == selID }) {
            dragState = .movingArrowTail(id: selID, origStart: arrow.start)
            liveDragArrowStart = arrow.start
            liveDragArrowEnd   = arrow.end
            dragAnchor = loc
            return true
        }
        // Arrow tip handle (only when an arrow is already selected).
        if let arrow = hitSelectedArrowHead(at: loc) {
            dragState = .movingArrowHead(id: arrow.id)
            liveDragArrowStart = arrow.start
            liveDragArrowEnd   = arrow.end
            dragAnchor = loc
            return true
        }
        // Arrow middle handle: bends the line (only on a selected arrow).
        if let arrow = hitSelectedArrowBend(at: loc) {
            dragState = .bendingArrow(id: arrow.id)
            liveDragArrowBend = arrow.bend ?? toNorm(ArrowGeometry.middle(
                start: toView(arrow.start), end: toView(arrow.end), bend: nil))
            dragAnchor = loc
            return true
        }

        // Balloon tail tip / "+" handle (only on a selected balloon).
        if let (b, index) = hitBalloonTailHandle(at: loc) {
            dragState = .draggingBalloonTail(id: b.id, index: index)
            liveTailTip = loc
            needsDisplay = true
            return true
        }
        // Balloon middle handle: moves the body only. A double-click there
        // still edits the text.
        if clickCount < 2, let b = hitBalloonMoveHandle(at: loc) {
            dragState = .movingBalloonBody(id: b.id, origRect: b.rect)
            liveDragRect = viewRect(for: b.rect); dragAnchor = loc
            NSCursor.closedHand.set()
            needsDisplay = true
            return true
        }

        // Rotation handle (on a selected shape, balloon or selection).
        if let h = hitRotationHandle(at: loc) {
            let c = CGPoint(x: h.rect.midX, y: h.rect.midY)
            dragState = .rotating(id: h.id, center: c, startAngle: atan2(loc.y - c.y, loc.x - c.x),
                                  origRotation: h.rotation)
            liveRotation = h.rotation
            Self.rotateCursor.set()
            needsDisplay = true
            return true
        }

        // Corner-radius diamond (only on a selected rounded rectangle).
        if let shape = hitCornerRadiusHandle(at: loc) {
            dragState = .adjustingCornerRadius(id: shape.id)
            liveCornerRadius = shape.cornerRadius
            needsDisplay = true
            return true
        }

        // Build a unified list of all annotations sorted by descending z-order
        // so the topmost-drawn annotation wins the hit-test.
        enum AnyAnnotation {
            case arrow(Arrow), text(TextAnnotation), shape(Shape)
            case blur(BlurRegion), highlight(Highlight), spotlight(Spotlight), step(StepBadge)
            case image(ImageLayer), balloon(Balloon)
            var id: UUID {
                switch self {
                case .arrow(let a):     return a.id
                case .text(let t):      return t.id
                case .shape(let s):     return s.id
                case .blur(let b):      return b.id
                case .highlight(let h): return h.id
                case .spotlight(let s): return s.id
                case .step(let s):      return s.id
                case .image(let l):     return l.id
                case .balloon(let b):   return b.id
                }
            }
            var zOrder: Int {
                switch self {
                case .arrow(let a):     return a.zOrder
                case .text(let t):      return t.zOrder
                case .shape(let s):     return s.zOrder
                case .blur(let b):      return b.zOrder
                case .highlight(let h): return h.zOrder
                case .spotlight(let s): return s.zOrder
                case .step(let s):      return s.zOrder
                case .image(let l):     return l.zOrder
                case .balloon(let b):   return b.zOrder
                }
            }
        }
        var all: [AnyAnnotation] = []
        arrows.forEach          { all.append(.arrow($0)) }
        textAnnotations.forEach { all.append(.text($0)) }
        shapes.forEach          { all.append(.shape($0)) }
        blurRegions.forEach     { all.append(.blur($0)) }
        highlights.forEach      { all.append(.highlight($0)) }
        spotlights.forEach      { all.append(.spotlight($0)) }
        stepBadges.forEach      { all.append(.step($0)) }
        imageLayers.forEach     { all.append(.image($0)) }
        balloons.forEach        { all.append(.balloon($0)) }
        all.sort { $0.zOrder > $1.zOrder }

        for item in all {
            var isText = false
            if case .text = item { isText = true }
            guard grabsOnPress(item.id, isText: isText) else { continue }
            switch item {
            case .arrow(let arrow):
                if arrowLineHit(arrow, at: loc) {
                    clearAllSelections()
                    selectedArrowID = arrow.id
                    dragState = .movingArrowWhole(id: arrow.id, origStart: arrow.start,
                                                  origEnd: arrow.end, lastLoc: loc)
                    liveDragArrowStart = arrow.start
                    liveDragArrowEnd   = arrow.end
                    dragAnchor = loc; needsDisplay = true
                    notifySelection(.arrow)
                    return true
                }

            case .text(let ann):
                // Skip the box being edited (its text view handles its own clicks)
                // but keep hit-testing everything else.
                if editingID == ann.id { continue }
                if textHitRect(ann).contains(loc) {
                    clearAllSelections()
                    if clickCount >= 2 {
                        selectedTextID = ann.id; beginEditing(ann)
                    } else {
                        selectedTextID = ann.id
                        dragState = .movingText(id: ann.id, origPos: ann.position, lastLoc: loc)
                        dragAnchor = loc; needsDisplay = true
                    }
                    notifySelection(.text)
                    return true
                }

            case .shape(let shape):
                let vr = viewRect(for: shape.rect)
                let lp = unturned(loc, shape.rotation, in: vr)
                if let corner = hitCorner(of: vr, at: lp, edges: selectedShapeID == shape.id) {
                    clearAllSelections()
                    selectedShapeID = shape.id
                    dragState = .resizingShape(id: shape.id, corner: corner,
                                               originalRect: shape.rect)
                    liveDragRect = vr; needsDisplay = true
                    notifySelection(.shape)
                    return true
                }
                if vr.standardized.contains(lp) {
                    clearAllSelections()
                    selectedShapeID = shape.id
                    dragState = .movingShapeWhole(id: shape.id, origRect: shape.rect, lastLoc: loc)
                    liveDragRect = vr; dragAnchor = loc; needsDisplay = true
                    notifySelection(.shape)
                    return true
                }

            case .blur(let region):
                let vr = viewRect(for: region.rect)
                if let corner = hitCorner(of: vr, at: loc) {
                    clearAllSelections()
                    selectedBlurID = region.id
                    dragState = .resizingBlur(id: region.id, corner: corner,
                                              originalRect: region.rect)
                    liveDragRect = vr; needsDisplay = true
                    notifySelection(.blur)
                    return true
                }
                if vr.standardized.contains(loc) {
                    clearAllSelections()
                    selectedBlurID = region.id
                    dragState = .movingBlurWhole(id: region.id, origRect: region.rect, lastLoc: loc)
                    liveDragRect = vr; dragAnchor = loc; needsDisplay = true
                    notifySelection(.blur)
                    return true
                }

            case .highlight(let h):
                let vr = viewRect(for: h.rect)
                if let corner = hitCorner(of: vr, at: loc) {
                    clearAllSelections()
                    selectedHighlightID = h.id
                    dragState = .resizingHighlight(id: h.id, corner: corner,
                                                   originalRect: h.rect)
                    liveDragRect = vr; needsDisplay = true
                    notifySelection(.highlight)
                    return true
                }
                if vr.standardized.contains(loc) {
                    clearAllSelections()
                    selectedHighlightID = h.id
                    dragState = .movingHighlightWhole(id: h.id, origRect: h.rect, lastLoc: loc)
                    liveDragRect = vr; dragAnchor = loc; needsDisplay = true
                    notifySelection(.highlight)
                    return true
                }

            case .spotlight(let s):
                let vr = viewRect(for: s.rect)
                if let corner = hitCorner(of: vr, at: loc) {
                    clearAllSelections()
                    selectedSpotlightID = s.id
                    dragState = .resizingSpotlight(id: s.id, corner: corner,
                                                   originalRect: s.rect)
                    liveDragRect = vr; needsDisplay = true
                    notifySelection(.spotlight)
                    return true
                }
                if vr.standardized.contains(loc) {
                    clearAllSelections()
                    selectedSpotlightID = s.id
                    dragState = .movingSpotlightWhole(id: s.id, origRect: s.rect, lastLoc: loc)
                    liveDragRect = vr; dragAnchor = loc; needsDisplay = true
                    notifySelection(.spotlight)
                    return true
                }

            case .step(let badge):
                let center = toView(badge.center)
                if hypot(loc.x - center.x, loc.y - center.y) <= badge.diameter / 2 + 4 {
                    clearAllSelections()
                    selectedStepID = badge.id
                    dragState = .movingStep(id: badge.id, origCenter: badge.center,
                                            currentCenter: badge.center)
                    dragAnchor = loc; needsDisplay = true
                    notifySelection(.step)
                    return true
                }

            case .image(let layer):
                let vr = viewRect(for: layer.rect)
                let lp = unturned(loc, layer.rotation, in: vr)
                if let corner = hitCorner(of: vr, at: lp, edges: selectedImageLayerID == layer.id) {
                    clearAllSelections()
                    selectedImageLayerID = layer.id
                    dragState = .resizingImageLayer(id: layer.id, corner: corner,
                                                    originalRect: layer.rect)
                    liveDragRect = vr; needsDisplay = true
                    notifySelection(.select)
                    return true
                }
                if vr.standardized.contains(lp) {
                    clearAllSelections()
                    selectedImageLayerID = layer.id
                    dragState = .movingImageLayerWhole(id: layer.id, origRect: layer.rect, lastLoc: loc)
                    liveDragRect = vr; dragAnchor = loc; needsDisplay = true
                    notifySelection(.select)
                    return true
                }

            case .balloon(let b):
                let vr = viewRect(for: b.rect)
                let corner = editingBalloonID == b.id ? nil
                    : hitCorner(of: vr, at: unturned(loc, b.rotation, in: vr), edges: selectedBalloonID == b.id)
                guard corner != nil || balloonHit(b, at: loc) else { continue }
                if editingBalloonID != nil { finalizeEditing() }
                clearAllSelections()
                selectedBalloonID = b.id
                if let corner {
                    dragState = .resizingBalloon(id: b.id, corner: corner, originalRect: b.rect)
                    liveDragRect = vr
                } else if clickCount >= 2 {
                    beginEditingBalloon(b)
                } else {
                    dragState = .movingBalloonWhole(id: b.id, origRect: b.rect)
                    liveDragRect = vr; dragAnchor = loc
                }
                needsDisplay = true
                notifySelection(.balloon)
                return true
            }
        }
        return false
    }

    /// Clears all selection IDs. Safe to call before setting a new selection.
    private func clearAllSelections() {
        selectedArrowID     = nil
        selectedTextID      = nil
        selectedShapeID     = nil
        selectedBlurID      = nil
        selectedHighlightID = nil
        selectedSpotlightID = nil
        selectedStepID      = nil
        selectedImageLayerID = nil
        selectedBalloonID   = nil
        selectionRect       = nil
        extraSelectedIDs.removeAll()
    }

    /// Call after setting a new selection to notify the window controller.
    /// `tool` is the selected item's tool (`.select` for image layers or for
    /// "nothing selected" in the Selection tool). The controller keeps the
    /// Selection tool active but shows that tool's properties.
    private func notifySelection(_ tool: AnnotationTool) {
        onSelectionChanged?(tool)
    }

    // MARK: - Multi-selection

    /// Every selected annotation / layer: the primary selection plus any
    /// ⇧/⌘-clicked extras.
    var selectedAnnotationIDs: Set<UUID> {
        var ids = extraSelectedIDs
        if let id = selectedAnnotationID() { ids.insert(id) }
        return ids
    }

    /// Topmost annotation or layer under `loc`, by z-order.
    private func hitAnnotation(at loc: CGPoint) -> UUID? {
        var best: (z: Int, id: UUID)?
        func consider(_ z: Int, _ id: UUID, _ hit: Bool) {
            if hit, best == nil || z > best!.z { best = (z, id) }
        }
        for a in arrows { consider(a.zOrder, a.id, arrowLineHit(a, at: loc)) }
        for t in textAnnotations where t.id != editingID {
            consider(t.zOrder, t.id, textHitRect(t).contains(loc))
        }
        for x in shapes {
            let vr = viewRect(for: x.rect).standardized
            consider(x.zOrder, x.id, vr.contains(unturned(loc, x.rotation, in: vr)))
        }
        for x in blurRegions { consider(x.zOrder, x.id, viewRect(for: x.rect).standardized.contains(loc)) }
        for x in highlights  { consider(x.zOrder, x.id, viewRect(for: x.rect).standardized.contains(loc)) }
        for x in spotlights  { consider(x.zOrder, x.id, viewRect(for: x.rect).standardized.contains(loc)) }
        for x in imageLayers {
            let vr = viewRect(for: x.rect).standardized
            consider(x.zOrder, x.id, vr.contains(unturned(loc, x.rotation, in: vr)))
        }
        for b in stepBadges {
            let c = toView(b.center)
            consider(b.zOrder, b.id, hypot(loc.x - c.x, loc.y - c.y) <= b.diameter / 2 + 4)
        }
        for b in balloons { consider(b.zOrder, b.id, balloonHit(b, at: loc)) }
        return best?.id
    }

    private func textHitRect(_ ann: TextAnnotation) -> CGRect {
        let pt = toView(ann.position)
        let font = NSFont(name: ann.fontName, size: ann.fontSize)
                   ?? NSFont.boldSystemFont(ofSize: ann.fontSize)
        let size: CGSize = ann.content.isEmpty
            ? CGSize(width: max(80, ann.fontSize*4), height: ann.fontSize*1.4)
            : makeTextAttrStr(ann.content, font: font, fontColor: ann.fontColor,
                              outlineColor: ann.outlineColor,
                              outlineWeight: ann.outlineWeight, strokeOnly: false).size()
        // draw(at:) puts the text's bounding box (descenders included) at `pt`
        // and above, so the rect starts there, with a little slack for easier
        // clicking.
        return CGRect(x: pt.x-4, y: pt.y-3, width: size.width+8, height: size.height+6)
    }

    /// View-space bounding box of any annotation / layer, for selection outlines.
    private func viewBounds(of id: UUID) -> CGRect? {
        if let a = arrows.first(where: { $0.id == id }) {
            let pad = a.weight + 4
            return ArrowGeometry.bounds(start: toView(a.start), end: toView(a.end), bend: a.bend.map(toView))
                .insetBy(dx: -pad, dy: -pad)
        }
        if let t = textAnnotations.first(where: { $0.id == id }) { return textHitRect(t) }
        if let b = balloons.first(where: { $0.id == id }) {
            return BalloonGeometry.bounds(body: Rotation.bounds(of: viewRect(for: b.rect).standardized,
                                                                rotatedBy: b.rotation),
                                          tips: b.tails.map { toView($0) })
                .insetBy(dx: -4, dy: -4)
        }
        if let b = stepBadges.first(where: { $0.id == id }) {
            let c = toView(b.center), r = b.diameter / 2 + 4
            return CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)
        }
        if let x = shapes.first(where: { $0.id == id }) {
            return Rotation.bounds(of: viewRect(for: x.rect).standardized, rotatedBy: x.rotation)
        }
        if let x = imageLayers.first(where: { $0.id == id }) {
            return Rotation.bounds(of: viewRect(for: x.rect).standardized, rotatedBy: x.rotation)
        }
        let rect = blurRegions.first(where: { $0.id == id })?.rect
            ?? highlights.first(where: { $0.id == id })?.rect
            ?? spotlights.first(where: { $0.id == id })?.rect
        return rect.map { viewRect(for: $0).standardized }
    }

    /// Makes `id` the primary selection, setting whichever typed ID applies.
    private func setPrimarySelection(_ id: UUID) {
        if arrows.contains(where: { $0.id == id })               { selectedArrowID = id }
        else if textAnnotations.contains(where: { $0.id == id }) { selectedTextID = id }
        else if shapes.contains(where: { $0.id == id })          { selectedShapeID = id }
        else if blurRegions.contains(where: { $0.id == id })     { selectedBlurID = id }
        else if highlights.contains(where: { $0.id == id })      { selectedHighlightID = id }
        else if spotlights.contains(where: { $0.id == id })      { selectedSpotlightID = id }
        else if stepBadges.contains(where: { $0.id == id })      { selectedStepID = id }
        else if imageLayers.contains(where: { $0.id == id })     { selectedImageLayerID = id }
        else if balloons.contains(where: { $0.id == id })        { selectedBalloonID = id }
    }

    private func clearPrimarySelection() {
        selectedArrowID = nil; selectedTextID = nil; selectedShapeID = nil
        selectedBlurID = nil; selectedHighlightID = nil; selectedSpotlightID = nil
        selectedStepID = nil; selectedImageLayerID = nil; selectedBalloonID = nil
    }

    /// ⇧/⌘-click: add `id` to the selection, or remove it if already selected.
    private func toggleInSelection(_ id: UUID) {
        selectionRect = nil
        if extraSelectedIDs.remove(id) != nil {
            // was an extra — removed
        } else if selectedAnnotationID() == id {
            clearPrimarySelection()
            if let next = extraSelectedIDs.first {
                extraSelectedIDs.remove(next)
                setPrimarySelection(next)
            }
        } else if selectedAnnotationID() == nil {
            setPrimarySelection(id)
        } else {
            extraSelectedIDs.insert(id)
        }
        needsDisplay = true
    }

    // MARK: - Mouse down

    override func mouseDown(with event: NSEvent) {
        let loc = convert(event.locationInWindow, from: nil)
        let imgRect = imageDisplayRect
        let mods = event.modifierFlags

        // ── Fill: a click fills the picture under it, even where an annotation
        //    lies over it (only the picture is filled). ───────────────────────────
        if activeTool == .fill {
            if imgRect.contains(loc) { onFill?(toNorm(loc)) }
            return
        }

        // ── ⌘-press inside the region selection: dragging cuts it out (see below).
        //    Checked before ⌘-click multi-selection, which would otherwise win. ──
        if editingID == nil, editingBalloonID == nil, mods.contains(.command), let sel = selectionRect,
           normRectToView(sel).standardized.contains(loc) {
            dragState = .liftingSelection(rect: sel, start: loc, image: nil, cut: true)
            Self.scissorsCursor.set()
            return
        }

        // ── ⇧/⌘-click on an annotation toggles it in the multi-selection. ────────
        if editingID == nil, mods.contains(.shift) || mods.contains(.command),
           let id = hitAnnotation(at: loc) {
            toggleInSelection(id)
            return
        }

        // ── Selection tool + ⌥: always start a region marquee, even on top of
        //    an annotation. ────────────────────────────────────────────────────────
        if activeTool == .select, mods.contains(.option), imgRect.contains(loc) {
            if editingID != nil { finalizeEditing() }
            clearAllSelections()
            notifySelection(.select)
            dragState = .newSelection(start: loc, current: loc)
            needsDisplay = true
            return
        }

        // ── Press inside the region selection: dragging lifts a copy of it. The
        //    pixels are only taken on the first real movement, so a plain click
        //    leaves the selection as it is. ──────────────────────────────────────
        if editingID == nil, let sel = selectionRect,
           normRectToView(sel).standardized.contains(loc) {
            dragState = .liftingSelection(rect: sel, start: loc, image: nil, cut: false)
            return
        }

        // ── Universal hit-test: clicking any existing annotation always wins,
        //    regardless of which tool is active. ─────────────────────────────────
        if hitTestAndStartDrag(at: loc, clickCount: event.clickCount) { return }

        // Remember what this click is dismissing before clearing it: with the
        // Text tool, the first click away only ends editing / deselects.
        let wasEditing   = editingID != nil || editingBalloonID != nil
        let hadSelection = selectedAnnotationID() != nil || !extraSelectedIDs.isEmpty

        // If we were editing text and clicked somewhere that didn't hit the text
        // view, finalize the edit before proceeding.
        if wasEditing { finalizeEditing() }

        // Clicking empty space clears all selections.
        clearAllSelections()
        // Reset the toolbar / sidebar if no drawing tool is active.
        if activeTool == .none || activeTool == .select { notifySelection(activeTool) }

        switch activeTool {

        // ── Arrow ────────────────────────────────────────────────────────────────
        case .arrow:
            // No existing annotation was hit — start a new arrow.
            if imgRect.contains(loc) {
                selectedArrowID = nil
                dragState = .newArrow(start: loc, current: loc)
                needsDisplay = true
            }

        // ── Text ─────────────────────────────────────────────────────────────────
        case .text:
            // Missed all annotations (hitTestAndStartDrag returned false).
            if wasEditing || hadSelection {
                // This click just finished editing / deselected (done above).
            } else if imgRect.contains(loc) {
                let norm = toNorm(loc)
                let newAnn = TextAnnotation(
                    id: UUID(), zOrder: document?.nextZOrder() ?? 0,
                    position: norm, content: "",
                    fontName: currentFontName, fontSize: currentFontSize,
                    fontColor: currentFontColor, outlineColor: currentOutlineColor,
                    outlineWeight: currentOutlineWeight)
                document?.addTextAnnotation(newAnn)
                selectedTextID = newAnn.id
                beginEditing(newAnn)
            }

        // ── Shape ────────────────────────────────────────────────────────────────
        case .shape:
            // No existing annotation hit — start a new shape.
            if imgRect.contains(loc) {
                selectedShapeID = nil
                dragState = .newShape(start: loc, current: loc)
                needsDisplay = true
            }

        // ── Blur ─────────────────────────────────────────────────────────────────
        case .blur:
            // No existing annotation hit — start a new blur region.
            if imgRect.contains(loc) {
                selectedBlurID = nil
                dragState = .newBlur(start: loc, current: loc)
                needsDisplay = true
            }

        // ── Highlight ────────────────────────────────────────────────────────────
        case .highlight:
            // No existing annotation hit — start a new highlight.
            if imgRect.contains(loc) {
                selectedHighlightID = nil
                dragState = .newHighlight(start: loc, current: loc)
                needsDisplay = true
            }

        // ── OCR ──────────────────────────────────────────────────────────────────
        case .ocr:
            if imgRect.contains(loc) {
                dragState = .newOCR(start: loc, current: loc)
                needsDisplay = true
            }

        // ── Spotlight ─────────────────────────────────────────────────────────────
        case .spotlight:
            if imgRect.contains(loc) {
                selectedSpotlightID = nil
                dragState = .newSpotlight(start: loc, current: loc)
                needsDisplay = true
            }

        // ── Step ──────────────────────────────────────────────────────────────────
        case .step:
            if imgRect.contains(loc) {
                selectedStepID = nil
                dragState = .newStep(position: loc)
                needsDisplay = true
            }

        // ── Balloon ───────────────────────────────────────────────────────────────
        case .balloon:
            // Like Text: the first click away only ends editing / deselects.
            if wasEditing || hadSelection {
                // done above
            } else if imgRect.contains(loc) {
                dragState = .newBalloon(start: loc, current: loc)
                needsDisplay = true
            }

        // ── Select (region marquee) ───────────────────────────────────────────────
        case .select:
            if imgRect.contains(loc) {
                dragState = .newSelection(start: loc, current: loc)
                needsDisplay = true
            }

        case .fill, .none:   // fill is handled at the top
            break
        }
    }

    // MARK: - Mouse dragged

    override func mouseDragged(with event: NSEvent) {
        let loc = convert(event.locationInWindow, from: nil)
        let imgRect = imageDisplayRect
        // Clamp to image bounds so annotations can't be dragged outside.
        let clamped = loc.clamped(to: imgRect)
        let shiftDown = event.modifierFlags.contains(.shift)

        switch dragState {

        case .newArrow(let start, _):
            var end = clamped
            if shiftDown {
                let dx = end.x - start.x, dy = end.y - start.y
                if abs(dx) > abs(dy) { end.y = start.y } else { end.x = start.x }
            }
            dragState = .newArrow(start: start, current: end)

        case .movingArrowWhole(let id, let origStart, let origEnd, let lastLoc):
            let r = imageDisplayRect
            guard r.width > 0, r.height > 0 else { break }
            _ = lastLoc
            let totalDX = (loc.x - dragAnchor.x) / r.width
            let totalDY = (loc.y - dragAnchor.y) / r.height
            liveDragArrowStart = CGPoint(x: origStart.x + totalDX, y: origStart.y + totalDY)
            liveDragArrowEnd   = CGPoint(x: origEnd.x   + totalDX, y: origEnd.y   + totalDY)
            dragState = .movingArrowWhole(id: id, origStart: origStart,
                                          origEnd: origEnd, lastLoc: loc)

        case .movingArrowTail:
            // ⇧ keeps the arrow horizontal / vertical, as when drawing one.
            var p = clamped
            if shiftDown, let e = liveDragArrowEnd.map(toView) {
                if abs(p.x - e.x) > abs(p.y - e.y) { p.y = e.y } else { p.x = e.x }
            }
            liveDragArrowStart = toNorm(p)

        case .movingArrowHead:
            var p = clamped
            if shiftDown, let s = liveDragArrowStart.map(toView) {
                if abs(p.x - s.x) > abs(p.y - s.y) { p.y = s.y } else { p.x = s.x }
            }
            liveDragArrowEnd = toNorm(p)

        case .bendingArrow:
            liveDragArrowBend = toNorm(clamped)

        case .movingText(let id, let origPos, let lastLoc):
            let r = imageDisplayRect
            guard r.width > 0, r.height > 0 else { break }
            _ = lastLoc
            let totalDX = (loc.x - dragAnchor.x) / r.width
            let totalDY = (loc.y - dragAnchor.y) / r.height
            // Update position live for visual feedback without registering undo each tick.
            // The document commit (with undo) happens at mouseUp.
            liveDragTextPos = CGPoint(x: origPos.x + totalDX, y: origPos.y + totalDY)
            dragState = .movingText(id: id, origPos: origPos, lastLoc: loc)

        case .newShape(let start, _):
            var end = clamped
            if shiftDown {
                let side = min(abs(end.x - start.x), abs(end.y - start.y))
                end.x = start.x + (end.x >= start.x ? side : -side)
                end.y = start.y + (end.y >= start.y ? side : -side)
            }
            dragState = .newShape(start: start, current: end)

        case .movingShapeWhole(let id, let origRect, let lastLoc):
            let r = imageDisplayRect
            guard r.width > 0, r.height > 0 else { break }
            // Accumulate total offset from the drag-start position stored in origRect,
            // using the anchor point captured at mouseDown (lastLoc holds drag-start).
            _ = lastLoc
            let totalDX = (loc.x - dragAnchor.x) / r.width
            let totalDY = (loc.y - dragAnchor.y) / r.height
            let newRect = CGRect(x: origRect.minX + totalDX, y: origRect.minY + totalDY,
                                 width: origRect.width, height: origRect.height)
            liveDragRect = viewRect(for: newRect)
            dragState = .movingShapeWhole(id: id, origRect: origRect, lastLoc: loc)

        case .resizingShape(let id, let corner, let originalRect):
            liveDragRect = Rotation.resized(viewRect(for: originalRect), rotation: rotation(of: id),
                                            pointer: clamped) { p in
                resizedViewRect(originalRect: originalRect, corner: corner, currentLoc: p, shift: shiftDown)
            }

        case .adjustingCornerRadius(let id):
            // The radius is the diamond's distance from the right edge.
            if let s = shapes.first(where: { $0.id == id }) {
                let vr = viewRect(for: s.rect).standardized
                liveCornerRadius = clampedCornerRadius(vr.maxX - unturned(loc, s.rotation, in: vr).x, for: vr)
            }

        case .newBlur(let start, _):
            var end = clamped
            if shiftDown {
                let side = min(abs(end.x - start.x), abs(end.y - start.y))
                end.x = start.x + (end.x >= start.x ? side : -side)
                end.y = start.y + (end.y >= start.y ? side : -side)
            }
            dragState = .newBlur(start: start, current: end)

        case .movingBlurWhole(let id, let origRect, let lastLoc):
            let r = imageDisplayRect
            guard r.width > 0, r.height > 0 else { break }
            _ = lastLoc
            let totalDX = (loc.x - dragAnchor.x) / r.width
            let totalDY = (loc.y - dragAnchor.y) / r.height
            let newRect = CGRect(x: origRect.minX + totalDX, y: origRect.minY + totalDY,
                                 width: origRect.width, height: origRect.height)
            liveDragRect = viewRect(for: newRect)
            dragState = .movingBlurWhole(id: id, origRect: origRect, lastLoc: loc)

        case .resizingBlur(let id, let corner, let originalRect):
            liveDragRect = resizedViewRect(originalRect: originalRect, corner: corner,
                                           currentLoc: clamped, shift: shiftDown)

        case .newHighlight(let start, _):
            var end = clamped
            if shiftDown {
                let side = min(abs(end.x - start.x), abs(end.y - start.y))
                end.x = start.x + (end.x >= start.x ? side : -side)
                end.y = start.y + (end.y >= start.y ? side : -side)
            }
            dragState = .newHighlight(start: start, current: end)

        case .movingHighlightWhole(let id, let origRect, let lastLoc):
            let r = imageDisplayRect
            guard r.width > 0, r.height > 0 else { break }
            _ = lastLoc
            let totalDX = (loc.x - dragAnchor.x) / r.width
            let totalDY = (loc.y - dragAnchor.y) / r.height
            let newRect = CGRect(x: origRect.minX + totalDX, y: origRect.minY + totalDY,
                                 width: origRect.width, height: origRect.height)
            liveDragRect = viewRect(for: newRect)
            dragState = .movingHighlightWhole(id: id, origRect: origRect, lastLoc: loc)

        case .resizingHighlight(let id, let corner, let originalRect):
            liveDragRect = resizedViewRect(originalRect: originalRect, corner: corner,
                                           currentLoc: clamped, shift: shiftDown)

        case .newOCR(let start, _):
            var end = clamped
            if shiftDown {
                let side = min(abs(end.x - start.x), abs(end.y - start.y))
                end.x = start.x + (end.x >= start.x ? side : -side)
                end.y = start.y + (end.y >= start.y ? side : -side)
            }
            dragState = .newOCR(start: start, current: end)

        case .newSpotlight(let start, _):
            var end = clamped
            if shiftDown {
                let side = min(abs(end.x - start.x), abs(end.y - start.y))
                end.x = start.x + (end.x >= start.x ? side : -side)
                end.y = start.y + (end.y >= start.y ? side : -side)
            }
            dragState = .newSpotlight(start: start, current: end)

        case .movingSpotlightWhole(let id, let origRect, let lastLoc):
            let r = imageDisplayRect
            guard r.width > 0, r.height > 0 else { break }
            _ = lastLoc
            let totalDX = (loc.x - dragAnchor.x) / r.width
            let totalDY = (loc.y - dragAnchor.y) / r.height
            let newRect = CGRect(x: origRect.minX + totalDX, y: origRect.minY + totalDY,
                                 width: origRect.width, height: origRect.height)
            liveDragRect = viewRect(for: newRect)
            dragState = .movingSpotlightWhole(id: id, origRect: origRect, lastLoc: loc)

        case .resizingSpotlight(let id, let corner, let originalRect):
            liveDragRect = resizedViewRect(originalRect: originalRect, corner: corner,
                                           currentLoc: clamped, shift: shiftDown)

        case .newStep(_):
            dragState = .newStep(position: clamped)

        case .movingStep(let id, let origCenter, _):
            let r = imageDisplayRect
            guard r.width > 0, r.height > 0 else { break }
            let totalDX = (loc.x - dragAnchor.x) / r.width
            let totalDY = (loc.y - dragAnchor.y) / r.height
            let newCenter = CGPoint(x: origCenter.x + totalDX, y: origCenter.y + totalDY)
            dragState = .movingStep(id: id, origCenter: origCenter, currentCenter: newCenter)

        case .newSelection(let start, _):
            var end = clamped
            if shiftDown {
                let side = min(abs(end.x - start.x), abs(end.y - start.y))
                end.x = start.x + (end.x >= start.x ? side : -side)
                end.y = start.y + (end.y >= start.y ? side : -side)
            }
            dragState = .newSelection(start: start, current: end)

        case .movingImageLayerWhole(_, let origRect, _):
            // Not clamped: a layer may be dragged partly off the image.
            let orig = viewRect(for: origRect)
            liveDragRect = orig.offsetBy(dx: loc.x - dragAnchor.x, dy: loc.y - dragAnchor.y)

        case .liftingSelection(let rect, let start, var image, let cut):
            if image == nil {
                // Ignore tiny jitters so a click doesn't create a copy.
                guard hypot(loc.x - start.x, loc.y - start.y) >= 3 else { break }
                image = document?.basePixels(in: rect)
                guard image != nil else { dragState = .none; break }
                (cut ? Self.scissorsCursor : NSCursor.closedHand).set()
            }
            // Not clamped, like moving a layer.
            liveDragRect = viewRect(for: rect).offsetBy(dx: loc.x - start.x, dy: loc.y - start.y)
            dragState = .liftingSelection(rect: rect, start: start, image: image, cut: cut)

        case .newBalloon(let start, _):
            dragState = .newBalloon(start: start, current: clamped)

        case .movingBalloonWhole(_, let origRect), .movingBalloonBody(_, let origRect):
            liveDragRect = viewRect(for: origRect).offsetBy(dx: loc.x - dragAnchor.x, dy: loc.y - dragAnchor.y)

        case .resizingBalloon(let id, let corner, let originalRect):
            liveDragRect = Rotation.resized(viewRect(for: originalRect), rotation: rotation(of: id),
                                            pointer: clamped) { p in
                resizedViewRect(originalRect: originalRect, corner: corner, currentLoc: p, shift: shiftDown)
            }

        case .rotating(let id, let centre, let startAngle, let orig):
            _ = id
            let now = atan2(loc.y - centre.y, loc.x - centre.x)
            liveRotation = Rotation.snapped(orig + now - startAngle, steps: shiftDown)

        case .draggingBalloonTail:
            liveTailTip = clamped

        case .resizingImageLayer(let id, let corner, let originalRect):
            // Corners keep the aspect ratio (hold Shift for a free resize);
            // edge handles stretch one way.
            liveDragRect = Rotation.resized(viewRect(for: originalRect), rotation: rotation(of: id),
                                            pointer: clamped) { p in
                shiftDown || corner.isEdge
                    ? resizedViewRect(originalRect: originalRect, corner: corner, currentLoc: p, shift: false)
                    : aspectResizedViewRect(originalRect: originalRect, corner: corner, currentLoc: p)
            }

        case .none:
            break
        }
        needsDisplay = true
    }

    /// Resize from a corner while preserving the original rect's aspect ratio.
    /// The opposite corner stays anchored.
    private func aspectResizedViewRect(originalRect: CGRect, corner: ResizeCorner,
                                       currentLoc: CGPoint) -> CGRect {
        let orig = viewRect(for: originalRect).standardized
        guard orig.width > 0, orig.height > 0 else { return orig }
        let anchor: CGPoint
        let dirX: CGFloat, dirY: CGFloat
        switch corner {
        case .bottomLeft:  anchor = CGPoint(x: orig.maxX, y: orig.maxY); dirX = -1; dirY = -1
        case .bottomRight: anchor = CGPoint(x: orig.minX, y: orig.maxY); dirX =  1; dirY = -1
        case .topLeft:     anchor = CGPoint(x: orig.maxX, y: orig.minY); dirX = -1; dirY =  1
        case .topRight:    anchor = CGPoint(x: orig.minX, y: orig.minY); dirX =  1; dirY =  1
        case .top, .bottom, .left, .right:
            return resizedViewRect(originalRect: originalRect, corner: corner, currentLoc: currentLoc, shift: false)
        }
        let sx = max(0, (currentLoc.x - anchor.x) * dirX) / orig.width
        let sy = max(0, (currentLoc.y - anchor.y) * dirY) / orig.height
        let scale = max(max(sx, sy), 8 / min(orig.width, orig.height))  // ≥ 8pt on the short side
        let w = orig.width * scale, h = orig.height * scale
        return CGRect(x: dirX > 0 ? anchor.x : anchor.x - w,
                      y: dirY > 0 ? anchor.y : anchor.y - h,
                      width: w, height: h)
    }

    /// Compute the new view-space rect while resizing a corner handle.
    private func resizedViewRect(originalRect: CGRect, corner: ResizeCorner,
                                  currentLoc: CGPoint, shift: Bool) -> CGRect {
        Self.resized(viewRect(for: originalRect), handle: corner, to: currentLoc, square: shift)
    }

    /// `orig` with the edge(s) that `corner` controls moved to `currentLoc`:
    /// a corner moves two edges, an edge handle only its own. With `shift`, a
    /// corner drag keeps the result square.
    static func resized(_ orig: CGRect, handle corner: ResizeCorner, to currentLoc: CGPoint,
                        square shift: Bool) -> CGRect {
        var minX = orig.minX, minY = orig.minY
        var maxX = orig.maxX, maxY = orig.maxY
        switch corner {
        case .bottomLeft:  minX = currentLoc.x; minY = currentLoc.y
        case .bottomRight: maxX = currentLoc.x; minY = currentLoc.y
        case .topLeft:     minX = currentLoc.x; maxY = currentLoc.y
        case .topRight:    maxX = currentLoc.x; maxY = currentLoc.y
        case .left:        minX = currentLoc.x
        case .right:       maxX = currentLoc.x
        case .bottom:      minY = currentLoc.y
        case .top:         maxY = currentLoc.y
        }
        if shift, !corner.isEdge {
            let w = abs(maxX - minX), h = abs(maxY - minY)
            let side = min(w, h)
            switch corner {
            case .bottomLeft:  minX = maxX - side; minY = maxY - side
            case .bottomRight: maxX = minX + side; minY = maxY - side
            case .topLeft:     minX = maxX - side; maxY = minY + side
            case .topRight:    maxX = minX + side; maxY = minY + side
            case .top, .bottom, .left, .right: break
            }
        }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    // MARK: - Mouse up

    override func mouseUp(with event: NSEvent) {
        let loc = convert(event.locationInWindow, from: nil)
        let clamped = loc.clamped(to: imageDisplayRect)

        switch dragState {

        case .newArrow(let start, let current):
            let s = toNorm(start), e = toNorm(current)
            if hypot(e.x - s.x, e.y - s.y) > 0.005 {
                let arrow = Arrow(id: UUID(), zOrder: document?.nextZOrder() ?? 0,
                                  start: s, end: e,
                                  weight: currentWeight, color: currentColor,
                                  startHead: currentStartHead, endHead: currentEndHead,
                                  lineStyle: currentLineStyle)
                document?.addArrow(arrow)
                selectedArrowID = arrow.id
                onArrowCreated?(arrow)
            }

        case .movingArrowWhole(let id, let origStart, let origEnd, _):
            let r = imageDisplayRect
            guard r.width > 0, r.height > 0,
                  let a = arrows.first(where: { $0.id == id }) else { break }
            let dx = (clamped.x - dragAnchor.x) / r.width
            let dy = (clamped.y - dragAnchor.y) / r.height
            let bend = a.bend.map { CGPoint(x: $0.x + dx, y: $0.y + dy) }
            document?.updateArrow(id: id,
                start: CGPoint(x: origStart.x + dx, y: origStart.y + dy),
                end:   CGPoint(x: origEnd.x   + dx, y: origEnd.y   + dy), bend: bend)

        case .movingArrowTail(let id, _), .movingArrowHead(let id):
            if let ls = liveDragArrowStart, let le = liveDragArrowEnd,
               let a = arrows.first(where: { $0.id == id }) {
                let bend = liveBend(of: a)   // still in the drag state, so it follows the ends
                document?.updateArrow(id: id, start: ls, end: le, bend: bend)
            }

        case .bendingArrow(let id):
            if let a = arrows.first(where: { $0.id == id }), let b = liveDragArrowBend {
                // Dropped back on the straight line's middle: straighten it.
                let s = toView(a.start), e = toView(a.end), m = toView(b)
                let straight = hypot(m.x - (s.x + e.x) / 2, m.y - (s.y + e.y) / 2) < 6 * ui
                let bend: CGPoint? = straight ? nil : b
                if bend != a.bend { document?.updateArrow(id: id, bend: bend) }
            }

        case .movingText(let id, let origPos, _):
            let r = imageDisplayRect
            guard r.width > 0, r.height > 0 else { break }
            let totalDX = (clamped.x - dragAnchor.x) / r.width
            let totalDY = (clamped.y - dragAnchor.y) / r.height
            let newPos = CGPoint(x: origPos.x + totalDX, y: origPos.y + totalDY)
            document?.updateTextAnnotation(id: id, position: newPos)

        case .newShape(let start, let current):
            let normRect = viewRectToNorm(
                CGRect(origin: start,
                       size: CGSize(width: current.x - start.x,
                                    height: current.y - start.y)).standardized)
            if normRect.width > 0.005, normRect.height > 0.005 {
                let shape = Shape(id: UUID(), zOrder: document?.nextZOrder() ?? 0,
                                  rect: normRect, shapeType: currentShapeType,
                                  borderWeight: currentBorderWeight,
                                  borderColor: currentBorderColor,
                                  fillColor: currentFillColor,
                                  cornerRadius: currentCornerRadius)
                document?.addShape(shape)
                onShapeCreated?(shape)
                selectedShapeID = shape.id
            }

        case .movingShapeWhole(let id, let origRect, _):
            let r = imageDisplayRect
            guard r.width > 0, r.height > 0 else { break }
            let totalDX = (clamped.x - dragAnchor.x) / r.width
            let totalDY = (clamped.y - dragAnchor.y) / r.height
            let newRect = CGRect(x: origRect.minX + totalDX, y: origRect.minY + totalDY,
                                 width: origRect.width, height: origRect.height)
            document?.updateShape(id: id, rect: newRect)

        case .resizingShape(let id, _, _):
            if let lr = liveDragRect {
                document?.updateShape(id: id, rect: viewRectToNorm(lr.standardized))
            }

        case .adjustingCornerRadius(let id):
            if let r = liveCornerRadius {
                document?.updateShape(id: id, cornerRadius: r)
                currentCornerRadius = r
            }

        case .newBlur(let start, let current):
            let normRect = viewRectToNorm(
                CGRect(origin: start,
                       size: CGSize(width: current.x - start.x,
                                    height: current.y - start.y)).standardized)
            if normRect.width > 0.005, normRect.height > 0.005 {
                let region = BlurRegion(id: UUID(), zOrder: document?.nextZOrder() ?? 0,
                                        rect: normRect, intensity: currentBlurIntensity,
                                        style: currentBlurStyle)
                document?.addBlurRegion(region)
                selectedBlurID = region.id
            }

        case .movingBlurWhole(let id, let origRect, _):
            let r = imageDisplayRect
            guard r.width > 0, r.height > 0 else { break }
            let totalDX = (clamped.x - dragAnchor.x) / r.width
            let totalDY = (clamped.y - dragAnchor.y) / r.height
            let newRect = CGRect(x: origRect.minX + totalDX, y: origRect.minY + totalDY,
                                 width: origRect.width, height: origRect.height)
            document?.updateBlurRegion(id: id, rect: newRect)

        case .resizingBlur(let id, _, _):
            if let lr = liveDragRect {
                document?.updateBlurRegion(id: id, rect: viewRectToNorm(lr.standardized))
            }

        case .newHighlight(let start, let current):
            let normRect = viewRectToNorm(
                CGRect(origin: start,
                       size: CGSize(width: current.x - start.x,
                                    height: current.y - start.y)).standardized)
            if normRect.width > 0.005, normRect.height > 0.005 {
                let h = Highlight(id: UUID(), zOrder: document?.nextZOrder() ?? 0,
                                  rect: normRect, color: currentHighlightColor,
                                  opacity: currentHighlightOpacity)
                document?.addHighlight(h)
                selectedHighlightID = h.id
            }

        case .movingHighlightWhole(let id, let origRect, _):
            let r = imageDisplayRect
            guard r.width > 0, r.height > 0 else { break }
            let totalDX = (clamped.x - dragAnchor.x) / r.width
            let totalDY = (clamped.y - dragAnchor.y) / r.height
            let newRect = CGRect(x: origRect.minX + totalDX, y: origRect.minY + totalDY,
                                 width: origRect.width, height: origRect.height)
            document?.updateHighlight(id: id, rect: newRect)

        case .resizingHighlight(let id, _, _):
            if let lr = liveDragRect {
                document?.updateHighlight(id: id, rect: viewRectToNorm(lr.standardized))
            }

        case .newOCR(let start, let current):
            let normRect = viewRectToNorm(
                CGRect(origin: start,
                       size: CGSize(width: current.x - start.x,
                                    height: current.y - start.y)).standardized)
            if normRect.width > 0.005, normRect.height > 0.005 {
                onOCRRegionSelected?(normRect)
            }

        case .newSpotlight(let start, let current):
            let normRect = viewRectToNorm(
                CGRect(origin: start,
                       size: CGSize(width: current.x - start.x,
                                    height: current.y - start.y)).standardized)
            if normRect.width > 0.005, normRect.height > 0.005 {
                let s = Spotlight(id: UUID(), zOrder: document?.nextZOrder() ?? 0,
                                  rect: normRect, overlayColor: currentSpotlightOverlayColor,
                                  overlayOpacity: currentSpotlightOverlayOpacity,
                                  shapeType: currentSpotlightShapeType)
                document?.addSpotlight(s)
                selectedSpotlightID = s.id
            }

        case .movingSpotlightWhole(let id, let origRect, _):
            let r = imageDisplayRect
            guard r.width > 0, r.height > 0 else { break }
            let totalDX = (clamped.x - dragAnchor.x) / r.width
            let totalDY = (clamped.y - dragAnchor.y) / r.height
            let newRect = CGRect(x: origRect.minX + totalDX, y: origRect.minY + totalDY,
                                 width: origRect.width, height: origRect.height)
            document?.updateSpotlight(id: id, rect: newRect)

        case .resizingSpotlight(let id, _, _):
            if let lr = liveDragRect {
                document?.updateSpotlight(id: id, rect: viewRectToNorm(lr.standardized))
            }

        case .newStep(let position):
            let norm = toNorm(position)
            let nextNum = min(99, (document?.stepBadges.map { $0.number }.max() ?? 0) + 1)
            let badge = StepBadge(id: UUID(), zOrder: document?.nextZOrder() ?? 0,
                                   center: norm, number: nextNum,
                                   diameter: currentStepDiameter,
                                   fillColor: currentStepFillColor,
                                   textColor: currentStepTextColor)
            document?.addStepBadge(badge)
            selectedStepID = badge.id

        case .movingStep(let id, let origCenter, _):
            let r = imageDisplayRect
            guard r.width > 0, r.height > 0 else { break }
            let totalDX = (clamped.x - dragAnchor.x) / r.width
            let totalDY = (clamped.y - dragAnchor.y) / r.height
            let newCenter = CGPoint(x: origCenter.x + totalDX, y: origCenter.y + totalDY)
            document?.updateStepBadge(id: id, center: newCenter)

        case .newSelection(let start, let current):
            let normRect = viewRectToNorm(
                CGRect(origin: start,
                       size: CGSize(width: current.x - start.x,
                                    height: current.y - start.y)).standardized)
            selectionRect = (normRect.width > 0.005 && normRect.height > 0.005) ? normRect : nil

        case .movingImageLayerWhole(let id, _, _), .resizingImageLayer(let id, _, _):
            if let lr = liveDragRect {
                document?.updateImageLayer(id: id, rect: viewRectToNorm(lr.standardized))
            }

        case .liftingSelection(let rect, _, let image, let cut):
            // Drop the copy as a new layer where it was released (one undo step;
            // a cut also clears the source area in the same step).
            // A click without a drag leaves the selection untouched.
            if let image, let lr = liveDragRect {
                let layer = ImageLayer(zOrder: document?.nextZOrder() ?? 0,
                                       rect: viewRectToNorm(lr.standardized), image: image)
                if cut { document?.cutRegion(rect, toLayer: layer) }
                else   { document?.addImageLayer(layer) }
                clearAllSelections()          // also drops the marquee
                selectedImageLayerID = layer.id
                notifySelection(.select)
            }

        case .newBalloon(let start, let current):
            // Dragged: the tail points at where the drag started and the body
            // goes where it ended. A click: a balloon centred on it, its tail
            // in a free spot.
            let size = newBalloonSize
            let dragged = BalloonGeometry.dragOutBody(tip: start, cursor: current, size: size)
            let body = dragged ?? CGRect(x: start.x - size.width / 2, y: start.y - size.height / 2,
                                         width: size.width, height: size.height)
            var b = newBalloonTemplate(rect: viewRectToNorm(body))
            b.zOrder = document?.nextZOrder() ?? 0
            if dragged != nil { b.tails = [toNorm(start)] }
            else if let tip = defaultTailTip(body: body, existing: []) { b.tails = [toNorm(tip)] }
            document?.addBalloon(b)
            onBalloonCreated?(b)
            selectedBalloonID = b.id
            beginEditingBalloon(b)

        case .movingBalloonWhole(let id, let origRect):
            let orig = viewRect(for: origRect)
            if let lr = liveDragRect, hypot(lr.minX - orig.minX, lr.minY - orig.minY) >= 0.5,
               let b = balloons.first(where: { $0.id == id }) {
                let newRect = viewRectToNorm(lr)
                let dx = newRect.minX - origRect.minX, dy = newRect.minY - origRect.minY
                document?.updateBalloon(id: id, rect: newRect,
                                        tails: b.tails.map { CGPoint(x: $0.x + dx, y: $0.y + dy) },
                                        actionName: "Move Balloon")
            }

        case .movingBalloonBody(let id, let origRect):
            let orig = viewRect(for: origRect)
            if let lr = liveDragRect, hypot(lr.minX - orig.minX, lr.minY - orig.minY) >= 0.5 {
                document?.updateBalloon(id: id, rect: viewRectToNorm(lr), actionName: "Move Balloon")
            }

        case .resizingBalloon(let id, _, _):
            if let lr = liveDragRect {
                document?.updateBalloon(id: id, rect: viewRectToNorm(lr.standardized),
                                        actionName: "Resize Balloon")
            }

        case .rotating(let id, _, _, let orig):
            if let a = liveRotation, abs(a - orig) > 1e-6 {
                if shapes.contains(where: { $0.id == id }) {
                    document?.updateShape(id: id, rotation: a)
                } else if balloons.contains(where: { $0.id == id }) {
                    document?.updateBalloon(id: id, rotation: a, actionName: "Rotate Balloon")
                } else if imageLayers.contains(where: { $0.id == id }) {
                    document?.updateImageLayer(id: id, rotation: a)
                }
            }

        case .draggingBalloonTail(let id, let index):
            if let tip = liveTailTip, let b = balloons.first(where: { $0.id == id }) {
                let body = viewRect(for: b.rect).standardized
                let onBody = BalloonGeometry.bodyContains(unturned(tip, b.rotation, in: body), body: body,
                                                          shapeType: b.shapeType)
                var tails = b.tails
                if let index, tails.indices.contains(index) {
                    if onBody {
                        // Dropped back onto the balloon: remove the tail.
                        tails.remove(at: index)
                        document?.updateBalloon(id: id, tails: tails, actionName: "Remove Tail")
                    } else if hypot(tip.x - toView(tails[index]).x, tip.y - toView(tails[index]).y) >= 0.5 {
                        tails[index] = toNorm(tip)
                        document?.updateBalloon(id: id, tails: tails, actionName: "Move Tail")
                    }
                } else if index == nil, !onBody {
                    tails.append(toNorm(tip))
                    document?.updateBalloon(id: id, tails: tails, actionName: "Add Tail")
                }
            }

        case .none:
            break
        }

        dragState = .none
        liveTailTip = nil
        liveDragArrowStart = nil
        liveDragArrowEnd   = nil
        liveDragArrowBend  = nil
        liveDragRect       = nil
        liveDragTextPos    = nil
        liveCornerRadius   = nil
        liveRotation       = nil
        needsDisplay = true
        // Restore default cursor after drag ends.
        window?.invalidateCursorRects(for: self)
    }

    // MARK: - Keyboard

    override func keyDown(with event: NSEvent) {
        // Delete / Backspace — remove selected annotation.
        if event.keyCode == 51 || event.keyCode == 117 {
            deleteSelected(); return
        }
        // Escape — deselect / cancel drag.
        if event.keyCode == 53 {
            dragState = .none
            liveDragArrowStart = nil; liveDragArrowEnd = nil; liveDragArrowBend = nil; liveDragRect = nil
            liveRotation = nil
            selectedArrowID = nil; selectedTextID = nil
            selectedShapeID = nil; selectedBlurID = nil; selectedHighlightID = nil
            selectedSpotlightID = nil; selectedStepID = nil
            selectedImageLayerID = nil; selectionRect = nil
            selectedBalloonID = nil
            extraSelectedIDs.removeAll()
            if activeTool == .select { notifySelection(.select) }
            needsDisplay = true; return
        }
        super.keyDown(with: event)
    }

    private func deleteSelected() {
        if let id = selectedArrowID     { document?.removeArrow(id: id);          selectedArrowID = nil }
        if let id = selectedTextID      { document?.removeTextAnnotation(id: id); selectedTextID  = nil }
        if let id = selectedShapeID     { document?.removeShape(id: id);          selectedShapeID = nil }
        if let id = selectedBlurID      { document?.removeBlurRegion(id: id);     selectedBlurID  = nil }
        if let id = selectedHighlightID { document?.removeHighlight(id: id);      selectedHighlightID = nil }
        if let id = selectedSpotlightID { document?.removeSpotlight(id: id);      selectedSpotlightID = nil }
        if let id = selectedStepID      { document?.removeStepBadge(id: id);      selectedStepID  = nil }
        if let id = selectedImageLayerID { document?.removeImageLayer(id: id);    selectedImageLayerID = nil }
        if let id = selectedBalloonID   { document?.removeBalloon(id: id);        selectedBalloonID = nil }
        if !extraSelectedIDs.isEmpty {
            document?.removeAnnotations(ids: extraSelectedIDs)
            extraSelectedIDs.removeAll()
        }
        needsDisplay = true
    }

    // MARK: - Context menu

    override func menu(for event: NSEvent) -> NSMenu? {
        let loc = convert(event.locationInWindow, from: nil)
        let menu = NSMenu()

        // Inside the region selection? Offer copy actions for it. Items use a
        // nil target so they travel the responder chain to the window controller.
        if let sel = selectionRect, normRectToView(sel).standardized.contains(loc) {
            menu.addItem(NSMenuItem(title: "Copy Selection", action: Selector(("copy:")), keyEquivalent: ""))
            menu.addItem(NSMenuItem(title: "Copy Selection to New Layer",
                                    action: Selector(("copySelectionToLayer:")), keyEquivalent: ""))
            return menu
        }
        // Right-click inside a multi-selection keeps it and offers group actions.
        let hitID = hitAnnotation(at: loc)
        let selected = selectedAnnotationIDs
        if let hitID, selected.count > 1, selected.contains(hitID) {
            let del = NSMenuItem(title: "Delete \(selected.count) Items",
                                 action: #selector(deleteSelectedItem(_:)), keyEquivalent: "")
            del.target = self; menu.addItem(del)
            addFlattenItems(to: menu)
            return menu
        }
        // Otherwise right-clicking an item makes it the only selection. The item
        // is the topmost one under the pointer (by z-order, like clicking) —
        // not the first match by type, which could act on an item underneath.
        if let hitID {
            clearAllSelections()
            setPrimarySelection(hitID)
            needsDisplay = true
            func add(_ title: String, _ action: Selector) {
                let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
                item.target = self; menu.addItem(item)
            }
            if balloons.contains(where: { $0.id == hitID }) {
                add("Edit Text", #selector(editSelectedBalloon(_:)))
                add("Add Tail", #selector(addTailToSelectedBalloon(_:)))
                add("Delete Balloon", #selector(deleteSelectedItem(_:)))
            } else if textAnnotations.contains(where: { $0.id == hitID }) {
                add("Edit Text", #selector(editSelectedText(_:)))
                add("Delete Text", #selector(deleteSelectedItem(_:)))
            } else {
                let kind: String
                if arrows.contains(where: { $0.id == hitID })           { kind = "Arrow" }
                else if shapes.contains(where: { $0.id == hitID })      { kind = "Shape" }
                else if blurRegions.contains(where: { $0.id == hitID }) { kind = "Blur" }
                else if highlights.contains(where: { $0.id == hitID })  { kind = "Highlight" }
                else if spotlights.contains(where: { $0.id == hitID })  { kind = "Spotlight" }
                else if stepBadges.contains(where: { $0.id == hitID })  { kind = "Step" }
                else                                                     { kind = "Image Layer" }
                add("Delete \(kind)", #selector(deleteSelectedItem(_:)))
            }
            addArrangeItems(to: menu)
            return menu
        }
        // An arrow's tail handle sits past the end of its body.
        if let id = hitArrowTail(at: loc) {
            clearAllSelections()
            selectedArrowID = id; needsDisplay = true
            let del = NSMenuItem(title: "Delete Arrow", action: #selector(deleteSelectedItem(_:)),
                                 keyEquivalent: "")
            del.target = self; menu.addItem(del)
            addArrangeItems(to: menu)
            return menu
        }
        // Generic copy option.
        let copy = NSMenuItem(title: "Copy Image", action: #selector(copyImageAction(_:)),
                              keyEquivalent: "")
        copy.target = self; menu.addItem(copy)
        menu.addItem(NSMenuItem(title: "Paste as Layer", action: Selector(("paste:")), keyEquivalent: ""))
        addFlattenItems(to: menu)
        return menu
    }

    @objc private func deleteSelectedItem(_ sender: Any?) { deleteSelected() }
    @objc private func copyImageAction(_ sender: Any?)    { onCopy?() }
    @objc private func editSelectedBalloon(_ sender: Any?) {
        guard let id = selectedBalloonID,
              let b = balloons.first(where: { $0.id == id }) else { return }
        beginEditingBalloon(b)
    }
    @objc private func addTailToSelectedBalloon(_ sender: Any?) {
        guard let id = selectedBalloonID,
              let b = balloons.first(where: { $0.id == id }) else { return }
        let body = viewRect(for: b.rect).standardized
        guard let tip = defaultTailTip(body: body, existing: b.tails.map { toView($0) }) else {
            NSSound.beep(); return
        }
        document?.updateBalloon(id: id, tails: b.tails + [toNorm(tip)], actionName: "Add Tail")
    }
    @objc private func editSelectedText(_ sender: Any?) {
        guard let id = selectedTextID,
              let ann = textAnnotations.first(where: { $0.id == id }) else { return }
        beginEditing(ann)
    }

    // MARK: - Z-order actions

    private func selectedAnnotationID() -> UUID? {
        selectedArrowID ?? selectedTextID ?? selectedShapeID
            ?? selectedBlurID ?? selectedHighlightID ?? selectedSpotlightID ?? selectedStepID
            ?? selectedImageLayerID ?? selectedBalloonID
    }

    private func addArrangeItems(to menu: NSMenu) {
        menu.addItem(.separator())
        let fwd  = NSMenuItem(title: "Bring Forward",  action: #selector(bringForward(_:)),  keyEquivalent: "")
        let back = NSMenuItem(title: "Send Backward",  action: #selector(sendBackward(_:)),  keyEquivalent: "")
        let top  = NSMenuItem(title: "Bring to Front", action: #selector(bringToFront(_:)),  keyEquivalent: "")
        let bot  = NSMenuItem(title: "Send to Back",   action: #selector(sendToBack(_:)),    keyEquivalent: "")
        for item in [fwd, back, top, bot] { item.target = self; menu.addItem(item) }
        addFlattenItems(to: menu)
    }

    /// Flatten actions. Nil-targeted so they reach EditorWindowController via the
    /// responder chain, which also validates (enables/disables) them.
    private func addFlattenItems(to menu: NSMenu) {
        menu.addItem(.separator())
        let items: [(String, String, String)] = [
            ("Flatten Selected", "flattenSelected:",
             "Bake the selected items into the screenshot"),
            ("Merge Selected into Layer", "flattenSelectedToLayer:",
             "Merge the selected items, in z-order, into one movable image layer"),
            ("Flatten All", "flattenAll:",
             "Bake every annotation and layer into the screenshot"),
        ]
        for (title, sel, tip) in items {
            let item = NSMenuItem(title: title, action: Selector((sel)), keyEquivalent: "")
            item.toolTip = tip
            menu.addItem(item)
        }
    }

    /// Bring Forward / Send Backward move the item past the next item above /
    /// below it that it actually overlaps, so every step makes a visible
    /// difference (swapping with a far-away neighbour in the stack did nothing
    /// you could see).
    @objc private func bringForward(_ sender: Any?) { stepZOrder(up: true) }
    @objc private func sendBackward(_ sender: Any?) { stepZOrder(up: false) }

    private func stepZOrder(up: Bool) {
        guard let id = selectedAnnotationID(), let doc = document,
              let mine = viewBounds(of: id) else { return }
        var pairs = doc.allZOrderPairs()
        guard let idx = pairs.firstIndex(where: { $0.id == id }) else { return }
        let others = up ? Array(pairs.indices.filter { $0 > idx })
                        : Array(pairs.indices.filter { $0 < idx }.reversed())
        guard let target = others.first(where: { i in
            viewBounds(of: pairs[i].id).map { $0.intersects(mine) } ?? false
        }) else { NSSound.beep(); return }   // nothing above / below it overlaps
        // Inserting at `target` lands just above it (up: after removal it sits
        // at target - 1) or just below it (down: its index is unchanged).
        let item = pairs.remove(at: idx)
        pairs.insert(item, at: target)
        doc.setZOrders(pairs.enumerated().map { (id: $0.element.id, z: $0.offset) })
    }

    @objc private func bringToFront(_ sender: Any?) {
        guard let id = selectedAnnotationID(), let doc = document else { return }
        var pairs = doc.allZOrderPairs()
        guard let idx = pairs.firstIndex(where: { $0.id == id }) else { return }
        let item = pairs.remove(at: idx)
        pairs.append(item)
        doc.setZOrders(pairs.enumerated().map { (id: $0.element.id, z: $0.offset) })
    }

    @objc private func sendToBack(_ sender: Any?) {
        guard let id = selectedAnnotationID(), let doc = document else { return }
        var pairs = doc.allZOrderPairs()
        guard let idx = pairs.firstIndex(where: { $0.id == id }) else { return }
        let item = pairs.remove(at: idx)
        pairs.insert(item, at: 0)
        doc.setZOrders(pairs.enumerated().map { (id: $0.element.id, z: $0.offset) })
    }

    // MARK: - Inline text editing

    func beginEditing(_ ann: TextAnnotation) {
        finalizeEditing()
        editingID = ann.id

        let pt = toView(ann.position)
        let font = NSFont(name: ann.fontName, size: ann.fontSize)
                   ?? NSFont.boldSystemFont(ofSize: ann.fontSize)

        // Place the editor exactly over the rendered text so it doesn't jump when
        // editing starts/ends. draw(at:) puts the text's box (all lines, with
        // descenders) at `pt` and above; NSTextView lays text out from its top
        // edge, so the two tops are aligned. One spare line of room is left below.
        let measured = makeTextAttrStr(ann.content.isEmpty ? " " : ann.content, font: font,
                                       fontColor: ann.fontColor, outlineColor: ann.outlineColor,
                                       outlineWeight: ann.outlineWeight, strokeOnly: false).size()
        let lineHeight = NSLayoutManager().defaultLineHeight(for: font)
        let textHeight = max(measured.height, lineHeight)
        let frameHeight = textHeight + lineHeight
        let frameWidth  = max(120, ann.fontSize * 8, ceil(measured.width) + ann.fontSize * 2)
        let tv = EscapableTextView(frame: CGRect(x: pt.x, y: pt.y + textHeight - frameHeight,
                                                  width: frameWidth, height: frameHeight))
        // No padding/inset, so glyphs land where draw(at:) puts them.
        tv.textContainer?.lineFragmentPadding = 0
        tv.textContainerInset = .zero
        tv.onEscape = { [weak self] in self?.finalizeEditing() }
        tv.font = font
        tv.textColor = ann.fontColor
        tv.backgroundColor = NSColor.black.withAlphaComponent(0.15)
        tv.isRichText = false
        tv.isEditable = true
        tv.isSelectable = true
        tv.drawsBackground = true
        tv.allowsUndo = false   // let the document's undo manager handle it
        tv.string = ann.content
        tv.selectAll(nil)

        let sv = NSScrollView(frame: tv.frame)
        sv.documentView = tv
        sv.hasVerticalScroller = false
        sv.hasHorizontalScroller = false
        sv.drawsBackground = false
        sv.borderType = .noBorder
        addSubview(sv)

        editingScrollView = sv
        editingTextView   = tv
        window?.makeFirstResponder(tv)
        needsDisplay = true
    }

    func finalizeEditing() {
        if let id = editingBalloonID {
            if let tv = editingTextView, balloons.first(where: { $0.id == id })?.text != tv.string {
                document?.updateBalloon(id: id, text: tv.string, actionName: "Edit Balloon Text")
            }
            editingScrollView?.removeFromSuperview()
            editingScrollView = nil
            editingTextView   = nil
            editingBalloonID  = nil
            window?.makeFirstResponder(self)
            needsDisplay = true
            return
        }
        guard let id = editingID, let tv = editingTextView else { return }
        let content = tv.string
        document?.updateTextAnnotation(id: id, content: content)
        // Remove empty annotations that were never given content.
        if content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            document?.removeTextAnnotation(id: id)
            if selectedTextID == id { selectedTextID = nil }
        } else if let ann = textAnnotations.first(where: { $0.id == id }) {
            onTextFinished?(ann)
        }
        editingScrollView?.removeFromSuperview()
        editingScrollView = nil
        editingTextView   = nil
        editingID         = nil
        window?.makeFirstResponder(self)
        needsDisplay = true
    }

    // MARK: - Inline balloon text editing

    /// Edits the balloon's text in place: a transparent text view laid out
    /// exactly like the rendered text (centred, wrapped to the text area), so
    /// nothing moves when editing starts or ends.
    func beginEditingBalloon(_ b: Balloon) {
        finalizeEditing()
        editingBalloonID = b.id

        let tv = EscapableTextView(frame: .zero)
        tv.textContainer?.lineFragmentPadding = 0
        tv.textContainerInset = .zero
        tv.onEscape = { [weak self] in self?.finalizeEditing() }
        tv.delegate = self
        tv.isRichText = false
        tv.isEditable = true
        tv.isSelectable = true
        tv.drawsBackground = false
        tv.allowsUndo = false   // the document's undo manager handles it
        tv.isHorizontallyResizable = false
        tv.string = b.text

        let sv = NSScrollView(frame: .zero)
        sv.documentView = tv
        sv.hasVerticalScroller = false
        sv.hasHorizontalScroller = false
        sv.drawsBackground = false
        sv.borderType = .noBorder
        addSubview(sv)

        editingScrollView = sv
        editingTextView   = tv
        layoutBalloonEditor()
        tv.selectAll(nil)
        window?.makeFirstResponder(tv)
        needsDisplay = true
    }

    /// Applies the edited balloon's font / colour to the editor and re-centres
    /// it for the current text.
    private func layoutBalloonEditor() {
        guard let id = editingBalloonID, let b = balloons.first(where: { $0.id == id }),
              let tv = editingTextView, let sv = editingScrollView else { return }
        let body  = viewRect(for: b.rect).standardized
        let font  = BalloonGeometry.font(for: b, scale: 1)
        let attrs = BalloonGeometry.textAttributes(font: font, color: b.textColor)
        let area  = BalloonGeometry.textArea(body: body, shapeType: b.shapeType,
                                             borderWeight: b.borderWeight, fontSize: b.fontSize)
        let text  = BalloonGeometry.textDrawRect(tv.string, font: font, in: area)
        // One spare line below for the caret after a trailing newline.
        let lineHeight = NSLayoutManager().defaultLineHeight(for: font)
        let frame = CGRect(x: area.minX, y: text.minY - lineHeight,
                           width: area.width, height: text.height + lineHeight)
        tv.font = font
        tv.textColor = b.textColor
        tv.insertionPointColor = b.textColor
        tv.alignment = .center
        tv.defaultParagraphStyle = attrs[.paragraphStyle] as? NSParagraphStyle
        tv.typingAttributes = attrs
        tv.textStorage?.setAttributes(attrs, range: NSRange(location: 0, length: tv.string.utf16.count))
        // A turned balloon turns its editor too, about the body's centre.
        let c = Rotation.rotate(CGPoint(x: frame.midX, y: frame.midY), by: b.rotation,
                                about: CGPoint(x: body.midX, y: body.midY))
        sv.frameCenterRotation = 0
        sv.frame = frame.offsetBy(dx: c.x - frame.midX, dy: c.y - frame.midY)
        sv.frameCenterRotation = b.rotation * 180 / .pi
        tv.frame = CGRect(origin: .zero, size: frame.size)
        tv.textContainer?.containerSize = NSSize(width: frame.width, height: .greatestFiniteMagnitude)
    }

    // MARK: - Region selection / image layers (called by EditorWindowController)

    /// Drops every selection (after a flatten consumed the selected items).
    func clearSelection() {
        clearAllSelections()
        needsDisplay = true
    }

    /// Selects the given items (e.g. right after they were pasted).
    func select(ids: Set<UUID>) {
        clearAllSelections()
        var rest = ids
        if let first = ids.first { setPrimarySelection(first); rest.remove(first) }
        extraSelectedIDs = rest
        needsDisplay = true
    }

    /// Selects the given image layer (e.g. right after it was pasted).
    func selectImageLayer(id: UUID) {
        clearAllSelections()
        selectedImageLayerID = id
        needsDisplay = true
    }

    // MARK: - updateSelected* (called by EditorWindowController sidebar actions)

    /// Update the currently selected arrow's weight, color or style.
    func updateSelected(weight: CGFloat? = nil, color: NSColor? = nil, startHead: ArrowHead? = nil,
                        endHead: ArrowHead? = nil, lineStyle: LineStyle? = nil) {
        guard let id = selectedArrowID else { return }
        document?.updateArrow(id: id, weight: weight, color: color,
                              startHead: startHead, endHead: endHead, lineStyle: lineStyle)
    }

    /// The selected arrow, if any.
    var selectedArrow: Arrow? { selectedArrowID.flatMap { id in arrows.first { $0.id == id } } }

    /// Update the currently selected text annotation's properties.
    func updateSelectedText(fontName: String? = nil, fontSize: CGFloat? = nil,
                             fontColor: NSColor? = nil, outlineColor: NSColor? = nil,
                             outlineWeight: CGFloat? = nil) {
        guard let id = selectedTextID else { return }
        document?.updateTextAnnotation(id: id, fontName: fontName, fontSize: fontSize,
                                        fontColor: fontColor, outlineColor: outlineColor,
                                        outlineWeight: outlineWeight)
    }

    /// Update the currently selected shape's properties.
    func updateSelectedShape(shapeType: ShapeType? = nil, borderWeight: CGFloat? = nil,
                              borderColor: NSColor? = nil, fillColor: NSColor? = nil) {
        guard let id = selectedShapeID else { return }
        document?.updateShape(id: id, shapeType: shapeType, borderWeight: borderWeight,
                               borderColor: borderColor, fillColor: fillColor)
    }

    /// Every selected balloon, plus the one whose text is being edited.
    var selectedBalloonIDs: Set<UUID> {
        var ids = selectedAnnotationIDs.filter { id in balloons.contains { $0.id == id } }
        if let e = editingBalloonID { ids.insert(e) }
        return ids
    }

    /// Call after changing a balloon's style from outside, so the in-place
    /// text editor follows the new font / shape.
    func balloonStyleDidChange() {
        if editingBalloonID != nil { layoutBalloonEditor() }
    }

    /// Update the selected (or currently edited) balloon's properties.
    func updateSelectedBalloon(shapeType: ShapeType? = nil, fontName: String? = nil,
                               fontSize: CGFloat? = nil, textColor: NSColor? = nil,
                               borderWeight: CGFloat? = nil, borderColor: NSColor? = nil,
                               fillColor: NSColor? = nil, opacity: CGFloat? = nil) {
        guard let id = selectedBalloonID ?? editingBalloonID else { return }
        document?.updateBalloon(id: id, shapeType: shapeType, fontName: fontName, fontSize: fontSize,
                                textColor: textColor, borderWeight: borderWeight,
                                borderColor: borderColor, fillColor: fillColor, opacity: opacity)
        if editingBalloonID == id { layoutBalloonEditor() }
    }

    /// Update the currently selected blur region's properties.
    func updateSelectedBlur(intensity: CGFloat? = nil, style: BlurStyle? = nil) {
        guard let id = selectedBlurID else { return }
        document?.updateBlurRegion(id: id, intensity: intensity, style: style)
    }

    /// Update the currently selected highlight's properties.
    func updateSelectedHighlight(color: NSColor? = nil, opacity: CGFloat? = nil) {
        guard let id = selectedHighlightID else { return }
        document?.updateHighlight(id: id, color: color, opacity: opacity)
    }

    /// Update the currently selected spotlight's properties.
    func updateSelectedSpotlight(overlayColor: NSColor? = nil, overlayOpacity: CGFloat? = nil,
                                  shapeType: ShapeType? = nil) {
        guard let id = selectedSpotlightID else { return }
        document?.updateSpotlight(id: id, overlayColor: overlayColor,
                                  overlayOpacity: overlayOpacity, shapeType: shapeType)
    }

    /// Update the currently selected step badge's properties.
    func updateSelectedStep(number: Int? = nil, diameter: CGFloat? = nil,
                             fillColor: NSColor? = nil, textColor: NSColor? = nil) {
        guard let id = selectedStepID else { return }
        document?.updateStepBadge(id: id, number: number, diameter: diameter,
                                   fillColor: fillColor, textColor: textColor)
        needsDisplay = true
    }
}

// MARK: - DragState helpers

fileprivate extension AnnotationOverlay.DragState {
    func isMovingArrow(id: UUID) -> Bool {
        if case .movingArrowWhole(let aid, _, _, _) = self { return aid == id }
        return false
    }
    func isMovingArrowHead(id: UUID) -> Bool {
        if case .movingArrowHead(let aid) = self { return aid == id }
        return false
    }
    func isBendingArrow(id: UUID) -> Bool {
        if case .bendingArrow(let aid) = self { return aid == id }
        return false
    }
    func isMovingArrowTail(id: UUID) -> Bool {
        if case .movingArrowTail(let aid, _) = self { return aid == id }
        return false
    }
    func isMovingOrResizingShape(id: UUID) -> Bool {
        if case .movingShapeWhole(let sid, _, _) = self { return sid == id }
        if case .resizingShape(let sid, _, _) = self { return sid == id }
        return false
    }
    func isMovingOrResizingBlur(id: UUID) -> Bool {
        if case .movingBlurWhole(let bid, _, _) = self { return bid == id }
        if case .resizingBlur(let bid, _, _) = self { return bid == id }
        return false
    }
    func isMovingOrResizingHighlight(id: UUID) -> Bool {
        if case .movingHighlightWhole(let hid, _, _) = self { return hid == id }
        if case .resizingHighlight(let hid, _, _) = self { return hid == id }
        return false
    }
    func isMovingOrResizingSpotlight(id: UUID) -> Bool {
        if case .movingSpotlightWhole(let sid, _, _) = self { return sid == id }
        if case .resizingSpotlight(let sid, _, _) = self { return sid == id }
        return false
    }
    func isMovingOrResizingImageLayer(id: UUID) -> Bool {
        if case .movingImageLayerWhole(let lid, _, _) = self { return lid == id }
        if case .resizingImageLayer(let lid, _, _) = self { return lid == id }
        return false
    }
    func isMovingOrResizingBalloon(id: UUID) -> Bool {
        if case .movingBalloonWhole(let bid, _) = self { return bid == id }
        if case .movingBalloonBody(let bid, _) = self { return bid == id }
        if case .resizingBalloon(let bid, _, _) = self { return bid == id }
        return false
    }
    func isMovingStep(id: UUID) -> Bool {
        if case .movingStep(let sid, _, _) = self { return sid == id }
        return false
    }
}

// MARK: - Balloon editor delegate

extension AnnotationOverlay: NSTextViewDelegate {
    /// Keep the balloon editor centred as lines are added or removed.
    func textDidChange(_ notification: Notification) {
        if editingBalloonID != nil { layoutBalloonEditor() }
    }
}

// MARK: - EscapableTextView

/// NSTextView subclass that calls `onEscape` when the user presses Escape,
/// allowing the annotation overlay to finalize editing and reclaim focus.
fileprivate class EscapableTextView: NSTextView {
    var onEscape: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { // Escape
            onEscape?()
        } else {
            super.keyDown(with: event)
        }
    }
}
