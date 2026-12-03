import AppKit
import ImageIO
import UniformTypeIdentifiers

// MARK: - AnnotationClipboard

/// Copied annotations / layers, kept as real objects so a paste recreates
/// them with their type (a balloon stays a balloon, text stays editable).
struct AnnotationClipboard {
    var arrows: [Arrow] = []
    var texts: [TextAnnotation] = []
    var shapes: [Shape] = []
    var blurs: [BlurRegion] = []
    var highlights: [Highlight] = []
    var spotlights: [Spotlight] = []
    var steps: [StepBadge] = []
    var layers: [ImageLayer] = []
    var balloons: [Balloon] = []

    var count: Int {
        arrows.count + texts.count + shapes.count + blurs.count + highlights.count
            + spotlights.count + steps.count + layers.count + balloons.count
    }

    /// The box around everything copied (normalized): what a paste at the
    /// pointer centres on it. Points count for arrows, text and steps; rects
    /// for the rest, unturned (a turn is about the centre, so the middle holds).
    var bounds: CGRect? {
        var pts: [CGPoint] = []
        func add(_ r: CGRect) { pts += [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY)] }
        arrows.forEach   { pts += [$0.start, $0.end] + ($0.bend.map { [$0] } ?? []) }
        texts.forEach    { pts.append($0.position) }
        steps.forEach    { pts.append($0.center) }
        shapes.forEach   { add($0.rect.standardized) }
        blurs.forEach    { add($0.rect.standardized) }
        highlights.forEach { add($0.rect.standardized) }
        spotlights.forEach { add($0.rect.standardized) }
        layers.forEach   { add($0.rect.standardized) }
        balloons.forEach { add($0.rect.standardized); pts += $0.tails }
        guard let first = pts.first else { return nil }
        return pts.dropFirst().reduce(CGRect(origin: first, size: .zero)) { $0.union(CGRect(origin: $1, size: .zero)) }
    }
}

// MARK: - GrabbitDocument
//
// The NSDocument subclass that owns all model state for one editor session.
// Every mutation goes through a method here that registers its inverse with
// undoManager before making the change — giving Cmd+Z/Cmd+Shift+Z for free.
//
// The document can be in two states:
//   • Untitled (from a screen capture or "New from Clipboard") — fileURL is nil
//   • File-backed (opened from disk or saved at least once) — fileURL is set
//
// Saving always writes the fully-rendered flat image (border + annotations +
// shadow) to a PNG/JPEG/TIFF file, matching the previous behaviour.

class GrabbitDocument: NSDocument {

    // Each document gets its own private undo stack so multiple documents can
    // coexist in a single editor window with independent Cmd+Z histories.
    private lazy var _undoManager = UndoManager()
    override var undoManager: UndoManager? {
        get { _undoManager }
        set { /* always use the private per-document instance */ }
    }

    // MARK: - Model state

    /// The base image (after any crops). Starts as the captured/opened image.
    private(set) var currentImage: NSImage {
        didSet { baseImageModified = true }
    }

    /// True when `currentImage` has changed (e.g. a crop or resize, or undoing
    /// one) since it was loaded or last written back to the library, so the
    /// library knows to rewrite the base PNG on the next save. Not set by init.
    var baseImageModified = false

    /// True when the editor was opened with no image (empty state).
    private(set) var hasImage: Bool

    // Effect settings — loaded from UserDefaults on init, persisted on change.
    var borderWeight:      CGFloat
    var borderColor:       NSColor
    var borderEnabled:     Bool
    var shadowOffsetX:     CGFloat
    var shadowOffsetY:     CGFloat
    var shadowBlur:        CGFloat
    var shadowColor:       NSColor
    var shadowOpacity:     CGFloat
    var shadowEnabled:     Bool

    // Current tool defaults (also persisted).
    var arrowWeight:       CGFloat
    var arrowColor:        NSColor
    var arrowStartHead = ArrowHead(rawValue: loadString(Prefs.arrowStartHead, default: "")) ?? .none
    var arrowEndHead   = ArrowHead(rawValue: loadString(Prefs.arrowEndHead,   default: "")) ?? .open
    var arrowLineStyle = LineStyle(rawValue: loadString(Prefs.arrowLineStyle, default: "")) ?? .solid
    var textFontName:      String
    var textFontSize:      CGFloat
    var textFontColor:     NSColor
    var textOutlineColor:  NSColor
    var textOutlineWeight: CGFloat
    var shapeType:         ShapeType = .rectangle
    var shapeBorderWeight: CGFloat
    var shapeBorderColor:  NSColor
    var shapeFillColor:    NSColor
    var highlightColor:    NSColor
    var highlightOpacity:  CGFloat
    var spotlightOverlayColor:   NSColor
    var spotlightOverlayOpacity: CGFloat
    var spotlightShapeType:      ShapeType
    var stepDiameter:  CGFloat
    var stepFillColor: NSColor
    var stepTextColor: NSColor
    var balloonShapeType:    ShapeType
    var balloonFontName:     String
    var balloonFontSize:     CGFloat
    var balloonTextColor:    NSColor
    var balloonBorderWeight: CGFloat
    var balloonBorderColor:  NSColor
    var balloonFillColor:    NSColor
    var balloonOpacity:      CGFloat

    // Annotation arrays.
    private(set) var arrows:          [Arrow]          = []
    private(set) var textAnnotations: [TextAnnotation] = []
    private(set) var shapes:          [Shape]          = []
    private(set) var blurRegions:     [BlurRegion]     = []
    private(set) var highlights:      [Highlight]      = []
    private(set) var spotlights:      [Spotlight]      = []
    private(set) var stepBadges:      [StepBadge]      = []
    private(set) var imageLayers:     [ImageLayer]     = []
    private(set) var balloons:        [Balloon]        = []

    // Z-order counter — only ever incremented, never decremented.
    var zOrderCounter: Int = 0
    func nextZOrder() -> Int { zOrderCounter += 1; return zOrderCounter }

    // Simple dirty flag: set on any change, cleared once it's written to the
    // library. An undo is a change too: the disk holds the state before it.
    private(set) var isDirty: Bool = false

    override func updateChangeCount(_ change: NSDocument.ChangeType) {
        super.updateChangeCount(change)
        switch change {
        case .changeDone, .changeRedone, .changeUndone:
            isDirty = true
            onEdited?()
        case .changeCleared:
            isDirty = false
        default: break
        }
    }

    /// Called after every change, so the editor can schedule an autosave.
    var onEdited: (() -> Void)?

    /// What a library save writes: the annotation sidecar, plus the base image
    /// when its pixels changed (crop, resize, cut).
    struct SaveSnapshot {
        let annotations: GrabbitDocumentData
        let newBaseImage: CGImage?
    }

    /// Takes what a save must write and marks the document saved, or returns
    /// nil when nothing changed since the last save. Call on the main thread;
    /// the snapshot itself is safe to write from any thread.
    func takeSaveSnapshot() -> SaveSnapshot? {
        guard isDirty, hasImage else { return nil }
        let snapshot = SaveSnapshot(
            annotations: encodeAnnotations(),
            newBaseImage: baseImageModified ? pixelExactCGImage(currentImage) : nil)
        baseImageModified = false
        updateChangeCount(.changeCleared)
        return snapshot
    }

    // MARK: - Callbacks to the window controller

    /// Called after any model mutation so the overlay can redraw.
    var onAnnotationsChanged: (() -> Void)?

    /// Called after currentImage changes (crop, load).
    var onImageChanged: (() -> Void)?

    // MARK: - Init

    /// Designated init for a new document backed by an image (capture / clipboard).
    init(image: NSImage, hasImage: Bool = true) {
        self.currentImage  = image
        self.hasImage      = hasImage

        borderWeight       = CGFloat(loadDouble(Prefs.borderWeight,      default: 0))
        borderColor        = loadColor(Prefs.borderColor,                 default: .black)
        borderEnabled      = UserDefaults.standard.object(forKey: Prefs.borderEnabled) != nil
                             ? UserDefaults.standard.bool(forKey: Prefs.borderEnabled) : false
        shadowOffsetX      = CGFloat(loadDouble(Prefs.shadowX,            default: 5))
        shadowOffsetY      = CGFloat(loadDouble(Prefs.shadowY,            default: -5))
        shadowBlur         = CGFloat(loadDouble(Prefs.shadowBlur,         default: 10))
        shadowColor        = loadColor(Prefs.shadowColor,                 default: .black)
        shadowOpacity      = CGFloat(loadDouble(Prefs.shadowOpacity,      default: 0))
        shadowEnabled      = UserDefaults.standard.object(forKey: Prefs.shadowEnabled) != nil
                             ? UserDefaults.standard.bool(forKey: Prefs.shadowEnabled) : false
        arrowWeight        = CGFloat(loadDouble(Prefs.arrowWeight,        default: 2))
        arrowColor         = loadColor(Prefs.arrowColor,                  default: .systemRed)
        textFontName       = loadString(Prefs.textFontName,               default: "Helvetica-Bold")
        textFontSize       = CGFloat(loadDouble(Prefs.textFontSize,       default: 24))
        textFontColor      = loadColor(Prefs.textFontColor,               default: .white)
        textOutlineColor   = loadColor(Prefs.textOutlineColor,            default: .black)
        textOutlineWeight  = CGFloat(loadDouble(Prefs.textOutlineWeight,  default: 2))
        shapeBorderWeight  = CGFloat(loadDouble(Prefs.shapeBorderWeight,  default: 2))
        shapeBorderColor   = loadColor(Prefs.shapeBorderColor,            default: .black)
        shapeFillColor     = loadColor(Prefs.shapeFillColor,              default: .clear)
        highlightColor     = NSColor(red: 1.0, green: 0.95, blue: 0.0, alpha: 1.0)
        highlightOpacity   = 0.4
        spotlightOverlayColor   = .black
        spotlightOverlayOpacity = 0.5
        spotlightShapeType      = .rectangle
        stepDiameter  = CGFloat(loadDouble(Prefs.stepDiameter,  default: 80))
        stepFillColor = loadColor(Prefs.stepFillColor,           default: .systemBlue)
        stepTextColor = loadColor(Prefs.stepTextColor,           default: .white)
        (balloonShapeType, balloonFontName, balloonFontSize, balloonTextColor,
         balloonBorderWeight, balloonBorderColor, balloonFillColor, balloonOpacity) = Self.loadBalloonDefaults()

        super.init()
        // A freshly captured/opened image is immediately dirty — it hasn't been saved yet.
        if hasImage { updateChangeCount(.changeDone) }
    }

    /// Required by NSDocument for file-backed open. Loads the image from disk.
    override init() {
        currentImage  = NSImage(size: NSSize(width: 1, height: 1))
        hasImage      = false

        borderWeight       = CGFloat(loadDouble(Prefs.borderWeight,      default: 0))
        borderColor        = loadColor(Prefs.borderColor,                 default: .black)
        borderEnabled      = UserDefaults.standard.object(forKey: Prefs.borderEnabled) != nil
                             ? UserDefaults.standard.bool(forKey: Prefs.borderEnabled) : false
        shadowOffsetX      = CGFloat(loadDouble(Prefs.shadowX,            default: 5))
        shadowOffsetY      = CGFloat(loadDouble(Prefs.shadowY,            default: -5))
        shadowBlur         = CGFloat(loadDouble(Prefs.shadowBlur,         default: 10))
        shadowColor        = loadColor(Prefs.shadowColor,                 default: .black)
        shadowOpacity      = CGFloat(loadDouble(Prefs.shadowOpacity,      default: 0))
        shadowEnabled      = UserDefaults.standard.object(forKey: Prefs.shadowEnabled) != nil
                             ? UserDefaults.standard.bool(forKey: Prefs.shadowEnabled) : false
        arrowWeight        = CGFloat(loadDouble(Prefs.arrowWeight,        default: 2))
        arrowColor         = loadColor(Prefs.arrowColor,                  default: .systemRed)
        textFontName       = loadString(Prefs.textFontName,               default: "Helvetica-Bold")
        textFontSize       = CGFloat(loadDouble(Prefs.textFontSize,       default: 24))
        textFontColor      = loadColor(Prefs.textFontColor,               default: .white)
        textOutlineColor   = loadColor(Prefs.textOutlineColor,            default: .black)
        textOutlineWeight  = CGFloat(loadDouble(Prefs.textOutlineWeight,  default: 2))
        shapeBorderWeight  = CGFloat(loadDouble(Prefs.shapeBorderWeight,  default: 2))
        shapeBorderColor   = loadColor(Prefs.shapeBorderColor,            default: .black)
        shapeFillColor     = loadColor(Prefs.shapeFillColor,              default: .clear)
        highlightColor     = NSColor(red: 1.0, green: 0.95, blue: 0.0, alpha: 1.0)
        highlightOpacity   = 0.4
        spotlightOverlayColor   = .black
        spotlightOverlayOpacity = 0.5
        spotlightShapeType      = .rectangle
        stepDiameter  = CGFloat(loadDouble(Prefs.stepDiameter,  default: 32))
        stepFillColor = loadColor(Prefs.stepFillColor,           default: .systemBlue)
        stepTextColor = loadColor(Prefs.stepTextColor,           default: .white)
        (balloonShapeType, balloonFontName, balloonFontSize, balloonTextColor,
         balloonBorderWeight, balloonBorderColor, balloonFillColor, balloonOpacity) = Self.loadBalloonDefaults()

        super.init()
    }

    // MARK: - NSDocument overrides

    override class var autosavesInPlace: Bool { false }

    // We manage our own "unsaved changes" prompts in EditorWindowController,
    // so tell NSDocument the document can always close immediately.
    override func canClose(withDelegate delegate: Any,
                           shouldClose shouldCloseSelector: Selector?,
                           contextInfo: UnsafeMutableRawPointer?) {
        // Signal "yes, close" to the delegate without showing any sheet.
        guard let sel = shouldCloseSelector,
              let obj = delegate as? NSObject else { return }
        // The selector signature is: -(void)document:(NSDocument*)doc
        //     shouldClose:(BOOL)shouldClose contextInfo:(void*)ctx
        // We use NSInvocation via ObjC runtime to pass the bool correctly.
        let imp = obj.method(for: sel)
        typealias Fn = @convention(c) (AnyObject, Selector, AnyObject, Bool, UnsafeMutableRawPointer?) -> Void
        let fn = unsafeBitCast(imp, to: Fn.self)
        fn(obj, sel, self, true, contextInfo)
    }

    override func makeWindowControllers() {
        let wc = EditorWindowController(document: self)
        addWindowController(wc)
    }

    // MARK: Read — opening an image file from disk

    override func read(from url: URL, ofType typeName: String) throws {
        guard let image = NSImage(contentsOf: url) else {
            throw NSError(domain: NSOSStatusErrorDomain, code: unimpErr)
        }
        currentImage = image
        hasImage     = true
        // Clear any stale annotations from a previous load.
        arrows.removeAll(); textAnnotations.removeAll()
        shapes.removeAll(); blurRegions.removeAll(); highlights.removeAll()
        spotlights.removeAll(); stepBadges.removeAll(); imageLayers.removeAll()
        balloons.removeAll()
        baseImageModified = false
    }

    // MARK: Write — saving the rendered flat image

    override func write(to url: URL, ofType typeName: String) throws {
        let image = rendered()
        let w = Int(image.size.width)
        let h = Int(image.size.height)
        guard w > 0, h > 0 else {
            throw NSError(domain: NSOSStatusErrorDomain, code: unimpErr)
        }
        // Always render through a CGContext at exactly image.size pixels.
        // cgImage(forProposedRect:nil,...) can return a differently-sized CGImage
        // when the underlying image has non-72-DPI metadata (e.g. 144 DPI from a
        // Retina screen capture), causing the saved file to have wrong dimensions.
        guard let ctx = CGContext(
            data: nil, width: w, height: h,
            bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else {
            throw NSError(domain: NSOSStatusErrorDomain, code: unimpErr)
        }
        // Draw via NSGraphicsContext so NSImage renders its best representation
        // into our fixed-size context (1 pt = 1 px, no Retina scaling).
        let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: false)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = nsCtx
        image.draw(in: CGRect(x: 0, y: 0, width: w, height: h))
        NSGraphicsContext.restoreGraphicsState()

        guard let cg = ctx.makeImage() else {
            throw NSError(domain: NSOSStatusErrorDomain, code: unimpErr)
        }
        let type: UTType
        switch url.pathExtension.lowercased() {
        case "jpg", "jpeg": type = .jpeg
        case "tiff", "tif": type = .tiff
        default:            type = .png
        }
        guard let dest = CGImageDestinationCreateWithURL(
            url as CFURL, type.identifier as CFString, 1, nil) else {
            throw NSError(domain: NSOSStatusErrorDomain, code: unimpErr)
        }
        // Explicit 72 DPI so Preview interprets pixel dimensions as-is.
        let props: [CFString: Any] = [
            kCGImagePropertyDPIWidth:  72,
            kCGImagePropertyDPIHeight: 72,
        ]
        CGImageDestinationAddImage(dest, cg, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            throw NSError(domain: NSOSStatusErrorDomain, code: unimpErr)
        }
    }

    // Use a save panel that offers PNG/JPEG/TIFF.
    override func runModalSavePanel(for saveOperation: NSDocument.SaveOperationType,
                                    delegate: Any?,
                                    didSave didSaveSelector: Selector?,
                                    contextInfo: UnsafeMutableRawPointer?) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png, .jpeg, .tiff]
        panel.nameFieldStringValue = fileURL?.lastPathComponent ?? "capture.png"
        panel.isExtensionHidden = false

        guard let win = windowForSheet else {
            super.runModalSavePanel(for: saveOperation, delegate: delegate,
                                    didSave: didSaveSelector, contextInfo: contextInfo)
            return
        }

        panel.beginSheetModal(for: win) { [weak self] response in
            guard let self else { return }
            if response == .OK, let url = panel.url {
                do {
                    try self.write(to: url, ofType: url.pathExtension)
                    self.fileURL = url
                    self.updateChangeCount(.changeCleared)
                    // Notify delegate the save succeeded.
                    if let sel = didSaveSelector, let del = delegate as AnyObject? {
                        _ = del.perform(sel, with: self, with: true)
                    }
                } catch {
                    self.presentError(error)
                    if let sel = didSaveSelector, let del = delegate as AnyObject? {
                        _ = del.perform(sel, with: self, with: false)
                    }
                }
            } else {
                if let sel = didSaveSelector, let del = delegate as AnyObject? {
                    _ = del.perform(sel, with: self, with: false)
                }
            }
        }
    }

    // MARK: - Load image (replaces doLoadImage)

    /// Replace the current image and clear all annotations.
    /// Registers undo for the previous state.
    func loadImage(_ image: NSImage) {
        let prevImage       = currentImage
        let prevHasImage    = hasImage
        let prevArrows      = arrows
        let prevTexts       = textAnnotations
        let prevShapes      = shapes
        let prevBlurs       = blurRegions
        let prevHighlights  = highlights
        let prevSpotlights  = spotlights
        let prevSteps       = stepBadges
        let prevLayers      = imageLayers
        let prevBalloons    = balloons
        let prevZOrder      = zOrderCounter

        undoManager?.registerUndo(withTarget: self) { doc in
            doc.restoreFullState(
                image: prevImage, hasImage: prevHasImage,
                arrows: prevArrows, texts: prevTexts,
                shapes: prevShapes, blurs: prevBlurs,
                highlights: prevHighlights, spotlights: prevSpotlights,
                steps: prevSteps, layers: prevLayers, balloons: prevBalloons,
                zOrder: prevZOrder
            )
        }
        undoManager?.setActionName("Load Image")

        currentImage = image
        hasImage     = true
        arrows.removeAll(); textAnnotations.removeAll()
        shapes.removeAll(); blurRegions.removeAll(); highlights.removeAll()
        spotlights.removeAll(); stepBadges.removeAll(); imageLayers.removeAll()
        balloons.removeAll()
        zOrderCounter = 0
        updateChangeCount(.changeDone)
        onImageChanged?()
        onAnnotationsChanged?()
    }

    private func restoreFullState(image: NSImage, hasImage: Bool,
                                  arrows: [Arrow], texts: [TextAnnotation],
                                  shapes: [Shape], blurs: [BlurRegion],
                                  highlights: [Highlight], spotlights: [Spotlight],
                                  steps: [StepBadge], layers: [ImageLayer],
                                  balloons: [Balloon], zOrder: Int) {
        let prevImage      = currentImage
        let prevHasImage   = self.hasImage
        let prevArrows     = self.arrows
        let prevTexts      = textAnnotations
        let prevShapes     = self.shapes
        let prevBlurs      = blurRegions
        let prevHighlights = self.highlights
        let prevSpotlights = self.spotlights
        let prevSteps      = stepBadges
        let prevLayers     = imageLayers
        let prevBalloons   = self.balloons
        let prevZOrder     = zOrderCounter

        undoManager?.registerUndo(withTarget: self) { doc in
            doc.restoreFullState(
                image: prevImage, hasImage: prevHasImage,
                arrows: prevArrows, texts: prevTexts,
                shapes: prevShapes, blurs: prevBlurs,
                highlights: prevHighlights, spotlights: prevSpotlights,
                steps: prevSteps, layers: prevLayers, balloons: prevBalloons,
                zOrder: prevZOrder
            )
        }

        currentImage      = image
        self.hasImage     = hasImage
        self.arrows       = arrows
        textAnnotations   = texts
        self.shapes       = shapes
        blurRegions       = blurs
        self.highlights   = highlights
        self.spotlights   = spotlights
        self.stepBadges   = steps
        imageLayers       = layers
        self.balloons     = balloons
        zOrderCounter     = zOrder
        updateChangeCount(.changeDone)
        onImageChanged?()
        onAnnotationsChanged?()
    }

    // MARK: - Canvas: crop and extend (undoable)

    /// Border width on each side of the shown image (0 when off). Annotation
    /// coordinates are normalized to the image including it.
    var shownBorder: CGFloat { (borderEnabled && borderWeight > 0) ? borderWeight : 0 }

    /// Makes the canvas `baseRect`, in the current base image's units (origin
    /// at its bottom-left). Where it reaches past the image the new area is
    /// transparent; where it's inside, the image is cropped. Annotations stay
    /// on the same spot of the picture. One undoable action.
    func setCanvas(baseRect: CGRect, actionName: String = "Resize Canvas") {
        let size = currentImage.size
        let rect = baseRect.standardized
        guard hasImage, rect.width >= 1, rect.height >= 1,
              rect != CGRect(origin: .zero, size: size),
              let image = canvasImage(rect) else { return }
        let map = CanvasGeometry.Remap(baseSize: size, border: shownBorder, baseRect: rect)

        registerFullStateUndo(actionName)
        arrows = arrows.map { var v = $0
            v.start = map.point(v.start); v.end = map.point(v.end); v.bend = v.bend.map(map.point); return v }
        textAnnotations = textAnnotations.map { var v = $0; v.position = map.point(v.position); return v }
        shapes      = shapes.map      { var v = $0; v.rect = map.rect(v.rect); return v }
        blurRegions = blurRegions.map { var v = $0; v.rect = map.rect(v.rect); return v }
        highlights  = highlights.map  { var v = $0; v.rect = map.rect(v.rect); return v }
        spotlights  = spotlights.map  { var v = $0; v.rect = map.rect(v.rect); return v }
        stepBadges  = stepBadges.map  { var v = $0; v.center = map.point(v.center); return v }
        imageLayers = imageLayers.map { var v = $0; v.rect = map.rect(v.rect); return v }
        balloons    = balloons.map    { var v = $0; v.rect = map.rect(v.rect); v.tails = v.tails.map(map.point); return v }
        currentImage = image
        updateChangeCount(.changeDone)
        onImageChanged?()
        onAnnotationsChanged?()
    }

    /// The canvas given by where its shown edges go, normalized like the
    /// annotations: what the crop tool and the canvas handles produce.
    func setCanvas(shownRect: CGRect, actionName: String = "Resize Canvas") {
        setCanvas(baseRect: CanvasGeometry.baseRect(forShown: shownRect, baseSize: currentImage.size,
                                                     border: shownBorder, outward: false),
                  actionName: actionName)
    }

    /// Grows the canvas to include `rect` (normalized) when it reaches past the
    /// image, as when a selection is dropped over the edge. Not while undoing
    /// or redoing: those restore a canvas that already fits.
    private func growCanvas(toInclude rect: CGRect, actionName: String) {
        guard !(undoManager?.isUndoing ?? false), !(undoManager?.isRedoing ?? false),
              let shown = CanvasGeometry.shownRect(including: rect) else { return }
        setCanvas(baseRect: CanvasGeometry.baseRect(forShown: shown, baseSize: currentImage.size,
                                                    border: shownBorder, outward: true),
                  actionName: actionName)
    }

    // MARK: - Paint bucket (undoable)

    /// Fills the part of the picture around `point` (normalized like the
    /// annotations) with `color`: see `FloodFill`. Only the image itself is
    /// filled, not the annotations over it or the border. Returns false when
    /// nothing changed (a click on the border, or the area is that colour already).
    @discardableResult
    func fill(at point: CGPoint, color: NSColor, tolerance: CGFloat, global: Bool) -> Bool {
        let size = currentImage.size
        guard let (cg, x, y) = basePixel(at: point),
              let out = FloodFill.fill(cg, x: x, y: y, color: color, tolerance: tolerance, global: global)
        else { return false }

        registerFullStateUndo("Fill")
        currentImage = NSImage(cgImage: out, size: size)
        updateChangeCount(.changeDone)
        onImageChanged?()
        onAnnotationsChanged?()
        return true
    }

    /// The picture's pixels and which of them is at `point` (normalized like
    /// the annotations), counted from the top-left; nil over the border or
    /// outside the picture. What the Fill tool fills from, and its lens shows.
    func basePixel(at point: CGPoint) -> (image: CGImage, x: Int, y: Int)? {
        let size = currentImage.size
        guard hasImage, size.width > 0, size.height > 0,
              let cg = currentImage.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        // Normalized (with the border, y up) → base units → pixels (y down).
        let b = shownBorder
        let ux = point.x * (size.width + 2 * b) - b, uy = point.y * (size.height + 2 * b) - b
        guard ux >= 0, uy >= 0, ux < size.width, uy < size.height else { return nil }
        let x = min(cg.width - 1, Int(ux * CGFloat(cg.width) / size.width))
        let y = cg.height - 1 - min(cg.height - 1, Int(uy * CGFloat(cg.height) / size.height))
        return (cg, x, y)
    }

    func applyResize(to image: NSImage) {
        let prev       = currentImage
        let prevArrows = arrows
        let prevTexts  = textAnnotations
        let prevSteps  = stepBadges
        let prevBalloons = balloons

        undoManager?.registerUndo(withTarget: self) { doc in
            doc.restoreAfterResize(image: prev, arrows: prevArrows, texts: prevTexts, steps: prevSteps,
                                   balloons: prevBalloons)
        }
        undoManager?.setActionName("Resize")

        let scaleX = prev.size.width  > 0 ? image.size.width  / prev.size.width  : 1
        let scaleY = prev.size.height > 0 ? image.size.height / prev.size.height : 1
        let scale  = sqrt(scaleX * scaleY)
        if scale != 1 {
            arrows          = arrows.map { var a = $0; a.weight = max(0.5, a.weight * scale); return a }
            textAnnotations = textAnnotations.map { var t = $0
                t.fontSize      = max(1, t.fontSize      * scale)
                t.outlineWeight = max(0, t.outlineWeight * scale)
                return t
            }
            stepBadges = stepBadges.map { var s = $0; s.diameter = max(8, s.diameter * scale); return s }
            balloons = balloons.map { var b = $0
                b.fontSize     = max(1, b.fontSize * scale)
                b.borderWeight = max(0, b.borderWeight * scale)
                return b
            }
        }

        currentImage = image
        updateChangeCount(.changeDone)
        onImageChanged?()
        onAnnotationsChanged?()
    }

    /// Restores image + scaled annotations directly, without re-applying scale logic.
    /// Used exclusively as the undo target for applyResize.
    private func restoreAfterResize(image: NSImage, arrows: [Arrow], texts: [TextAnnotation],
                                    steps: [StepBadge], balloons: [Balloon]) {
        let prev       = currentImage
        let prevArrows = self.arrows
        let prevTexts  = textAnnotations
        let prevSteps  = stepBadges
        let prevBalloons = self.balloons

        undoManager?.registerUndo(withTarget: self) { doc in
            doc.restoreAfterResize(image: prev, arrows: prevArrows, texts: prevTexts, steps: prevSteps,
                                   balloons: prevBalloons)
        }

        self.arrows          = arrows
        self.textAnnotations = texts
        self.stepBadges      = steps
        self.balloons        = balloons
        currentImage         = image
        updateChangeCount(.changeDone)
        onImageChanged?()
        onAnnotationsChanged?()
    }

    // MARK: - Annotation mutations (all undoable)
    // Each method snapshots the relevant array, registers the inverse, then mutates.

    func addArrow(_ arrow: Arrow) {
        undoManager?.registerUndo(withTarget: self) { [id = arrow.id] doc in
            doc.removeArrow(id: id)
        }
        undoManager?.setActionName("Add Arrow")
        arrows.append(arrow)
        updateChangeCount(.changeDone)
        onAnnotationsChanged?()
    }

    func removeArrow(id: UUID) {
        guard let idx = arrows.firstIndex(where: { $0.id == id }) else { return }
        let arrow = arrows[idx]
        undoManager?.registerUndo(withTarget: self) { doc in
            doc.addArrow(arrow)
        }
        undoManager?.setActionName("Delete Arrow")
        arrows.remove(at: idx)
        updateChangeCount(.changeDone)
        onAnnotationsChanged?()
    }

    /// Changes any of an arrow's properties. `bend` is double-optional: leave
    /// it out to keep the bend, pass a point to bend the arrow or nil (as a
    /// `CGPoint?`) to straighten it.
    func updateArrow(id: UUID, start: CGPoint? = nil, end: CGPoint? = nil,
                     weight: CGFloat? = nil, color: NSColor? = nil, bend: CGPoint?? = nil,
                     startHead: ArrowHead? = nil, endHead: ArrowHead? = nil,
                     lineStyle: LineStyle? = nil) {
        guard let idx = arrows.firstIndex(where: { $0.id == id }) else { return }
        var a = arrows[idx]
        if let v = start     { a.start     = v }
        if let v = end       { a.end       = v }
        if let v = weight    { a.weight    = v }
        if let v = color     { a.color     = v }
        if let v = bend      { a.bend      = v }
        if let v = startHead { a.startHead = v }
        if let v = endHead   { a.endHead   = v }
        if let v = lineStyle { a.lineStyle = v }
        let name = start != nil || end != nil ? "Move Arrow" : bend != nil ? "Bend Arrow" : "Change Arrow"
        replaceArrow(a, actionName: name)
    }

    /// Puts `arrow` in place of the arrow with its id, undoably.
    private func replaceArrow(_ arrow: Arrow, actionName: String) {
        guard let idx = arrows.firstIndex(where: { $0.id == arrow.id }) else { return }
        let prev = arrows[idx]
        undoManager?.registerUndo(withTarget: self) { doc in doc.replaceArrow(prev, actionName: actionName) }
        undoManager?.setActionName(actionName)
        arrows[idx] = arrow
        updateChangeCount(.changeDone)
        onAnnotationsChanged?()
    }

    func addTextAnnotation(_ ann: TextAnnotation) {
        undoManager?.registerUndo(withTarget: self) { [id = ann.id] doc in
            doc.removeTextAnnotation(id: id)
        }
        undoManager?.setActionName("Add Text")
        textAnnotations.append(ann)
        updateChangeCount(.changeDone)
        onAnnotationsChanged?()
    }

    func removeTextAnnotation(id: UUID) {
        guard let idx = textAnnotations.firstIndex(where: { $0.id == id }) else { return }
        let ann = textAnnotations[idx]
        undoManager?.registerUndo(withTarget: self) { doc in
            doc.addTextAnnotation(ann)
        }
        undoManager?.setActionName("Delete Text")
        textAnnotations.remove(at: idx)
        updateChangeCount(.changeDone)
        onAnnotationsChanged?()
    }

    func updateTextAnnotation(id: UUID, position: CGPoint? = nil, content: String? = nil,
                               fontName: String? = nil, fontSize: CGFloat? = nil,
                               fontColor: NSColor? = nil, outlineColor: NSColor? = nil,
                               outlineWeight: CGFloat? = nil) {
        guard let idx = textAnnotations.firstIndex(where: { $0.id == id }) else { return }
        let prev = textAnnotations[idx]
        undoManager?.registerUndo(withTarget: self) { doc in
            doc.updateTextAnnotation(id: id, position: prev.position, content: prev.content,
                                     fontName: prev.fontName, fontSize: prev.fontSize,
                                     fontColor: prev.fontColor, outlineColor: prev.outlineColor,
                                     outlineWeight: prev.outlineWeight)
        }
        undoManager?.setActionName("Edit Text")
        if let v = position     { textAnnotations[idx].position     = v }
        if let v = content      { textAnnotations[idx].content      = v }
        if let v = fontName     { textAnnotations[idx].fontName     = v }
        if let v = fontSize     { textAnnotations[idx].fontSize     = v }
        if let v = fontColor    { textAnnotations[idx].fontColor    = v }
        if let v = outlineColor { textAnnotations[idx].outlineColor = v }
        if let v = outlineWeight { textAnnotations[idx].outlineWeight = v }
        updateChangeCount(.changeDone)
        onAnnotationsChanged?()
    }

    /// Makes `style` the one new text gets, and gives it to the texts in `ids`.
    func applyTextStyle(_ style: TextStyle, to ids: [UUID]) {
        textFontName      = style.fontName
        textFontSize      = CGFloat(style.fontSize)
        textFontColor     = style.fontColor.nsColor
        textOutlineColor  = style.outlineColor.nsColor
        textOutlineWeight = CGFloat(style.outlineWeight)
        savePrefs()
        for id in ids where textAnnotations.contains(where: { $0.id == id }) {
            updateTextAnnotation(id: id, fontName: textFontName, fontSize: textFontSize,
                                 fontColor: textFontColor, outlineColor: textOutlineColor,
                                 outlineWeight: textOutlineWeight)
            undoManager?.setActionName("Text Style")
        }
    }

    func addShape(_ shape: Shape) {
        undoManager?.registerUndo(withTarget: self) { [id = shape.id] doc in
            doc.removeShape(id: id)
        }
        undoManager?.setActionName("Add Shape")
        shapes.append(shape)
        updateChangeCount(.changeDone)
        onAnnotationsChanged?()
    }

    func removeShape(id: UUID) {
        guard let idx = shapes.firstIndex(where: { $0.id == id }) else { return }
        let shape = shapes[idx]
        undoManager?.registerUndo(withTarget: self) { doc in
            doc.addShape(shape)
        }
        undoManager?.setActionName("Delete Shape")
        shapes.remove(at: idx)
        updateChangeCount(.changeDone)
        onAnnotationsChanged?()
    }

    func updateShape(id: UUID, rect: CGRect? = nil, shapeType: ShapeType? = nil,
                     borderWeight: CGFloat? = nil, borderColor: NSColor? = nil,
                     fillColor: NSColor? = nil, cornerRadius: CGFloat? = nil,
                     rotation: CGFloat? = nil) {
        guard let idx = shapes.firstIndex(where: { $0.id == id }) else { return }
        let prev = shapes[idx]
        undoManager?.registerUndo(withTarget: self) { doc in
            doc.updateShape(id: id, rect: prev.rect, shapeType: prev.shapeType,
                            borderWeight: prev.borderWeight, borderColor: prev.borderColor,
                            fillColor: prev.fillColor, cornerRadius: prev.cornerRadius,
                            rotation: prev.rotation)
        }
        let onlyTurned = rotation != nil && rect == nil && shapeType == nil && borderWeight == nil
            && borderColor == nil && fillColor == nil && cornerRadius == nil
        undoManager?.setActionName(onlyTurned ? "Rotate Shape" : "Edit Shape")
        if let v = rotation     { shapes[idx].rotation     = v }
        if let v = rect         { shapes[idx].rect         = v }
        if let v = shapeType    { shapes[idx].shapeType    = v }
        if let v = borderWeight { shapes[idx].borderWeight = v }
        if let v = borderColor  { shapes[idx].borderColor  = v }
        if let v = fillColor    { shapes[idx].fillColor    = v }
        if let v = cornerRadius { shapes[idx].cornerRadius = v }
        updateChangeCount(.changeDone)
        onAnnotationsChanged?()
    }

    func addBlurRegion(_ region: BlurRegion) {
        undoManager?.registerUndo(withTarget: self) { [id = region.id] doc in
            doc.removeBlurRegion(id: id)
        }
        undoManager?.setActionName("Add Blur")
        blurRegions.append(region)
        updateChangeCount(.changeDone)
        onAnnotationsChanged?()
    }

    func removeBlurRegion(id: UUID) {
        guard let idx = blurRegions.firstIndex(where: { $0.id == id }) else { return }
        let region = blurRegions[idx]
        undoManager?.registerUndo(withTarget: self) { doc in
            doc.addBlurRegion(region)
        }
        undoManager?.setActionName("Delete Blur")
        blurRegions.remove(at: idx)
        updateChangeCount(.changeDone)
        onAnnotationsChanged?()
    }

    func updateBlurRegion(id: UUID, rect: CGRect? = nil,
                          intensity: CGFloat? = nil, style: BlurStyle? = nil) {
        guard let idx = blurRegions.firstIndex(where: { $0.id == id }) else { return }
        let prev = blurRegions[idx]
        undoManager?.registerUndo(withTarget: self) { doc in
            doc.updateBlurRegion(id: id, rect: prev.rect,
                                 intensity: prev.intensity, style: prev.style)
        }
        undoManager?.setActionName("Edit Blur")
        if let v = rect      { blurRegions[idx].rect      = v }
        if let v = intensity { blurRegions[idx].intensity = v }
        if let v = style     { blurRegions[idx].style     = v }
        updateChangeCount(.changeDone)
        onAnnotationsChanged?()
    }

    func addHighlight(_ highlight: Highlight) {
        undoManager?.registerUndo(withTarget: self) { [id = highlight.id] doc in
            doc.removeHighlight(id: id)
        }
        undoManager?.setActionName("Add Highlight")
        highlights.append(highlight)
        updateChangeCount(.changeDone)
        onAnnotationsChanged?()
    }

    func removeHighlight(id: UUID) {
        guard let idx = highlights.firstIndex(where: { $0.id == id }) else { return }
        let h = highlights[idx]
        undoManager?.registerUndo(withTarget: self) { doc in
            doc.addHighlight(h)
        }
        undoManager?.setActionName("Delete Highlight")
        highlights.remove(at: idx)
        updateChangeCount(.changeDone)
        onAnnotationsChanged?()
    }

    func updateHighlight(id: UUID, rect: CGRect? = nil,
                         color: NSColor? = nil, opacity: CGFloat? = nil) {
        guard let idx = highlights.firstIndex(where: { $0.id == id }) else { return }
        let prev = highlights[idx]
        undoManager?.registerUndo(withTarget: self) { doc in
            doc.updateHighlight(id: id, rect: prev.rect,
                                color: prev.color, opacity: prev.opacity)
        }
        undoManager?.setActionName("Edit Highlight")
        if let v = rect    { highlights[idx].rect    = v }
        if let v = color   { highlights[idx].color   = v }
        if let v = opacity { highlights[idx].opacity = v }
        updateChangeCount(.changeDone)
        onAnnotationsChanged?()
    }

    func addSpotlight(_ spotlight: Spotlight) {
        undoManager?.registerUndo(withTarget: self) { [id = spotlight.id] doc in
            doc.removeSpotlight(id: id)
        }
        undoManager?.setActionName("Add Spotlight")
        spotlights.append(spotlight)
        updateChangeCount(.changeDone)
        onAnnotationsChanged?()
    }

    func removeSpotlight(id: UUID) {
        guard let idx = spotlights.firstIndex(where: { $0.id == id }) else { return }
        let s = spotlights[idx]
        undoManager?.registerUndo(withTarget: self) { doc in
            doc.addSpotlight(s)
        }
        undoManager?.setActionName("Delete Spotlight")
        spotlights.remove(at: idx)
        updateChangeCount(.changeDone)
        onAnnotationsChanged?()
    }

    func updateSpotlight(id: UUID, rect: CGRect? = nil,
                         overlayColor: NSColor? = nil, overlayOpacity: CGFloat? = nil,
                         shapeType: ShapeType? = nil) {
        guard let idx = spotlights.firstIndex(where: { $0.id == id }) else { return }
        let prev = spotlights[idx]
        undoManager?.registerUndo(withTarget: self) { doc in
            doc.updateSpotlight(id: id, rect: prev.rect,
                                overlayColor: prev.overlayColor,
                                overlayOpacity: prev.overlayOpacity,
                                shapeType: prev.shapeType)
        }
        undoManager?.setActionName("Edit Spotlight")
        if let v = rect           { spotlights[idx].rect           = v }
        if let v = overlayColor   { spotlights[idx].overlayColor   = v }
        if let v = overlayOpacity { spotlights[idx].overlayOpacity = v }
        if let v = shapeType      { spotlights[idx].shapeType      = v }
        updateChangeCount(.changeDone)
        onAnnotationsChanged?()
    }

    func addStepBadge(_ badge: StepBadge) {
        undoManager?.registerUndo(withTarget: self) { [id = badge.id] doc in
            doc.removeStepBadge(id: id)
        }
        undoManager?.setActionName("Add Step")
        stepBadges.append(badge)
        updateChangeCount(.changeDone)
        onAnnotationsChanged?()
    }

    func removeStepBadge(id: UUID) {
        guard let idx = stepBadges.firstIndex(where: { $0.id == id }) else { return }
        let badge = stepBadges[idx]
        undoManager?.registerUndo(withTarget: self) { doc in
            doc.addStepBadge(badge)
        }
        undoManager?.setActionName("Delete Step")
        stepBadges.remove(at: idx)
        updateChangeCount(.changeDone)
        onAnnotationsChanged?()
    }

    func updateStepBadge(id: UUID, center: CGPoint? = nil, number: Int? = nil,
                          diameter: CGFloat? = nil, fillColor: NSColor? = nil,
                          textColor: NSColor? = nil) {
        guard let idx = stepBadges.firstIndex(where: { $0.id == id }) else { return }
        let prev = stepBadges[idx]
        undoManager?.registerUndo(withTarget: self) { doc in
            doc.updateStepBadge(id: id, center: prev.center, number: prev.number,
                                 diameter: prev.diameter, fillColor: prev.fillColor,
                                 textColor: prev.textColor)
        }
        undoManager?.setActionName("Edit Step")
        if let v = center    { stepBadges[idx].center    = v }
        if let v = number    { stepBadges[idx].number    = v }
        if let v = diameter  { stepBadges[idx].diameter  = v }
        if let v = fillColor { stepBadges[idx].fillColor = v }
        if let v = textColor { stepBadges[idx].textColor = v }
        updateChangeCount(.changeDone)
        onAnnotationsChanged?()
    }

    func addImageLayer(_ layer: ImageLayer) {
        undoManager?.registerUndo(withTarget: self) { [id = layer.id] doc in
            doc.removeImageLayer(id: id)
        }
        undoManager?.setActionName("Paste Layer")
        imageLayers.append(layer)
        updateChangeCount(.changeDone)
        onAnnotationsChanged?()
        growCanvas(toInclude: shownBounds(of: layer), actionName: "Paste Layer")
    }

    func removeImageLayer(id: UUID) {
        guard let idx = imageLayers.firstIndex(where: { $0.id == id }) else { return }
        let layer = imageLayers[idx]
        undoManager?.registerUndo(withTarget: self) { doc in
            doc.addImageLayer(layer)
        }
        undoManager?.setActionName("Delete Layer")
        imageLayers.remove(at: idx)
        updateChangeCount(.changeDone)
        onAnnotationsChanged?()
    }

    func updateImageLayer(id: UUID, rect: CGRect? = nil, rotation: CGFloat? = nil) {
        guard let idx = imageLayers.firstIndex(where: { $0.id == id }) else { return }
        let prev = imageLayers[idx]
        undoManager?.registerUndo(withTarget: self) { doc in
            doc.updateImageLayer(id: id, rect: prev.rect, rotation: prev.rotation)
        }
        let name = rect == nil && rotation != nil ? "Rotate Layer" : "Move Layer"
        undoManager?.setActionName(name)
        if let rect { imageLayers[idx].rect = rect }
        if let rotation { imageLayers[idx].rotation = rotation }
        updateChangeCount(.changeDone)
        onAnnotationsChanged?()
        growCanvas(toInclude: shownBounds(of: imageLayers[idx]), actionName: name)
    }

    /// The normalized box a layer covers on the picture, turned or not.
    private func shownBounds(of layer: ImageLayer) -> CGRect {
        guard layer.rotation != 0 else { return layer.rect }
        // Turn in image units, where x and y have the same scale.
        let sw = currentImage.size.width + 2 * shownBorder, sh = currentImage.size.height + 2 * shownBorder
        let r = layer.rect
        let b = Rotation.bounds(of: CGRect(x: r.minX * sw, y: r.minY * sh, width: r.width * sw, height: r.height * sh),
                                rotatedBy: layer.rotation)
        return CGRect(x: b.minX / sw, y: b.minY / sh, width: b.width / sw, height: b.height / sh)
    }

    func addBalloon(_ balloon: Balloon) {
        undoManager?.registerUndo(withTarget: self) { [id = balloon.id] doc in
            doc.removeBalloon(id: id)
        }
        undoManager?.setActionName("Add Balloon")
        balloons.append(balloon)
        updateChangeCount(.changeDone)
        onAnnotationsChanged?()
    }

    func removeBalloon(id: UUID) {
        guard let idx = balloons.firstIndex(where: { $0.id == id }) else { return }
        let balloon = balloons[idx]
        undoManager?.registerUndo(withTarget: self) { doc in
            doc.addBalloon(balloon)
        }
        undoManager?.setActionName("Delete Balloon")
        balloons.remove(at: idx)
        updateChangeCount(.changeDone)
        onAnnotationsChanged?()
    }

    func updateBalloon(id: UUID, rect: CGRect? = nil, shapeType: ShapeType? = nil,
                       tails: [CGPoint]? = nil, text: String? = nil,
                       fontName: String? = nil, fontSize: CGFloat? = nil, textColor: NSColor? = nil,
                       borderWeight: CGFloat? = nil, borderColor: NSColor? = nil,
                       fillColor: NSColor? = nil, opacity: CGFloat? = nil,
                       rotation: CGFloat? = nil, actionName: String = "Edit Balloon") {
        guard let idx = balloons.firstIndex(where: { $0.id == id }) else { return }
        let prev = balloons[idx]
        undoManager?.registerUndo(withTarget: self) { doc in
            doc.updateBalloon(id: id, rect: prev.rect, shapeType: prev.shapeType, tails: prev.tails,
                              text: prev.text, fontName: prev.fontName, fontSize: prev.fontSize,
                              textColor: prev.textColor, borderWeight: prev.borderWeight,
                              borderColor: prev.borderColor, fillColor: prev.fillColor,
                              opacity: prev.opacity, rotation: prev.rotation, actionName: actionName)
        }
        undoManager?.setActionName(actionName)
        if let v = rotation     { balloons[idx].rotation     = v }
        if let v = rect         { balloons[idx].rect         = v }
        if let v = shapeType    { balloons[idx].shapeType    = v }
        if let v = tails        { balloons[idx].tails        = v }
        if let v = text         { balloons[idx].text         = v }
        if let v = fontName     { balloons[idx].fontName     = v }
        if let v = fontSize     { balloons[idx].fontSize     = v }
        if let v = textColor    { balloons[idx].textColor    = v }
        if let v = borderWeight { balloons[idx].borderWeight = v }
        if let v = borderColor  { balloons[idx].borderColor  = v }
        if let v = fillColor    { balloons[idx].fillColor    = v }
        if let v = opacity      { balloons[idx].opacity      = v }
        updateChangeCount(.changeDone)
        onAnnotationsChanged?()
    }

    /// "Cut": clears `normRect` of the base image to transparent and adds the
    /// lifted pixels as `layer`, as one undoable action.
    func cutRegion(_ normRect: CGRect, toLayer layer: ImageLayer) {
        guard let cleared = baseImage(clearing: normRect) else { addImageLayer(layer); return }
        registerFullStateUndo("Cut Selection")
        currentImage = cleared
        imageLayers.append(layer)
        updateChangeCount(.changeDone)
        onImageChanged?()
        onAnnotationsChanged?()
        growCanvas(toInclude: shownBounds(of: layer), actionName: "Cut Selection")
    }

    /// The given annotations / layers as a clipboard snapshot.
    func clipboard(for ids: Set<UUID>) -> AnnotationClipboard {
        var c = AnnotationClipboard()
        c.arrows     = arrows.filter          { ids.contains($0.id) }
        c.texts      = textAnnotations.filter { ids.contains($0.id) }
        c.shapes     = shapes.filter          { ids.contains($0.id) }
        c.blurs      = blurRegions.filter     { ids.contains($0.id) }
        c.highlights = highlights.filter      { ids.contains($0.id) }
        c.spotlights = spotlights.filter      { ids.contains($0.id) }
        c.steps      = stepBadges.filter      { ids.contains($0.id) }
        c.layers     = imageLayers.filter     { ids.contains($0.id) }
        c.balloons   = balloons.filter        { ids.contains($0.id) }
        return c
    }

    /// Adds copies of the clipboard's items, moved by `offset` (normalized),
    /// with new ids, on top of everything but in their original relative
    /// order — one undoable "Paste". Returns the new items' ids.
    @discardableResult
    func paste(_ c: AnnotationClipboard, offset: CGVector) -> Set<UUID> {
        guard c.count > 0 else { return [] }
        registerFullStateUndo("Paste")
        // New z-orders, on top of everything, in the copied items' original order.
        var oldZ: [(id: UUID, z: Int)] = []
        c.arrows.forEach     { oldZ.append(($0.id, $0.zOrder)) }
        c.texts.forEach      { oldZ.append(($0.id, $0.zOrder)) }
        c.shapes.forEach     { oldZ.append(($0.id, $0.zOrder)) }
        c.blurs.forEach      { oldZ.append(($0.id, $0.zOrder)) }
        c.highlights.forEach { oldZ.append(($0.id, $0.zOrder)) }
        c.spotlights.forEach { oldZ.append(($0.id, $0.zOrder)) }
        c.steps.forEach      { oldZ.append(($0.id, $0.zOrder)) }
        c.layers.forEach     { oldZ.append(($0.id, $0.zOrder)) }
        c.balloons.forEach   { oldZ.append(($0.id, $0.zOrder)) }
        var newZ: [UUID: Int] = [:]
        for entry in oldZ.sorted(by: { $0.z < $1.z }) { newZ[entry.id] = nextZOrder() }

        var ids = Set<UUID>()
        func moved(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x + offset.dx, y: p.y + offset.dy) }
        func moved(_ r: CGRect) -> CGRect { r.offsetBy(dx: offset.dx, dy: offset.dy) }
        /// A copy with a fresh id and its new z-order (`zOrder` set by the caller's closure).
        func fresh(_ oldID: UUID, _ make: (UUID, Int) -> Void) {
            let id = UUID(); ids.insert(id); make(id, newZ[oldID] ?? nextZOrder())
        }
        for x in c.arrows {
            fresh(x.id) { id, z in var a = x; a.id = id; a.zOrder = z
                a.start = moved(a.start); a.end = moved(a.end); a.bend = a.bend.map(moved); arrows.append(a) }
        }
        for x in c.texts {
            fresh(x.id) { id, z in var t = x; t.id = id; t.zOrder = z
                t.position = moved(t.position); textAnnotations.append(t) }
        }
        for x in c.shapes {
            fresh(x.id) { id, z in var v = x; v.id = id; v.zOrder = z; v.rect = moved(v.rect); shapes.append(v) }
        }
        for x in c.blurs {
            fresh(x.id) { id, z in var v = x; v.id = id; v.zOrder = z; v.rect = moved(v.rect); blurRegions.append(v) }
        }
        for x in c.highlights {
            fresh(x.id) { id, z in var v = x; v.id = id; v.zOrder = z; v.rect = moved(v.rect); highlights.append(v) }
        }
        for x in c.spotlights {
            fresh(x.id) { id, z in var v = x; v.id = id; v.zOrder = z; v.rect = moved(v.rect); spotlights.append(v) }
        }
        for x in c.steps {
            fresh(x.id) { id, z in var v = x; v.id = id; v.zOrder = z; v.center = moved(v.center); stepBadges.append(v) }
        }
        for x in c.layers {
            fresh(x.id) { id, z in var v = x; v.id = id; v.zOrder = z; v.rect = moved(v.rect); imageLayers.append(v) }
        }
        for x in c.balloons {
            fresh(x.id) { id, z in var v = x; v.id = id; v.zOrder = z; v.rect = moved(v.rect)
                v.tails = v.tails.map(moved); balloons.append(v) }
        }
        updateChangeCount(.changeDone)
        onAnnotationsChanged?()
        // Pasted image layers grow the canvas like a dropped selection.
        let pastedLayers = c.layers.map { var l = $0; l.rect = moved(l.rect); return shownBounds(of: l) }
        if let first = pastedLayers.first {
            growCanvas(toInclude: pastedLayers.dropFirst().reduce(first) { $0.union($1) }, actionName: "Paste")
        }
        return ids
    }

    /// Removes any mix of annotations / layers as one undoable action.
    func removeAnnotations(ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        registerFullStateUndo("Delete")
        removeAll(ids)
        updateChangeCount(.changeDone)
        onAnnotationsChanged?()
    }

    // MARK: - Flatten (undoable, in place)

    var allAnnotationIDs: Set<UUID> { Set(allZOrderPairs().map(\.id)) }

    /// "Merge Selected into Layer": merges the given items, in z-order, into a single
    /// image layer cropped to their visible pixels, placed at the topmost
    /// merged item's z-order so the stacking relative to other items is kept.
    /// Returns the new layer's id, or nil if nothing visible was merged.
    @discardableResult
    func mergeIntoLayer(ids: Set<UUID>, displayWidth: CGFloat) -> UUID? {
        let pairs = allZOrderPairs().filter { ids.contains($0.id) }
        guard let topZ = pairs.map(\.z).max(),
              let (image, rect) = renderedLayer(only: ids, displayWidth: displayWidth)
        else { return nil }
        registerFullStateUndo("Merge into Layer")
        removeAll(ids)
        let layer = ImageLayer(zOrder: topZ, rect: rect, image: image)
        imageLayers.append(layer)
        updateChangeCount(.changeDone)
        onAnnotationsChanged?()
        return layer.id
    }

    /// "Flatten Selected" / "Flatten All": bakes the given items into the base image,
    /// in z-order, and removes them. Remaining items stay editable on top.
    func bakeIntoBase(ids: Set<UUID>, displayWidth: CGFloat) {
        guard !ids.isEmpty else { return }
        let baked = bakedBaseImage(only: ids, displayWidth: displayWidth)
        registerFullStateUndo(ids == allAnnotationIDs ? "Flatten All" : "Flatten Selected")
        currentImage = baked
        removeAll(ids)
        updateChangeCount(.changeDone)
        onImageChanged?()
        onAnnotationsChanged?()
    }

    /// Registers an undo that restores the complete current image + annotation
    /// state — simplest correct inverse for multi-item operations.
    private func registerFullStateUndo(_ actionName: String) {
        let image = currentImage, has = hasImage
        let a = arrows, t = textAnnotations, sh = shapes, b = blurRegions
        let h = highlights, sp = spotlights, st = stepBadges, l = imageLayers
        let bl = balloons
        let z = zOrderCounter
        undoManager?.registerUndo(withTarget: self) { doc in
            doc.restoreFullState(image: image, hasImage: has, arrows: a, texts: t,
                                 shapes: sh, blurs: b, highlights: h, spotlights: sp,
                                 steps: st, layers: l, balloons: bl, zOrder: z)
        }
        undoManager?.setActionName(actionName)
    }

    private func removeAll(_ ids: Set<UUID>) {
        arrows.removeAll          { ids.contains($0.id) }
        textAnnotations.removeAll { ids.contains($0.id) }
        shapes.removeAll          { ids.contains($0.id) }
        blurRegions.removeAll     { ids.contains($0.id) }
        highlights.removeAll      { ids.contains($0.id) }
        spotlights.removeAll      { ids.contains($0.id) }
        stepBadges.removeAll      { ids.contains($0.id) }
        imageLayers.removeAll     { ids.contains($0.id) }
        balloons.removeAll        { ids.contains($0.id) }
    }

    // MARK: - Z-order mutations (undoable)

    func setZOrders(_ pairs: [(id: UUID, z: Int)]) {
        // Snapshot current z-orders for undo.
        let prev = allZOrderPairs()
        undoManager?.registerUndo(withTarget: self) { doc in
            doc.setZOrders(prev)
        }
        undoManager?.setActionName("Arrange")
        for pair in pairs {
            applyZOrder(pair.z, for: pair.id)
        }
        updateChangeCount(.changeDone)
        onAnnotationsChanged?()
    }

    func allZOrderPairs() -> [(id: UUID, z: Int)] {
        var all: [(UUID, Int)] = []
        arrows.forEach          { all.append(($0.id, $0.zOrder)) }
        textAnnotations.forEach { all.append(($0.id, $0.zOrder)) }
        shapes.forEach          { all.append(($0.id, $0.zOrder)) }
        blurRegions.forEach     { all.append(($0.id, $0.zOrder)) }
        highlights.forEach      { all.append(($0.id, $0.zOrder)) }
        spotlights.forEach      { all.append(($0.id, $0.zOrder)) }
        stepBadges.forEach      { all.append(($0.id, $0.zOrder)) }
        imageLayers.forEach     { all.append(($0.id, $0.zOrder)) }
        balloons.forEach        { all.append(($0.id, $0.zOrder)) }
        return all.sorted { $0.1 < $1.1 }
    }

    private func applyZOrder(_ z: Int, for id: UUID) {
        if let i = arrows.firstIndex(where: { $0.id == id })          { arrows[i].zOrder = z }
        if let i = textAnnotations.firstIndex(where: { $0.id == id }) { textAnnotations[i].zOrder = z }
        if let i = shapes.firstIndex(where: { $0.id == id })          { shapes[i].zOrder = z }
        if let i = blurRegions.firstIndex(where: { $0.id == id })     { blurRegions[i].zOrder = z }
        if let i = highlights.firstIndex(where: { $0.id == id })      { highlights[i].zOrder = z }
        if let i = spotlights.firstIndex(where: { $0.id == id })      { spotlights[i].zOrder = z }
        if let i = stepBadges.firstIndex(where: { $0.id == id })      { stepBadges[i].zOrder = z }
        if let i = imageLayers.firstIndex(where: { $0.id == id })     { imageLayers[i].zOrder = z }
        if let i = balloons.firstIndex(where: { $0.id == id })        { balloons[i].zOrder = z }
    }

    // MARK: - Preferences persistence

    func savePrefs() {
        saveDouble(Double(borderWeight),      key: Prefs.borderWeight)
        saveColor(borderColor,                key: Prefs.borderColor)
        UserDefaults.standard.set(borderEnabled, forKey: Prefs.borderEnabled)
        saveDouble(Double(shadowOffsetX),     key: Prefs.shadowX)
        saveDouble(Double(shadowOffsetY),     key: Prefs.shadowY)
        saveDouble(Double(shadowBlur),        key: Prefs.shadowBlur)
        saveColor(shadowColor,                key: Prefs.shadowColor)
        saveDouble(Double(shadowOpacity),     key: Prefs.shadowOpacity)
        UserDefaults.standard.set(shadowEnabled, forKey: Prefs.shadowEnabled)
        saveDouble(Double(arrowWeight),       key: Prefs.arrowWeight)
        saveColor(arrowColor,                 key: Prefs.arrowColor)
        saveString(arrowStartHead.rawValue,   key: Prefs.arrowStartHead)
        saveString(arrowEndHead.rawValue,     key: Prefs.arrowEndHead)
        saveString(arrowLineStyle.rawValue,   key: Prefs.arrowLineStyle)
        saveString(textFontName,              key: Prefs.textFontName)
        saveDouble(Double(textFontSize),      key: Prefs.textFontSize)
        saveColor(textFontColor,              key: Prefs.textFontColor)
        saveColor(textOutlineColor,           key: Prefs.textOutlineColor)
        saveDouble(Double(textOutlineWeight), key: Prefs.textOutlineWeight)
        saveDouble(Double(shapeBorderWeight), key: Prefs.shapeBorderWeight)
        saveColor(shapeBorderColor,           key: Prefs.shapeBorderColor)
        saveColor(shapeFillColor,             key: Prefs.shapeFillColor)
        saveDouble(Double(stepDiameter),      key: Prefs.stepDiameter)
        saveColor(stepFillColor,              key: Prefs.stepFillColor)
        saveColor(stepTextColor,              key: Prefs.stepTextColor)
        saveString(CodableShapeType(balloonShapeType).rawValue, key: Prefs.balloonShapeType)
        saveString(balloonFontName,           key: Prefs.balloonFontName)
        saveDouble(Double(balloonFontSize),   key: Prefs.balloonFontSize)
        saveColor(balloonTextColor,           key: Prefs.balloonTextColor)
        saveDouble(Double(balloonBorderWeight), key: Prefs.balloonBorderWeight)
        saveColor(balloonBorderColor,         key: Prefs.balloonBorderColor)
        saveColor(balloonFillColor,           key: Prefs.balloonFillColor)
        saveDouble(Double(balloonOpacity),    key: Prefs.balloonOpacity)
    }

    private static func loadBalloonDefaults() -> (ShapeType, String, CGFloat, NSColor,
                                                   CGFloat, NSColor, NSColor, CGFloat) {
        let shape = CodableShapeType(rawValue: loadString(Prefs.balloonShapeType, default: ""))?.shapeType
            ?? .roundedRectangle
        return (shape,
                loadString(Prefs.balloonFontName, default: "Helvetica"),
                CGFloat(loadDouble(Prefs.balloonFontSize, default: 24)),
                loadColor(Prefs.balloonTextColor, default: .black),
                CGFloat(loadDouble(Prefs.balloonBorderWeight, default: 2)),
                loadColor(Prefs.balloonBorderColor, default: .systemRed),
                loadColor(Prefs.balloonFillColor, default: .white),
                CGFloat(loadDouble(Prefs.balloonOpacity, default: 1)))
    }

    // MARK: - Apply saved annotation data (bypasses undo stack)

    func applyAnnotations(_ data: GrabbitDocumentData) {
        borderWeight  = CGFloat(data.borderWeight)
        borderColor   = data.borderColor.nsColor
        borderEnabled = data.borderEnabled
        shadowOffsetX = CGFloat(data.shadowOffsetX)
        shadowOffsetY = CGFloat(data.shadowOffsetY)
        shadowBlur    = CGFloat(data.shadowBlur)
        shadowColor   = data.shadowColor.nsColor
        shadowOpacity = CGFloat(data.shadowOpacity)
        shadowEnabled = data.shadowEnabled

        arrowWeight       = CGFloat(data.arrowWeight)
        arrowColor        = data.arrowColor.nsColor
        textFontName      = data.textFontName
        textFontSize      = CGFloat(data.textFontSize)
        textFontColor     = data.textFontColor.nsColor
        textOutlineColor  = data.textOutlineColor.nsColor
        textOutlineWeight = CGFloat(data.textOutlineWeight)
        shapeBorderWeight = CGFloat(data.shapeBorderWeight)
        shapeBorderColor  = data.shapeBorderColor.nsColor
        shapeFillColor    = data.shapeFillColor.nsColor
        highlightColor    = data.highlightColor.nsColor
        highlightOpacity  = CGFloat(data.highlightOpacity)
        spotlightOverlayColor   = data.spotlightOverlayColor.nsColor
        spotlightOverlayOpacity = CGFloat(data.spotlightOverlayOpacity)
        spotlightShapeType      = data.spotlightShapeType.shapeType
        stepDiameter  = CGFloat(data.stepDiameter)
        stepFillColor = data.stepFillColor.nsColor
        stepTextColor = data.stepTextColor.nsColor

        arrows          = data.arrows.map          { $0.arrow }
        textAnnotations = data.textAnnotations.map { $0.textAnnotation }
        shapes          = data.shapes.map          { $0.shape }
        blurRegions     = data.blurRegions.map     { $0.blurRegion }
        highlights      = data.highlights.map      { $0.highlight }
        spotlights      = data.spotlights.map      { $0.spotlight }
        stepBadges      = data.stepBadges.map      { $0.stepBadge }
        imageLayers     = (data.imageLayers ?? []).compactMap { $0.imageLayer }
        balloons        = (data.balloons ?? []).map { $0.balloon }
        zOrderCounter   = data.zOrderCounter

        isDirty = false
    }
}
