import AppKit
import Carbon.HIToolbox
import ImageIO
import UniformTypeIdentifiers
import Vision

// MARK: - EditorWindowController

class EditorWindowController: NSWindowController, NSWindowDelegate, NSMenuItemValidation, NSTextFieldDelegate {

    // Shared single-window instance; set in init, cleared on close.
    static weak var shared: EditorWindowController?

    // MARK: Document
    var grabbitDocument: GrabbitDocument

    // MARK: Library (multi-document strip)
    var libraryDocuments:    [GrabbitDocument]  = []
    var libraryEntries:      [LibraryEntry]     = []
    var currentLibraryIndex: Int                = -1
    /// The pending autosave (see `scheduleAutosave`).
    var autosaveWork: DispatchWorkItem?
    var thumbCells:          [LibraryThumbCell] = []
    var selectedIndices:     Set<Int>           = []
    var thumbStack:                 NSStackView!
    var thumbScroll:                NSScrollView!
    var thumbStripHeightConstraint: NSLayoutConstraint!
    private var footerResizeHandle: FooterResizeHandle!

    // MARK: Views
    var captureView:             NSImageView!
    var annotationOverlay:       AnnotationOverlay!
    private var canvas:          CanvasView!
    private var sidebar:         TabbedEditorSidebar!
    private var arrowToolButton:     NSButton!
    private var textToolButton:      NSButton!
    private var shapeToolButton:     NSButton!
    private var blurToolButton:      NSButton!
    private var highlightToolButton: NSButton!
    private var fillToolButton:      NSButton!
    private var spotlightToolButton: NSButton!
    private var stepToolButton:      NSButton!
    private var balloonToolButton:   NSButton!
    var zoomScroll:      NSScrollView!
    private var zoomLabel:       NSTextField!
    private var cropToolButton:   NSButton!
    private var resizeToolButton: NSButton!
    private var ocrToolButton:    NSButton!
    private var selectToolButton: NSButton!
    /// The most recent region copy, so ⌘V can paste it at its original position
    /// (offset slightly) and without a PNG round-trip through the pasteboard.
    /// `source` is the document it came from: its rect is normalized to that
    /// document's image, so it only means the same place in the same document.
    private var lastRegionCopy: (image: CGImage, rect: CGRect, changeCount: Int, source: ObjectIdentifier)?
    /// The most recent copy of annotations / layers (⌘C with items selected),
    /// pasted back as real objects while the pasteboard still holds that copy.
    /// `pastes` counts pastes so each one lands a step further along. Only into
    /// the `source` document: other documents get the picture as a layer.
    private var lastItemsCopy: (items: AnnotationClipboard, changeCount: Int, pastes: Int, source: ObjectIdentifier)?
    var cropOverlay:              CropOverlayView!
    /// Handles around the image for growing / cropping the canvas.
    var canvasHandles:            CanvasHandlesView!
    /// The Fill tool's magnifier, and where over the overlay it was last shown.
    private var loupe:                LoupeView!
    private var loupePoint:           CGPoint?
    /// Whether the Fill tool shows the lens (Z switches it).
    private var fillLensOn = UserDefaults.standard.bool(forKey: Prefs.fillLens)
    private var placeholderLabel: NSTextField!

    private var borderWeightSlider:      NSSlider!;  private var borderWeightLabel:      NSTextField!
    private var borderColorWell:         NSColorWell!
    private var shadowXSlider:           NSSlider!;  private var shadowXLabel:           NSTextField!
    private var shadowYSlider:           NSSlider!;  private var shadowYLabel:           NSTextField!
    private var shadowBlurSlider:        NSSlider!;  private var shadowBlurLabel:        NSTextField!
    private var shadowColorWell:         NSColorWell!
    private var shadowOpacitySlider:     NSSlider!;  private var shadowOpacityLabel:     NSTextField!
    private var borderToggle:            NSButton!
    private var shadowToggle:            NSButton!
    private var arrowWeightSlider:       NSSlider!;  private var arrowWeightLabel:       NSTextField!
    private var arrowColorWell:          NSColorWell!
    private var arrowStartPopup:         NSPopUpButton!
    private var arrowLinePopup:          NSPopUpButton!
    private var arrowEndPopup:           NSPopUpButton!
    private var arrowStylesPanel:        StyleSwatchPanel!
    private var arrowStyleAtSelect:      (id: UUID, style: ArrowStyle)?
    private var textFontPopup:           NSPopUpButton!
    private var textFontSizeSlider:      NSSlider!;  private var textFontSizeLabel:      NSTextField!
    private var textFontColorWell:       NSColorWell!
    private var textOutlineColorWell:    NSColorWell!
    private var textOutlineWeightSlider: NSSlider!;  private var textOutlineWeightLabel: NSTextField!
    private var shapeTypePicker:         NSSegmentedControl!
    private var shapeBorderWeightSlider: NSSlider!;  private var shapeBorderWeightLabel: NSTextField!
    private var shapeBorderColorWell:    NSColorWell!
    private var shapeFillColorWell:      NSColorWell!
    private var blurIntensitySlider:     NSSlider!;  private var blurIntensityLabel:     NSTextField!
    private var blurStylePopup:          NSPopUpButton!
    private var fillColorWell:               NSColorWell!
    private var fillToleranceSlider:         NSSlider!;  private var fillToleranceLabel:         NSTextField!
    private var fillGlobalToggle:            NSButton!
    private var fillStylesPanel:             StyleSwatchPanel!
    private var textStylesPanel:             StyleSwatchPanel!
    /// Fill tool settings, app-wide (they don't belong to an image).
    private var fillColor     = loadColor(Prefs.fillColor, default: .white)
    private var fillTolerance = CGFloat(loadDouble(Prefs.fillTolerance, default: 0.1))
    private var fillGlobal    = UserDefaults.standard.bool(forKey: Prefs.fillGlobal)
    private var highlightColorWell:          NSColorWell!
    private var highlightOpacitySlider:      NSSlider!;  private var highlightOpacityLabel:      NSTextField!
    private var spotlightShapePopup:         NSPopUpButton!
    private var spotlightOverlayColorWell:   NSColorWell!
    private var spotlightOpacitySlider:      NSSlider!;  private var spotlightOpacityLabel:      NSTextField!
    private var stepDiameterSlider:          NSSlider!;  private var stepDiameterLabel:          NSTextField!
    private var stepFillColorWell:           NSColorWell!
    private var stepTextColorWell:           NSColorWell!
    private var stepNumberField:             NSTextField!
    private var balloonShapePicker:          NSSegmentedControl!
    private var shapeStylesPanel:   StyleSwatchPanel!
    private var balloonStylesPanel: StyleSwatchPanel!
    /// The selected shape / balloon and its style when it was selected, so a
    /// restyle can be noted as a recently used style once it's deselected.
    private var shapeStyleAtSelect:   (id: UUID, style: ShapeStyle)?
    private var balloonStyleAtSelect: (id: UUID, style: BalloonStyle)?
    private var textStyleAtSelect:    (id: UUID, style: TextStyle)?
    private var balloonFontPopup:            NSPopUpButton!
    private var balloonFontSizeSlider:       NSSlider!;  private var balloonFontSizeLabel:       NSTextField!
    private var balloonTextColorWell:        NSColorWell!
    private var balloonBorderWeightSlider:   NSSlider!;  private var balloonBorderWeightLabel:   NSTextField!
    private var balloonBorderColorWell:      NSColorWell!
    private var balloonFillColorWell:        NSColorWell!
    private var balloonOpacitySlider:        NSSlider!;  private var balloonOpacityLabel:        NSTextField!

    /// Fonts offered for balloon text (same set as the Text tool).
    private static let balloonFontNames = [
        "Helvetica-Bold", "Helvetica", "Arial-BoldMT", "ArialMT",
        "Courier-Bold", "Courier", "TimesNewRomanPS-BoldMT",
        "TimesNewRomanPSMT", "Georgia-Bold", "Georgia",
        "Menlo-Bold", "Menlo-Regular", "Monaco"]

    private var toolMode: ToolMode = .none
    private var toolShortcuts = ToolShortcutsConfig.load()
    private var toolShortcutMonitor: Any?
    var hasAppliedInitialZoom = false

    // MARK: - Show helpers (used by CaptureSession / AppDelegate)

    /// Opens (or raises) the shared editor and loads existing library items.
    /// Called when the user selects "Open Editor" with no pending capture.
    static func showEmpty() {
        if let editor = shared {
            editor.window?.makeKeyAndOrderFront(nil)
            activateApp()
            return
        }
        let doc = GrabbitDocument(image: NSImage(size: NSSize(width: 1, height: 1)),
                                  hasImage: false)
        NSDocumentController.shared.addDocument(doc)
        doc.makeWindowControllers()
        doc.showWindows()
        shared?.loadExistingLibraryItems()
        if let idx = shared?.libraryDocuments.indices.last {
            shared?.switchToEntry(at: idx)
        }
        activateApp()
    }

    /// Creates the shared editor for a brand-new capture (the first one this session).
    /// `firstDoc` is the GrabbitDocument already created for the capture.
    /// `libraryURL` is where the PNG was written (nil if saving failed).
    static func showWithLibrary(firstDoc: GrabbitDocument, libraryURL: URL?) {
        NSDocumentController.shared.addDocument(firstDoc)
        firstDoc.makeWindowControllers()   // sets shared = self in init
        firstDoc.showWindows()
        let excluded: Set<URL> = libraryURL.map { [$0] } ?? []
        shared?.loadExistingLibraryItems(excluding: excluded)
        shared?.addLibraryEntry(document: firstDoc, libraryURL: libraryURL, capturedAt: Date())
    }

    static func activateApp() {
        NSApp.setActivationPolicy(.regular)
        let other = NSWorkspace.shared.runningApplications.first(where: {
            $0.bundleIdentifier != Bundle.main.bundleIdentifier &&
            $0.activationPolicy == .regular &&
            $0 != NSRunningApplication.current
        }) ?? NSWorkspace.shared.runningApplications.first(where: {
            $0.bundleIdentifier == "com.apple.finder"
        })
        other?.activate(options: [])
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    // MARK: - Init

    init(document: GrabbitDocument) {
        self.grabbitDocument = document

        // ── Window ──────────────────────────────────────────────────────────────
        let screen = NSScreen.main ?? NSScreen.screens[0]
        let visible = screen.visibleFrame
        let w = min(visible.width  * 0.70, 1400)
        let h = min(visible.height * 0.70,  900)
        let x = visible.minX + (visible.width  - w) / 2
        let y = visible.minY + (visible.height - h) / 2
        let initialFrame = NSRect(x: x, y: y, width: w, height: h)

        let win = NSWindow(
            contentRect: initialFrame,
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered, defer: false)
        win.title = "Grabbit"
        win.setFrame(initialFrame, display: false)
        win.minSize = NSSize(width: 600, height: 400)

        // ── Image view + overlay ─────────────────────────────────────────────────
        let iv = CheckeredImageView()
        iv.image = document.currentImage
        iv.imageScaling = .scaleProportionallyDown
        iv.imageAlignment = .alignCenter
        iv.translatesAutoresizingMaskIntoConstraints = false

        let ol = AnnotationOverlay()
        ol.translatesAutoresizingMaskIntoConstraints = false
        ol.wantsLayer = true

        // ── Zoom scroll view ─────────────────────────────────────────────────────
        let zoomDoc = CenteredDocumentView()
        zoomDoc.translatesAutoresizingMaskIntoConstraints = false
        // Checkerboard behind the image so transparent pixels show.
        let checker = CheckerboardView(frame: .zero)
        checker.translatesAutoresizingMaskIntoConstraints = false
        checker.imageView = iv
        iv.checkerboard = checker
        zoomDoc.addSubview(checker)
        zoomDoc.addSubview(iv)
        zoomDoc.addSubview(ol)

        let pad: CGFloat = 32
        NSLayoutConstraint.activate([
            iv.topAnchor.constraint(equalTo: zoomDoc.topAnchor, constant: pad),
            iv.bottomAnchor.constraint(equalTo: zoomDoc.bottomAnchor, constant: -pad),
            iv.leadingAnchor.constraint(equalTo: zoomDoc.leadingAnchor, constant: pad),
            iv.trailingAnchor.constraint(equalTo: zoomDoc.trailingAnchor, constant: -pad),
            ol.topAnchor.constraint(equalTo: iv.topAnchor),
            ol.bottomAnchor.constraint(equalTo: iv.bottomAnchor),
            ol.leadingAnchor.constraint(equalTo: iv.leadingAnchor),
            ol.trailingAnchor.constraint(equalTo: iv.trailingAnchor),
            checker.topAnchor.constraint(equalTo: iv.topAnchor),
            checker.bottomAnchor.constraint(equalTo: iv.bottomAnchor),
            checker.leadingAnchor.constraint(equalTo: iv.leadingAnchor),
            checker.trailingAnchor.constraint(equalTo: iv.trailingAnchor),
        ])

        let zs = ZoomableScrollView()
        zs.allowsMagnification   = true
        zs.minMagnification      = 0.1
        zs.maxMagnification      = 8.0
        zs.hasVerticalScroller   = true
        zs.hasHorizontalScroller = true
        zs.autohidesScrollers    = true
        zs.scrollerStyle         = .overlay
        zs.drawsBackground       = false
        zs.translatesAutoresizingMaskIntoConstraints = false

        let centerClip = CenteringClipView()
        centerClip.drawsBackground = false
        zs.contentView  = centerClip
        zs.documentView = zoomDoc

        // ── Canvas ───────────────────────────────────────────────────────────────
        let cv = CanvasView()
        cv.translatesAutoresizingMaskIntoConstraints = false

        // ── Toolbar buttons ──────────────────────────────────────────────────────
        let arrowBtn      = makeToolButton("Arrow",     symbol: "arrow.up.right")
        let textBtn       = makeToolButton("Text",      symbol: "textformat")
        let shapeBtn      = makeToolButton("Shape",     symbol: "square.on.circle")
        let cropBtn       = makeToolButton("Crop",      symbol: "crop")
        let resizeBtn     = makeToolButton("Resize",    symbol: "arrow.up.left.and.arrow.down.right")
        let ocrBtn        = makeToolButton("OCR",       symbol: "text.viewfinder")
        let selectBtn     = makeToolButton("Selection", symbol: "rectangle.dashed")
        let blurBtn       = makeToolButton("Blur",      symbol: "aqi.medium")
        let fillBtn       = makeToolButton("Fill",      symbol: "drop.halffull")
        let highlightBtn  = makeToolButton("Highlight", symbol: "highlighter")
        let spotlightBtn  = makeToolButton("Spotlight", symbol: "flashlight.on.fill")
        let stepBtn       = makeToolButton("Step",      symbol: "1.circle")
        let balloonBtn    = makeToolButton("Balloon",   symbol: "bubble.left")
        cropBtn.toolTip       = "Crop image"
        resizeBtn.toolTip     = "Resize image"
        ocrBtn.toolTip        = "Drag a region to extract text (OCR)"
        selectBtn.toolTip     = "Click items to select them (⇧/⌘-click for several); drag empty space (or ⌥-drag anywhere) to select an area — ⌘C copies it, ⌘V pastes as a layer, ⌘J copies to a new layer; drag it to copy and move, ⌘-drag to cut it out"
        blurBtn.toolTip       = "Blur / pixelate a region"
        fillBtn.toolTip       = "Fill an area of the picture with a colour (paint bucket)"
        highlightBtn.toolTip  = "Highlight a region"
        spotlightBtn.toolTip  = "Spotlight a region (dims surrounding area)"
        stepBtn.toolTip       = "Place numbered step badges (click to place, auto-numbered)"
        balloonBtn.toolTip    = "Speech / callout balloon with text and draggable tails"

        // Buttons that don't fit move into a "»" menu at the end of the row.
        let toolsStack = OverflowToolbar(buttons: [
            selectBtn, shapeBtn, balloonBtn, arrowBtn, textBtn, fillBtn, highlightBtn, stepBtn,
            spotlightBtn, ocrBtn, blurBtn, resizeBtn, cropBtn])
        toolsStack.translatesAutoresizingMaskIntoConstraints = false

        // Zoom −/+ and the % as one tile, styled like the tool buttons.
        let zoomStack = ZoomTile(frame: .zero)
        zoomStack.translatesAutoresizingMaskIntoConstraints = false
        let zoomOutBtn = zoomStack.zoomOutButton
        let zoomInBtn  = zoomStack.zoomInButton
        let zl         = zoomStack.percentLabel

        let toolbarBg = NSVisualEffectView()
        toolbarBg.material = .windowBackground; toolbarBg.blendingMode = .withinWindow
        toolbarBg.state = .active
        toolbarBg.translatesAutoresizingMaskIntoConstraints = false

        let toolbarSep = NSBox()
        toolbarSep.boxType = .custom; toolbarSep.borderWidth = 0
        toolbarSep.fillColor = NSColor.separatorColor; toolbarSep.cornerRadius = 0
        toolbarSep.translatesAutoresizingMaskIntoConstraints = false

        // ── Thumbnail strip ──────────────────────────────────────────────────────────
        let thumbStripH = min(300, max(60, CGFloat(loadDouble(Prefs.footerHeight, default: 110))))

        let thumbSep = NSBox()
        thumbSep.boxType = .custom; thumbSep.borderWidth = 0
        thumbSep.fillColor = NSColor.separatorColor; thumbSep.cornerRadius = 0
        thumbSep.translatesAutoresizingMaskIntoConstraints = false

        let ts = NSStackView()
        ts.orientation = .horizontal
        ts.spacing = 8
        ts.edgeInsets = NSEdgeInsets(top: 6, left: 8, bottom: 6, right: 8)
        ts.alignment  = .centerY
        ts.translatesAutoresizingMaskIntoConstraints = false

        let tScroll = NSScrollView()
        tScroll.hasVerticalScroller   = false
        tScroll.hasHorizontalScroller = true
        tScroll.autohidesScrollers    = true
        tScroll.scrollerStyle         = .overlay
        tScroll.drawsBackground       = false
        tScroll.documentView          = ts
        tScroll.translatesAutoresizingMaskIntoConstraints = false

        // Pin the stack view inside the scroll view's content area.
        NSLayoutConstraint.activate([
            ts.topAnchor.constraint(equalTo: tScroll.contentView.topAnchor),
            ts.bottomAnchor.constraint(equalTo: tScroll.contentView.bottomAnchor),
            ts.leadingAnchor.constraint(equalTo: tScroll.contentView.leadingAnchor),
        ])

        let thumbBg = NSVisualEffectView()
        thumbBg.material = .sidebar
        thumbBg.blendingMode = .withinWindow
        thumbBg.state = .active
        thumbBg.translatesAutoresizingMaskIntoConstraints = false

        let tbH: CGFloat = 58
        cv.addSubview(toolbarBg); cv.addSubview(toolbarSep)
        cv.addSubview(zs); cv.addSubview(toolsStack); cv.addSubview(zoomStack)
        cv.addSubview(thumbBg); cv.addSubview(thumbSep); cv.addSubview(tScroll)

        NSLayoutConstraint.activate([
            toolbarBg.topAnchor.constraint(equalTo: cv.topAnchor),
            toolbarBg.leadingAnchor.constraint(equalTo: cv.leadingAnchor),
            toolbarBg.trailingAnchor.constraint(equalTo: cv.trailingAnchor),
            toolbarBg.heightAnchor.constraint(equalToConstant: tbH),
            toolbarSep.topAnchor.constraint(equalTo: toolbarBg.bottomAnchor),
            toolbarSep.leadingAnchor.constraint(equalTo: cv.leadingAnchor),
            toolbarSep.trailingAnchor.constraint(equalTo: cv.trailingAnchor),
            toolbarSep.heightAnchor.constraint(equalToConstant: 1),
            zs.topAnchor.constraint(equalTo: cv.topAnchor, constant: tbH + 1),
            zs.bottomAnchor.constraint(equalTo: thumbSep.topAnchor),
            zs.leadingAnchor.constraint(equalTo: cv.leadingAnchor),
            zs.trailingAnchor.constraint(equalTo: cv.trailingAnchor),
            thumbSep.leadingAnchor.constraint(equalTo: cv.leadingAnchor),
            thumbSep.trailingAnchor.constraint(equalTo: cv.trailingAnchor),
            thumbSep.heightAnchor.constraint(equalToConstant: 1),
            tScroll.topAnchor.constraint(equalTo: thumbSep.bottomAnchor),
            tScroll.leadingAnchor.constraint(equalTo: cv.leadingAnchor),
            tScroll.trailingAnchor.constraint(equalTo: cv.trailingAnchor),
            tScroll.bottomAnchor.constraint(equalTo: cv.bottomAnchor),
            thumbBg.topAnchor.constraint(equalTo: thumbSep.topAnchor),
            thumbBg.leadingAnchor.constraint(equalTo: cv.leadingAnchor),
            thumbBg.trailingAnchor.constraint(equalTo: cv.trailingAnchor),
            thumbBg.bottomAnchor.constraint(equalTo: cv.bottomAnchor),
            toolsStack.leadingAnchor.constraint(equalTo: cv.leadingAnchor, constant: 12),
            toolsStack.trailingAnchor.constraint(equalTo: zoomStack.leadingAnchor, constant: -12),
            toolsStack.centerYAnchor.constraint(equalTo: cv.topAnchor, constant: tbH / 2),
            zoomStack.trailingAnchor.constraint(equalTo: cv.trailingAnchor, constant: -12),
            zoomStack.centerYAnchor.constraint(equalTo: cv.topAnchor, constant: tbH / 2),
        ])

        // Canvas handles: over the scroll view, unscaled, so they stay the
        // same size at any zoom.
        let handles = CanvasHandlesView()
        handles.translatesAutoresizingMaskIntoConstraints = false
        cv.addSubview(handles)
        NSLayoutConstraint.activate([
            handles.topAnchor.constraint(equalTo: zs.topAnchor),
            handles.bottomAnchor.constraint(equalTo: zs.bottomAnchor),
            handles.leadingAnchor.constraint(equalTo: zs.leadingAnchor),
            handles.trailingAnchor.constraint(equalTo: zs.trailingAnchor),
        ])
        canvasHandles = handles
        let loupeView = LoupeView()
        cv.addSubview(loupeView)   // positioned by hand, over everything

        let hc = tScroll.heightAnchor.constraint(equalToConstant: thumbStripH)
        hc.isActive = true
        thumbStripHeightConstraint = hc

        let resizeHandle = FooterResizeHandle()
        resizeHandle.translatesAutoresizingMaskIntoConstraints = false
        cv.addSubview(resizeHandle)
        NSLayoutConstraint.activate([
            resizeHandle.leadingAnchor.constraint(equalTo: cv.leadingAnchor),
            resizeHandle.trailingAnchor.constraint(equalTo: cv.trailingAnchor),
            resizeHandle.bottomAnchor.constraint(equalTo: thumbSep.bottomAnchor),
            resizeHandle.heightAnchor.constraint(equalToConstant: 8),
        ])
        footerResizeHandle = resizeHandle

        // ── Crop overlay ─────────────────────────────────────────────────────────
        let co = CropOverlayView()
        co.translatesAutoresizingMaskIntoConstraints = false
        co.isHidden = true
        zoomDoc.addSubview(co)
        NSLayoutConstraint.activate([
            co.topAnchor.constraint(equalTo: iv.topAnchor),
            co.bottomAnchor.constraint(equalTo: iv.bottomAnchor),
            co.leadingAnchor.constraint(equalTo: iv.leadingAnchor),
            co.trailingAnchor.constraint(equalTo: iv.trailingAnchor),
        ])

        // ── Sidebar controls ─────────────────────────────────────────────────────
        let doc = document  // local alias for readability

        let bwSlider = sld(0, 50,  Double(doc.borderWeight));    let bwLabel = vlbl(fmt(doc.borderWeight))
        let bcWell   = well(doc.borderColor)
        let bToggle  = NSButton(checkboxWithTitle: "", target: nil, action: nil)
        bToggle.state = doc.borderEnabled ? .on : .off

        let sxSlider = sld(-50, 50, Double(doc.shadowOffsetX));  let sxLabel = vlbl(fmt(doc.shadowOffsetX))
        let sySlider = sld(-50, 50, Double(doc.shadowOffsetY));  let syLabel = vlbl(fmt(doc.shadowOffsetY))
        let sbSlider = sld(0,   50, Double(doc.shadowBlur));     let sbLabel = vlbl(fmt(doc.shadowBlur))
        let scWell   = well(doc.shadowColor)
        let soSlider = sld(0, 100, Double(doc.shadowOpacity * 100))
        let soLabel  = vlbl(fmtPct(doc.shadowOpacity))
        let sToggle  = NSButton(checkboxWithTitle: "", target: nil, action: nil)
        sToggle.state = doc.shadowEnabled ? .on : .off

        let awSlider = sld(1, 20, Double(doc.arrowWeight));      let awLabel = vlbl(fmt(doc.arrowWeight))
        let acWell   = well(doc.arrowColor)
        // Style: start head | line | end head, each a pop-up of little pictures.
        let asStart = Self.makeArrowStylePopup(ArrowHead.allCases.map {
            (Self.arrowStyleIcon(startHead: $0, endHead: .none, lineStyle: .solid), "Start: \($0.name)") })
        let asLine  = Self.makeArrowStylePopup(LineStyle.allCases.map {
            (Self.arrowStyleIcon(startHead: .none, endHead: .none, lineStyle: $0), "Line: \($0.name)") })
        let asEnd   = Self.makeArrowStylePopup(ArrowHead.allCases.map {
            (Self.arrowStyleIcon(startHead: .none, endHead: $0, lineStyle: .solid), "End: \($0.name)") })
        asStart.selectItem(at: ArrowHead.allCases.firstIndex(of: doc.arrowStartHead) ?? 0)
        asLine.selectItem(at: LineStyle.allCases.firstIndex(of: doc.arrowLineStyle) ?? 0)
        asEnd.selectItem(at: ArrowHead.allCases.firstIndex(of: doc.arrowEndHead) ?? 0)
        let asControl = NSStackView(views: [asStart, asLine, asEnd])
        asControl.orientation = .horizontal
        asControl.distribution = .fillEqually
        asControl.spacing = 4
        let arrowStylesPanelLocal = StyleSwatchPanel()
        arrowStylesPanelLocal.emptyText = "Arrows you draw appear here."

        let tfPopup = NSPopUpButton(frame: .zero, pullsDown: false)
        tfPopup.controlSize = .small
        tfPopup.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        let fonts = ["Helvetica-Bold", "Helvetica", "Arial-BoldMT", "ArialMT",
                     "Courier-Bold", "Courier", "TimesNewRomanPS-BoldMT",
                     "TimesNewRomanPSMT", "Georgia-Bold", "Georgia",
                     "Menlo-Bold", "Menlo-Regular", "Monaco"]
        fonts.forEach { tfPopup.addItem(withTitle: $0.replacingOccurrences(of: "-", with: " ")) }
        if let idx = fonts.firstIndex(of: doc.textFontName) { tfPopup.selectItem(at: idx) }
        let tfSizeSlider = sld(8, 72, Double(doc.textFontSize)); let tfSizeLabel = vlbl(fmt(doc.textFontSize))
        let tfColorWell  = well(doc.textFontColor)
        let toColorWell  = well(doc.textOutlineColor)
        let toWtSlider   = sld(0, 20, Double(doc.textOutlineWeight))
        let toWtLabel    = vlbl(fmt(doc.textOutlineWeight))

        let shapeTypePickerLocal = makeShapeTypePicker()
        let shapeBorderSlider = sld(0, 50, Double(doc.shapeBorderWeight))
        let shapeBorderLabel  = vlbl(fmt(doc.shapeBorderWeight))
        let shapeBorderWell   = well(doc.shapeBorderColor)
        let shapeFillWell     = well(doc.shapeFillColor)

        let blurIntensitySliderLocal = sld(1, 100, 80); let blurIntensityLabelLocal = vlbl("80")
        let blurStylePopupLocal = NSPopUpButton(frame: .zero, pullsDown: false)
        blurStylePopupLocal.controlSize = .small
        blurStylePopupLocal.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        blurStylePopupLocal.addItem(withTitle: "Blur")
        blurStylePopupLocal.addItem(withTitle: "Pixelate")
        blurStylePopupLocal.selectItem(at: 0)

        let highlightColorWellLocal     = well(doc.highlightColor)
        let highlightOpacitySliderLocal = sld(5, 85, Double(doc.highlightOpacity * 100))
        let highlightOpacityLabelLocal  = vlbl("\(Int(doc.highlightOpacity * 100))%")

        let spotlightShapePopupLocal = NSPopUpButton(frame: .zero, pullsDown: false)
        spotlightShapePopupLocal.controlSize = .small
        spotlightShapePopupLocal.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        spotlightShapePopupLocal.addItem(withTitle: "Rectangle")
        spotlightShapePopupLocal.addItem(withTitle: "Circle")
        spotlightShapePopupLocal.addItem(withTitle: "Rounded Rectangle")
        spotlightShapePopupLocal.selectItem(at: 0)
        let spotlightOverlayColorWellLocal   = well(doc.spotlightOverlayColor)
        let spotlightOpacitySliderLocal      = sld(10, 90, Double(doc.spotlightOverlayOpacity * 100))
        let spotlightOpacityLabelLocal       = vlbl("\(Int(doc.spotlightOverlayOpacity * 100))%")

        let stepDiameterSliderLocal = sld(50, 250, Double(doc.stepDiameter))
        let stepDiameterLabelLocal  = vlbl(fmt(doc.stepDiameter))
        let stepFillColorWellLocal  = well(doc.stepFillColor)
        let stepTextColorWellLocal  = well(doc.stepTextColor)
        let stepNumField = NSTextField()
        stepNumField.controlSize = .small
        stepNumField.font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize,
                                                              weight: .regular)
        stepNumField.alignment = .center
        stepNumField.isEditable = false
        stepNumField.isContinuous = false
        stepNumField.integerValue = 1
        stepNumField.widthAnchor.constraint(equalToConstant: 50).isActive = true

        let balloonShapePickerLocal = makeShapeTypePicker()
        balloonShapePickerLocal.selectedSegment = shapeTypePickerOrder.firstIndex(of: doc.balloonShapeType) ?? 0
        let balloonFontPopupLocal = NSPopUpButton(frame: .zero, pullsDown: false)
        balloonFontPopupLocal.controlSize = .small
        balloonFontPopupLocal.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        Self.balloonFontNames.forEach {
            balloonFontPopupLocal.addItem(withTitle: $0.replacingOccurrences(of: "-", with: " "))
        }
        if let idx = Self.balloonFontNames.firstIndex(of: doc.balloonFontName) {
            balloonFontPopupLocal.selectItem(at: idx)
        }
        let balloonFontSizeSliderLocal = sld(8, 72, Double(doc.balloonFontSize))
        let balloonFontSizeLabelLocal  = vlbl(fmt(doc.balloonFontSize))
        let balloonTextColorWellLocal  = well(doc.balloonTextColor)
        let balloonBorderSliderLocal   = sld(0, 20, Double(doc.balloonBorderWeight))
        let balloonBorderLabelLocal    = vlbl(fmt(doc.balloonBorderWeight))
        let balloonBorderColorWellLocal = well(doc.balloonBorderColor)
        let balloonFillColorWellLocal  = well(doc.balloonFillColor)
        let balloonOpacitySliderLocal  = sld(10, 100, Double(doc.balloonOpacity * 100))
        let balloonOpacityLabelLocal   = vlbl(fmtPct(doc.balloonOpacity))

        let textStylesPanelLocal    = StyleSwatchPanel()
        textStylesPanelLocal.emptyText = "Text you add appears here."
        let shapeStylesPanelLocal   = StyleSwatchPanel()
        shapeStylesPanelLocal.emptyText = "Shapes you draw appear here."
        let balloonStylesPanelLocal = StyleSwatchPanel()
        balloonStylesPanelLocal.emptyText = "Balloons you draw appear here."

        let sb = TabbedEditorSidebar(
            arrowWeightSlider: awSlider, arrowWeightLabel: awLabel, arrowColorWell: acWell,
            arrowStyleControl: asControl, arrowStylesPanel: arrowStylesPanelLocal,
            textFontPopup: tfPopup,
            textFontSizeSlider: tfSizeSlider, textFontSizeLabel: tfSizeLabel,
            textFontColorWell: tfColorWell,
            textOutlineColorWell: toColorWell,
            textOutlineWeightSlider: toWtSlider, textOutlineWeightLabel: toWtLabel,
            textStylesPanel: textStylesPanelLocal,
            shapeTypePicker: shapeTypePickerLocal,
            shapeBorderWeightSlider: shapeBorderSlider, shapeBorderWeightLabel: shapeBorderLabel,
            shapeBorderColorWell: shapeBorderWell,
            shapeFillColorWell: shapeFillWell,
            blurIntensitySlider: blurIntensitySliderLocal, blurIntensityLabel: blurIntensityLabelLocal,
            blurStylePopup: blurStylePopupLocal,
            highlightColorWell: highlightColorWellLocal,
            highlightOpacitySlider: highlightOpacitySliderLocal,
            highlightOpacityLabel: highlightOpacityLabelLocal,
            spotlightShapePopup: spotlightShapePopupLocal,
            spotlightOverlayColorWell: spotlightOverlayColorWellLocal,
            spotlightOpacitySlider: spotlightOpacitySliderLocal,
            spotlightOpacityLabel: spotlightOpacityLabelLocal,
            stepDiameterSlider: stepDiameterSliderLocal, stepDiameterLabel: stepDiameterLabelLocal,
            stepFillColorWell: stepFillColorWellLocal,
            stepTextColorWell: stepTextColorWellLocal,
            stepNumberField: stepNumField,
            balloonShapePicker: balloonShapePickerLocal,
            balloonFontPopup: balloonFontPopupLocal,
            balloonFontSizeSlider: balloonFontSizeSliderLocal, balloonFontSizeLabel: balloonFontSizeLabelLocal,
            balloonTextColorWell: balloonTextColorWellLocal,
            balloonBorderWeightSlider: balloonBorderSliderLocal, balloonBorderWeightLabel: balloonBorderLabelLocal,
            balloonBorderColorWell: balloonBorderColorWellLocal,
            balloonFillColorWell: balloonFillColorWellLocal,
            balloonOpacitySlider: balloonOpacitySliderLocal, balloonOpacityLabel: balloonOpacityLabelLocal,
            shapeStylesPanel: shapeStylesPanelLocal, balloonStylesPanel: balloonStylesPanelLocal)
        sb.translatesAutoresizingMaskIntoConstraints = false
        // Fill tool: built here rather than in the sidebar's init.
        let fillColorWellLocal  = well(loadColor(Prefs.fillColor, default: .white))
        let fillTolerance0      = CGFloat(loadDouble(Prefs.fillTolerance, default: 0.1))
        let fillToleranceSliderLocal = sld(0, 100, Double(fillTolerance0 * 100))
        let fillToleranceLabelLocal  = vlbl(fmtPct(fillTolerance0))
        let fillGlobalToggleLocal    = NSButton(checkboxWithTitle: "", target: nil, action: nil)
        fillGlobalToggleLocal.state  = UserDefaults.standard.bool(forKey: Prefs.fillGlobal) ? .on : .off
        fillGlobalToggleLocal.toolTip = "Fill every matching colour in the picture, not just the area you click"
        let fillStylesPanelLocal = StyleSwatchPanel()
        fillStylesPanelLocal.emptyText = "Fills you use appear here."
        sb.addToolSection(.fill, title: "FILL", rows: [
            ("Color", fillColorWellLocal, nil),
            ("Tolerance", fillToleranceSliderLocal, fillToleranceLabelLocal),
            ("Global", fillGlobalToggleLocal, nil),
        ], stylesPanel: fillStylesPanelLocal, help:
            "Click the picture to fill the area of similar colour around that point. " +
            "Tolerance sets how different a colour can be and still be filled; " +
            "Global fills it everywhere in the picture. Annotations aren't filled.\n" +
            "Press Z to switch to a magnifying lens for picking the exact pixel; Z again switches back.")

        sb.addEffectSection("BORDER", toggle: bToggle)
        sb.addEffectRow("Weight", bwSlider, bwLabel)
        sb.addEffectRow("Color",  bcWell)
        sb.addEffectSection("SHADOW", toggle: sToggle)
        sb.addEffectRow("Offset X", sxSlider, sxLabel)
        sb.addEffectRow("Offset Y", sySlider, syLabel)
        sb.addEffectRow("Blur",     sbSlider, sbLabel)
        sb.addEffectRow("Color",    scWell)
        sb.addEffectRow("Opacity",  soSlider, soLabel)

        // ── Root layout ──────────────────────────────────────────────────────────
        let root = NSView()
        root.addSubview(cv); root.addSubview(sb)
        NSLayoutConstraint.activate([
            sb.topAnchor.constraint(equalTo: root.topAnchor),
            sb.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            sb.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            sb.widthAnchor.constraint(equalToConstant: 220),
            cv.topAnchor.constraint(equalTo: root.topAnchor),
            cv.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            cv.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            cv.trailingAnchor.constraint(equalTo: sb.leadingAnchor),
        ])
        win.contentView = root

        // ── IUO assignments ──────────────────────────────────────────────────────
        captureView = iv;  annotationOverlay = ol;  canvas = cv;  sidebar = sb
        thumbStack = ts;   thumbScroll = tScroll
        arrowToolButton = arrowBtn;  textToolButton = textBtn;   shapeToolButton = shapeBtn
        blurToolButton = blurBtn;    highlightToolButton = highlightBtn;  fillToolButton = fillBtn
        fillColorWell = fillColorWellLocal
        fillToleranceSlider = fillToleranceSliderLocal; fillToleranceLabel = fillToleranceLabelLocal
        fillGlobalToggle = fillGlobalToggleLocal
        fillStylesPanel = fillStylesPanelLocal
        textStylesPanel = textStylesPanelLocal
        loupe = loupeView
        spotlightToolButton = spotlightBtn; stepToolButton = stepBtn
        zoomScroll = zs;  zoomLabel = zl
        cropToolButton = cropBtn;  resizeToolButton = resizeBtn;  ocrToolButton = ocrBtn;  cropOverlay = co
        selectToolButton = selectBtn
        borderToggle = bToggle;              shadowToggle = sToggle
        borderWeightSlider = bwSlider;       borderWeightLabel = bwLabel;  borderColorWell = bcWell
        shadowXSlider = sxSlider;            shadowXLabel = sxLabel
        shadowYSlider = sySlider;            shadowYLabel = syLabel
        shadowBlurSlider = sbSlider;         shadowBlurLabel = sbLabel
        shadowColorWell = scWell
        shadowOpacitySlider = soSlider;      shadowOpacityLabel = soLabel
        arrowWeightSlider = awSlider;        arrowWeightLabel = awLabel;   arrowColorWell = acWell
        arrowStartPopup = asStart;  arrowLinePopup = asLine;  arrowEndPopup = asEnd
        arrowStylesPanel = arrowStylesPanelLocal
        textFontPopup = tfPopup
        textFontSizeSlider = tfSizeSlider;   textFontSizeLabel = tfSizeLabel
        textFontColorWell = tfColorWell;     textOutlineColorWell = toColorWell
        textOutlineWeightSlider = toWtSlider; textOutlineWeightLabel = toWtLabel
        shapeTypePicker = shapeTypePickerLocal
        shapeBorderWeightSlider = shapeBorderSlider; shapeBorderWeightLabel = shapeBorderLabel
        shapeBorderColorWell = shapeBorderWell;      shapeFillColorWell = shapeFillWell
        blurIntensitySlider = blurIntensitySliderLocal; blurIntensityLabel = blurIntensityLabelLocal
        blurStylePopup = blurStylePopupLocal
        highlightColorWell = highlightColorWellLocal
        highlightOpacitySlider = highlightOpacitySliderLocal
        highlightOpacityLabel  = highlightOpacityLabelLocal
        spotlightShapePopup         = spotlightShapePopupLocal
        spotlightOverlayColorWell   = spotlightOverlayColorWellLocal
        spotlightOpacitySlider      = spotlightOpacitySliderLocal
        spotlightOpacityLabel       = spotlightOpacityLabelLocal
        stepDiameterSlider = stepDiameterSliderLocal; stepDiameterLabel = stepDiameterLabelLocal
        stepFillColorWell  = stepFillColorWellLocal
        stepTextColorWell  = stepTextColorWellLocal
        stepNumberField    = stepNumField
        balloonToolButton  = balloonBtn
        balloonShapePicker = balloonShapePickerLocal
        balloonFontPopup   = balloonFontPopupLocal
        balloonFontSizeSlider = balloonFontSizeSliderLocal; balloonFontSizeLabel = balloonFontSizeLabelLocal
        balloonTextColorWell  = balloonTextColorWellLocal
        balloonBorderWeightSlider = balloonBorderSliderLocal; balloonBorderWeightLabel = balloonBorderLabelLocal
        balloonBorderColorWell = balloonBorderColorWellLocal
        balloonFillColorWell   = balloonFillColorWellLocal
        balloonOpacitySlider   = balloonOpacitySliderLocal; balloonOpacityLabel = balloonOpacityLabelLocal
        shapeStylesPanel   = shapeStylesPanelLocal
        balloonStylesPanel = balloonStylesPanelLocal

        super.init(window: win)
        EditorWindowController.shared = self
        win.delegate = self
        setupToolShortcutMonitor()

        footerResizeHandle.startHeight = { [weak self] in self?.thumbStripHeightConstraint.constant ?? 110 }
        footerResizeHandle.onResize = { [weak self] newH in
            guard let self else { return }
            self.thumbStripHeightConstraint.constant = newH
            for cell in self.thumbCells { cell.updateSize(footerHeight: newH) }
            saveDouble(Double(newH), key: Prefs.footerHeight)
        }

        // ── Wire targets ─────────────────────────────────────────────────────────
        arrowBtn.target     = self; arrowBtn.action     = #selector(toggleArrowTool(_:))
        textBtn.target      = self; textBtn.action      = #selector(toggleTextTool(_:))
        shapeBtn.target     = self; shapeBtn.action     = #selector(toggleShapeTool(_:))
        cropBtn.target      = self; cropBtn.action      = #selector(toggleCropTool(_:))
        resizeBtn.target    = self; resizeBtn.action    = #selector(resizeToolClicked(_:))
        ocrBtn.target       = self; ocrBtn.action       = #selector(toggleOCRTool(_:))
        selectBtn.target    = self; selectBtn.action    = #selector(toggleSelectTool(_:))
        blurBtn.target      = self; blurBtn.action      = #selector(toggleBlurTool(_:))
        highlightBtn.target  = self; highlightBtn.action  = #selector(toggleHighlightTool(_:))
        fillBtn.target       = self; fillBtn.action       = #selector(toggleFillTool(_:))
        fillColorWell.target       = self; fillColorWell.action       = #selector(colorPanelChanged)
        fillToleranceSlider.target = self; fillToleranceSlider.action = #selector(fillToleranceChanged(_:))
        fillGlobalToggle.target    = self; fillGlobalToggle.action    = #selector(fillGlobalChanged(_:))
        spotlightBtn.target  = self; spotlightBtn.action  = #selector(toggleSpotlightTool(_:))
        stepBtn.target       = self; stepBtn.action       = #selector(toggleStepTool(_:))
        zoomInBtn.target    = self; zoomInBtn.action    = #selector(zoomIn)
        zoomOutBtn.target   = self; zoomOutBtn.action   = #selector(zoomOut)
        borderToggle.target = self; borderToggle.action = #selector(borderToggleChanged(_:))
        shadowToggle.target = self; shadowToggle.action = #selector(shadowToggleChanged(_:))
        borderWeightSlider.target  = self; borderWeightSlider.action  = #selector(borderWeightChanged(_:))
        shadowXSlider.target       = self; shadowXSlider.action       = #selector(shadowXChanged(_:))
        shadowYSlider.target       = self; shadowYSlider.action       = #selector(shadowYChanged(_:))
        shadowBlurSlider.target    = self; shadowBlurSlider.action    = #selector(shadowBlurChanged(_:))
        shadowOpacitySlider.target = self; shadowOpacitySlider.action = #selector(shadowOpacityChanged(_:))
        arrowWeightSlider.target   = self; arrowWeightSlider.action   = #selector(arrowWeightChanged(_:))
        for p in [arrowStartPopup!, arrowLinePopup!, arrowEndPopup!] {
            p.target = self; p.action = #selector(arrowStyleChanged(_:))
        }
        textFontPopup.target       = self; textFontPopup.action       = #selector(textFontChanged(_:))
        textFontSizeSlider.target  = self; textFontSizeSlider.action  = #selector(textFontSizeChanged(_:))
        textOutlineWeightSlider.target = self
        textOutlineWeightSlider.action = #selector(textOutlineWeightChanged(_:))
        shapeTypePicker.target         = self; shapeTypePicker.action         = #selector(shapeTypeChanged(_:))
        shapeBorderWeightSlider.target = self; shapeBorderWeightSlider.action = #selector(shapeBorderWeightChanged(_:))
        shapeBorderColorWell.target    = self; shapeBorderColorWell.action    = #selector(colorPanelChanged)
        shapeFillColorWell.target      = self; shapeFillColorWell.action      = #selector(colorPanelChanged)
        blurIntensitySlider.target     = self; blurIntensitySlider.action     = #selector(blurIntensityChanged(_:))
        blurStylePopup.target          = self; blurStylePopup.action          = #selector(blurStyleChanged(_:))
        highlightColorWell.target      = self; highlightColorWell.action      = #selector(colorPanelChanged)
        highlightOpacitySlider.target  = self; highlightOpacitySlider.action  = #selector(highlightOpacityChanged(_:))
        spotlightShapePopup.target     = self; spotlightShapePopup.action     = #selector(spotlightShapeChanged(_:))
        spotlightOverlayColorWell.target = self; spotlightOverlayColorWell.action = #selector(colorPanelChanged)
        spotlightOpacitySlider.target  = self; spotlightOpacitySlider.action  = #selector(spotlightOpacityChanged(_:))
        stepDiameterSlider.target      = self; stepDiameterSlider.action      = #selector(stepDiameterChanged(_:))
        stepFillColorWell.target       = self; stepFillColorWell.action       = #selector(colorPanelChanged)
        stepTextColorWell.target       = self; stepTextColorWell.action       = #selector(colorPanelChanged)
        stepNumberField.target         = self; stepNumberField.action         = #selector(stepNumberChanged(_:))
        stepNumberField.delegate       = self
        balloonBtn.target = self; balloonBtn.action = #selector(toggleBalloonTool(_:))
        balloonShapePicker.target        = self; balloonShapePicker.action        = #selector(balloonShapeChanged(_:))
        balloonFontPopup.target          = self; balloonFontPopup.action          = #selector(balloonFontChanged(_:))
        balloonFontSizeSlider.target     = self; balloonFontSizeSlider.action     = #selector(balloonFontSizeChanged(_:))
        balloonTextColorWell.target      = self; balloonTextColorWell.action      = #selector(colorPanelChanged)
        balloonBorderWeightSlider.target = self; balloonBorderWeightSlider.action = #selector(balloonBorderWeightChanged(_:))
        balloonBorderColorWell.target    = self; balloonBorderColorWell.action    = #selector(colorPanelChanged)
        balloonFillColorWell.target      = self; balloonFillColorWell.action      = #selector(colorPanelChanged)
        balloonOpacitySlider.target      = self; balloonOpacitySlider.action      = #selector(balloonOpacityChanged(_:))

        (zoomScroll as? ZoomableScrollView)?.onMagnificationChanged = { [weak self] in
            self?.updateZoomLabel()
        }

        // Canvas handles follow the image as it scrolls, zooms and changes size.
        canvasHandles.imageRectProvider = { [weak self] in
            guard let self, self.grabbitDocument.hasImage, self.cropOverlay.isHidden,
                  let iv = self.captureView, let img = iv.image else { return nil }
            return self.canvasHandles.convert(Self.imageDisplayRect(for: img, in: iv), from: iv)
        }
        canvasHandles.imageSizeProvider = { [weak self] in self?.captureView.image?.size }
        canvasHandles.onResize = { [weak self] shown in
            self?.annotationOverlay.finalizeEditing()
            self?.grabbitDocument.setCanvas(shownRect: shown)
        }
        zoomScroll.contentView.postsBoundsChangedNotifications = true
        zoomScroll.documentView?.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(
            self, selector: #selector(canvasMoved),
            name: NSView.boundsDidChangeNotification, object: zoomScroll.contentView)
        NotificationCenter.default.addObserver(
            self, selector: #selector(canvasMoved),
            name: NSView.frameDidChangeNotification, object: zoomScroll.documentView)

        NotificationCenter.default.addObserver(
            self, selector: #selector(colorPanelChanged),
            name: NSColorPanel.colorDidChangeNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(zoomDidEnd),
            name: NSScrollView.didEndLiveMagnifyNotification, object: zoomScroll)

        // ── Overlay wiring ───────────────────────────────────────────────────────
        annotationOverlay.document            = document
        annotationOverlay.currentWeight       = document.arrowWeight
        annotationOverlay.currentColor        = document.arrowColor
        annotationOverlay.currentStartHead    = document.arrowStartHead
        annotationOverlay.currentEndHead      = document.arrowEndHead
        annotationOverlay.currentLineStyle    = document.arrowLineStyle
        annotationOverlay.currentFontName     = document.textFontName
        annotationOverlay.currentFontSize     = document.textFontSize
        annotationOverlay.currentFontColor    = document.textFontColor
        annotationOverlay.currentOutlineColor = document.textOutlineColor
        annotationOverlay.currentOutlineWeight = document.textOutlineWeight
        annotationOverlay.currentShapeType    = document.shapeType
        annotationOverlay.currentBorderWeight = document.shapeBorderWeight
        annotationOverlay.currentBorderColor  = document.shapeBorderColor
        annotationOverlay.currentFillColor    = document.shapeFillColor
        annotationOverlay.currentHighlightColor       = document.highlightColor
        annotationOverlay.currentHighlightOpacity     = document.highlightOpacity
        annotationOverlay.currentSpotlightOverlayColor   = document.spotlightOverlayColor
        annotationOverlay.currentSpotlightOverlayOpacity = document.spotlightOverlayOpacity
        annotationOverlay.currentSpotlightShapeType      = document.spotlightShapeType
        annotationOverlay.currentStepDiameter  = document.stepDiameter
        annotationOverlay.currentStepFillColor = document.stepFillColor
        annotationOverlay.currentStepTextColor = document.stepTextColor
        applyBalloonDefaults(from: document)

        annotationOverlay.imageDisplayRectProvider = { [weak self] in
            guard let iv = self?.captureView, let img = iv.image else { return .zero }
            return Self.imageDisplayRect(for: img, in: iv)
        }
        annotationOverlay.imageProvider = { [weak self] in
            self?.grabbitDocument.currentImage
        }
        annotationOverlay.onCopy = { [weak self] in self?.copyToClipboard(region: false) }
        annotationOverlay.onActivateTool = { [weak self] tool in
            guard let self else { return }
            self.syncToolbarState(to: tool)
            switch tool {
            case .arrow:     self.annotationOverlay.activeTool = .arrow
            case .text:      self.annotationOverlay.activeTool = .text
            case .shape:     self.annotationOverlay.activeTool = .shape
            case .blur:      self.annotationOverlay.activeTool = .blur
            case .highlight: self.annotationOverlay.activeTool = .highlight
            case .fill:      self.annotationOverlay.activeTool = .fill
            case .ocr:       self.annotationOverlay.activeTool = .ocr
            case .spotlight: self.annotationOverlay.activeTool = .spotlight
            case .step:      self.annotationOverlay.activeTool = .step
            case .select:    self.annotationOverlay.activeTool = .select
            case .balloon:   self.annotationOverlay.activeTool = .balloon
            case .none:      self.annotationOverlay.activeTool = .none
            }
            self.window?.makeFirstResponder(self.annotationOverlay)
        }

        // Selecting a shape shows its type in the picker; deselecting shows the
        // default type for new shapes again.
        annotationOverlay.onShapeSelectionChanged = { [weak self] shape in
            guard let self else { return }
            if let prev = self.shapeStyleAtSelect, prev.id != shape?.id,
               let now = self.grabbitDocument.shapes.first(where: { $0.id == prev.id }),
               ShapeStyle(now) != prev.style {
                StyleLibraries.shapes.record(ShapeStyle(now))
            }
            self.shapeStyleAtSelect = shape.map { ($0.id, ShapeStyle($0)) }
            let type = shape?.shapeType ?? self.grabbitDocument.shapeType
            self.shapeTypePicker.selectedSegment = shapeTypePickerOrder.firstIndex(of: type) ?? 0
        }

        // Selecting a balloon shows its settings; deselecting shows the defaults
        // for new balloons again.
        annotationOverlay.onBalloonSelectionChanged = { [weak self] balloon in
            guard let self else { return }
            if let prev = self.balloonStyleAtSelect, prev.id != balloon?.id,
               let now = self.grabbitDocument.balloons.first(where: { $0.id == prev.id }),
               BalloonStyle(now) != prev.style {
                StyleLibraries.balloons.record(BalloonStyle(now))
            }
            self.balloonStyleAtSelect = balloon.map { ($0.id, BalloonStyle($0)) }
            let d = self.grabbitDocument
            self.syncBalloonControls(shapeType: balloon?.shapeType ?? d.balloonShapeType,
                                     fontName: balloon?.fontName ?? d.balloonFontName,
                                     fontSize: balloon?.fontSize ?? d.balloonFontSize,
                                     textColor: balloon?.textColor ?? d.balloonTextColor,
                                     borderWeight: balloon?.borderWeight ?? d.balloonBorderWeight,
                                     borderColor: balloon?.borderColor ?? d.balloonBorderColor,
                                     fillColor: balloon?.fillColor ?? d.balloonFillColor,
                                     opacity: balloon?.opacity ?? d.balloonOpacity)
        }

        // Selecting an arrow shows its settings; deselecting shows the defaults
        // for new arrows again. A selected arrow whose style was changed is
        // added to the recent styles when it's deselected.
        annotationOverlay.onArrowSelectionChanged = { [weak self] arrow in
            guard let self else { return }
            if let prev = self.arrowStyleAtSelect, prev.id != arrow?.id,
               let now = self.grabbitDocument.arrows.first(where: { $0.id == prev.id }),
               ArrowStyle(now) != prev.style {
                StyleLibraries.arrows.record(ArrowStyle(now))
            }
            self.arrowStyleAtSelect = arrow.map { ($0.id, ArrowStyle($0)) }
            let d = self.grabbitDocument
            self.syncArrowControls(ArrowStyle(weight: arrow?.weight ?? d.arrowWeight,
                                              color: arrow?.color ?? d.arrowColor,
                                              startHead: arrow?.startHead ?? d.arrowStartHead,
                                              endHead: arrow?.endHead ?? d.arrowEndHead,
                                              lineStyle: arrow?.lineStyle ?? d.arrowLineStyle))
        }

        // Recent / pinned styles.
        annotationOverlay.onArrowCreated   = { StyleLibraries.arrows.record(ArrowStyle($0)) }
        StyleLibraries.arrows.onChange     = { [weak self] in self?.reloadStylePanels() }
        arrowStylesPanel.onApply = { [weak self] i in
            let lib = StyleLibraries.arrows
            if lib.entries.indices.contains(i) { self?.applyArrowStyle(lib.entries[i].style) }
        }
        arrowStylesPanel.onTogglePin = { StyleLibraries.arrows.togglePin(at: $0) }
        annotationOverlay.onFill = { [weak self] point in self?.performFill(at: point) }
        annotationOverlay.onFillHover = { [weak self] point in self?.updateLoupe(at: point) }
        StyleLibraries.fills.onChange = { [weak self] in self?.reloadStylePanels() }
        fillStylesPanel.onApply = { [weak self] i in
            let lib = StyleLibraries.fills
            if lib.entries.indices.contains(i) { self?.applyFillStyle(lib.entries[i].style) }
        }
        fillStylesPanel.onTogglePin = { StyleLibraries.fills.togglePin(at: $0) }
        annotationOverlay.onTextFinished = { StyleLibraries.texts.record(TextStyle($0)) }
        StyleLibraries.texts.onChange = { [weak self] in self?.reloadStylePanels() }
        textStylesPanel.onApply = { [weak self] i in
            let lib = StyleLibraries.texts
            if lib.entries.indices.contains(i) { self?.applyTextStyle(lib.entries[i].style) }
        }
        textStylesPanel.onTogglePin = { StyleLibraries.texts.togglePin(at: $0) }
        annotationOverlay.onShapeCreated   = { StyleLibraries.shapes.record(ShapeStyle($0)) }
        annotationOverlay.onBalloonCreated = { StyleLibraries.balloons.record(BalloonStyle($0)) }
        StyleLibraries.shapes.onChange   = { [weak self] in self?.reloadStylePanels() }
        StyleLibraries.balloons.onChange = { [weak self] in self?.reloadStylePanels() }
        shapeStylesPanel.onApply = { [weak self] i in
            let lib = StyleLibraries.shapes
            if lib.entries.indices.contains(i) { self?.applyShapeStyle(lib.entries[i].style) }
        }
        balloonStylesPanel.onApply = { [weak self] i in
            let lib = StyleLibraries.balloons
            if lib.entries.indices.contains(i) { self?.applyBalloonStyle(lib.entries[i].style) }
        }
        shapeStylesPanel.onTogglePin   = { StyleLibraries.shapes.togglePin(at: $0) }
        balloonStylesPanel.onTogglePin = { StyleLibraries.balloons.togglePin(at: $0) }
        reloadStylePanels()

        annotationOverlay.onStepSelectionChanged = { [weak self] badge in
            guard let self else { return }
            if let badge = badge {
                self.stepNumberField.integerValue = badge.number
                self.stepNumberField.isEditable   = true
                self.stepDiameterSlider.doubleValue = Double(badge.diameter)
                self.stepDiameterLabel.stringValue  = fmt(badge.diameter)
                self.stepFillColorWell.color  = badge.fillColor
                self.stepTextColorWell.color  = badge.textColor
            } else {
                let nextNum = min(99, (self.grabbitDocument.stepBadges.map { $0.number }.max() ?? 0) + 1)
                self.stepNumberField.integerValue = nextNum
                self.stepNumberField.isEditable   = false
            }
        }

        annotationOverlay.onTextSelectionChanged = { [weak self] ann in
            guard let self else { return }
            // A text whose style was changed while selected joins the recent
            // styles when it's deselected.
            if let prev = self.textStyleAtSelect, prev.id != ann?.id,
               let now = self.grabbitDocument.textAnnotations.first(where: { $0.id == prev.id }),
               !now.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               TextStyle(now) != prev.style {
                StyleLibraries.texts.record(TextStyle(now))
            }
            if self.textStyleAtSelect?.id != ann?.id {
                self.textStyleAtSelect = ann.map { ($0.id, TextStyle($0)) }
            }
            if let ann = ann {
                self.grabbitDocument.textFontName      = ann.fontName
                self.grabbitDocument.textFontSize      = ann.fontSize
                self.grabbitDocument.textFontColor     = ann.fontColor
                self.grabbitDocument.textOutlineColor  = ann.outlineColor
                self.grabbitDocument.textOutlineWeight = ann.outlineWeight
                self.annotationOverlay.currentFontName      = ann.fontName
                self.annotationOverlay.currentFontSize      = ann.fontSize
                self.annotationOverlay.currentFontColor     = ann.fontColor
                self.annotationOverlay.currentOutlineColor  = ann.outlineColor
                self.annotationOverlay.currentOutlineWeight = ann.outlineWeight
            }
            let fontList = ["Helvetica-Bold", "Helvetica", "Arial-BoldMT", "ArialMT",
                            "Courier-Bold", "Courier", "TimesNewRomanPS-BoldMT",
                            "TimesNewRomanPSMT", "Georgia-Bold", "Georgia",
                            "Menlo-Bold", "Menlo-Regular", "Monaco"]
            if let idx = fontList.firstIndex(of: self.grabbitDocument.textFontName) {
                self.textFontPopup.selectItem(at: idx)
            }
            self.textFontSizeSlider.doubleValue      = Double(self.grabbitDocument.textFontSize)
            self.textFontSizeLabel.stringValue        = fmt(self.grabbitDocument.textFontSize)
            self.textFontColorWell.color              = self.grabbitDocument.textFontColor
            self.textOutlineColorWell.color           = self.grabbitDocument.textOutlineColor
            self.textOutlineWeightSlider.doubleValue  = Double(self.grabbitDocument.textOutlineWeight)
            self.textOutlineWeightLabel.stringValue   = fmt(self.grabbitDocument.textOutlineWeight)
        }

        // Document callbacks → redraw overlay / refresh image view.
        document.onAnnotationsChanged = { [weak self] in
            self?.annotationOverlay.needsDisplay = true
        }
        document.onEdited = { [weak self, weak document] in
            if let self, let document { self.scheduleAutosave(document) }
        }

        // Overlay selection callback → sync toolbar + sidebar to the selected type.
        annotationOverlay.onSelectionChanged = { [weak self] tool in
            guard let self else { return }
            if self.annotationOverlay.activeTool == .select {
                // The Selection tool stays active; the Properties panel shows the
                // picked annotation's settings (or the Selection help).
                self.sidebar.setToolMode(Self.toolMode(for: tool))
            } else {
                self.syncToolbarState(to: tool)
            }
        }
        document.onImageChanged = { [weak self] in
            guard let self else { return }
            self.captureView.image = self.grabbitDocument.currentImage
            self.refreshBaseImage()
            self.refreshShadow()
            self.annotationOverlay.needsDisplay = true
            if self.grabbitDocument.hasImage {
                self.applyActiveState()
            }
            if let p = self.loupePoint { self.updateLoupe(at: p) }   // show the new pixels
        }

        // ── Crop overlay wiring ──────────────────────────────────────────────────
        co.imageDisplayRectProvider = { [weak self] in
            guard let iv = self?.captureView, let img = iv.image else { return .zero }
            return Self.imageDisplayRect(for: img, in: iv)
        }
        co.onCropConfirmed = { [weak self] normRect in self?.applyCrop(normRect: normRect) }
        co.onCropCancelled = { [weak self] in self?.deactivateCropTool() }

        // ── OCR overlay wiring ───────────────────────────────────────────────────
        annotationOverlay.onOCRRegionSelected = { [weak self] normRect in
            self?.performOCR(normRect: normRect)
        }

        // ── Title-bar Save button ────────────────────────────────────────────────
        let saveBtn = NSButton(title: "Export…", target: self, action: #selector(saveAs(_:)))
        saveBtn.bezelStyle = .rounded; saveBtn.controlSize = .small; saveBtn.sizeToFit()
        let acc = NSTitlebarAccessoryViewController()
        acc.view = saveBtn; acc.layoutAttribute = .right
        win.addTitlebarAccessoryViewController(acc)

        // ── Empty-state placeholder ──────────────────────────────────────────────
        // Added to the canvas (not zoomDoc) so it isn't scaled by scroll magnification.
        let ph = NSTextField(labelWithString: "Use File › New from Clipboard to open an image")
        ph.font = NSFont.systemFont(ofSize: 16, weight: .regular)
        ph.textColor = NSColor.tertiaryLabelColor
        ph.alignment = .center
        ph.translatesAutoresizingMaskIntoConstraints = false
        ph.isHidden = true
        cv.addSubview(ph, positioned: .above, relativeTo: zs)
        NSLayoutConstraint.activate([
            ph.centerXAnchor.constraint(equalTo: zs.centerXAnchor),
            ph.centerYAnchor.constraint(equalTo: zs.centerYAnchor),
        ])
        placeholderLabel = ph

        refreshBaseImage()
        refreshShadow()

        if !document.hasImage { applyEmptyState() }
    }

    required init?(coder: NSCoder) { fatalError() }

    // MARK: - Tool actions

    @objc private func toggleArrowTool(_ sender: NSButton) {
        if sender.state == .on {
            syncToolbarState(to: .arrow)
            annotationOverlay.activeTool = .arrow
            window?.makeFirstResponder(annotationOverlay)
        } else {
            syncToolbarState(to: .none)
            annotationOverlay.activeTool = .none
        }
    }

    @objc private func toggleTextTool(_ sender: NSButton) {
        if sender.state == .on {
            syncToolbarState(to: .text)
            annotationOverlay.activeTool = .text
            window?.makeFirstResponder(annotationOverlay)
        } else {
            syncToolbarState(to: .none)
            annotationOverlay.activeTool = .none
        }
    }

    @objc private func toggleShapeTool(_ sender: NSButton) {
        if sender.state == .on {
            syncToolbarState(to: .shape)
            annotationOverlay.activeTool = .shape
            window?.makeFirstResponder(annotationOverlay)
        } else {
            syncToolbarState(to: .none)
            annotationOverlay.activeTool = .none
        }
    }

    @objc private func toggleBlurTool(_ sender: NSButton) {
        if sender.state == .on {
            syncToolbarState(to: .blur)
            annotationOverlay.activeTool = .blur
            window?.makeFirstResponder(annotationOverlay)
        } else {
            syncToolbarState(to: .none)
            annotationOverlay.activeTool = .none
        }
    }

    @objc private func toggleHighlightTool(_ sender: NSButton) {
        if sender.state == .on {
            syncToolbarState(to: .highlight)
            annotationOverlay.activeTool = .highlight
            window?.makeFirstResponder(annotationOverlay)
        } else {
            syncToolbarState(to: .none)
            annotationOverlay.activeTool = .none
        }
    }

    @objc private func toggleFillTool(_ sender: NSButton) {
        if sender.state == .on {
            syncToolbarState(to: .fill)
            annotationOverlay.activeTool = .fill
            window?.makeFirstResponder(annotationOverlay)
        } else {
            syncToolbarState(to: .none)
            annotationOverlay.activeTool = .none
        }
    }

    @objc private func toggleSpotlightTool(_ sender: NSButton) {
        if sender.state == .on {
            syncToolbarState(to: .spotlight)
            annotationOverlay.activeTool = .spotlight
            window?.makeFirstResponder(annotationOverlay)
        } else {
            syncToolbarState(to: .none)
            annotationOverlay.activeTool = .none
        }
    }

    @objc private func toggleStepTool(_ sender: NSButton) {
        if sender.state == .on {
            syncToolbarState(to: .step)
            annotationOverlay.activeTool = .step
            window?.makeFirstResponder(annotationOverlay)
        } else {
            syncToolbarState(to: .none)
            annotationOverlay.activeTool = .none
        }
    }

    @objc private func toggleBalloonTool(_ sender: NSButton) {
        if sender.state == .on {
            syncToolbarState(to: .balloon)
            annotationOverlay.activeTool = .balloon
            window?.makeFirstResponder(annotationOverlay)
        } else {
            syncToolbarState(to: .none)
            annotationOverlay.activeTool = .none
        }
    }

    @objc private func toggleCropTool(_ sender: NSButton) {
        if sender.state == .on {
            syncToolbarState(to: .none)   // crop has no annotation tool equivalent
            cropToolButton.state = .on    // keep crop button highlighted manually
            toolMode = .crop
            annotationOverlay.activeTool = .none
            cropOverlay.isHidden = false; cropOverlay.reset()
            canvasHandles?.refresh()   // hidden while cropping
            window?.makeFirstResponder(cropOverlay)
        } else { deactivateCropTool() }
        sidebar.setToolMode(toolMode)
    }

    /// Single source of truth for toolbar button states + toolMode + sidebar.
    /// Pass `.none` to deactivate all tools.
    private func syncToolbarState(to tool: AnnotationTool) {
        arrowToolButton.state     = tool == .arrow     ? .on : .off
        textToolButton.state      = tool == .text      ? .on : .off
        shapeToolButton.state     = tool == .shape     ? .on : .off
        blurToolButton.state      = tool == .blur      ? .on : .off
        highlightToolButton.state = tool == .highlight ? .on : .off
        fillToolButton.state      = tool == .fill      ? .on : .off
        ocrToolButton.state       = tool == .ocr       ? .on : .off
        spotlightToolButton.state = tool == .spotlight ? .on : .off
        stepToolButton.state      = tool == .step      ? .on : .off
        selectToolButton.state    = tool == .select    ? .on : .off
        balloonToolButton.state   = tool == .balloon   ? .on : .off
        toolMode = Self.toolMode(for: tool)
        sidebar.setToolMode(toolMode)
    }

    static func toolMode(for tool: AnnotationTool) -> ToolMode {
        switch tool {
        case .arrow:     return .arrow
        case .text:      return .text
        case .shape:     return .shape
        case .blur:      return .blur
        case .highlight: return .highlight
        case .fill:      return .fill
        case .ocr:       return .ocr
        case .spotlight: return .spotlight
        case .step:      return .step
        case .select:    return .select
        case .balloon:   return .balloon
        case .none:      return .none
        }
    }

    private func deactivateCropTool() {
        cropToolButton.state = .off
        cropOverlay.isHidden = true; cropOverlay.reset()
        canvasHandles?.refresh()
        syncToolbarState(to: .none)
    }

    // MARK: - Select tool (region copy / paste as layer)

    @objc private func toggleSelectTool(_ sender: NSButton) {
        if sender.state == .on {
            activateSelectMode()
        } else {
            syncToolbarState(to: .none)
            annotationOverlay.activeTool = .none
        }
    }

    private func activateSelectMode() {
        syncToolbarState(to: .select)
        annotationOverlay.activeTool = .select
        window?.makeFirstResponder(annotationOverlay)
    }

    /// Edit › Copy (⌘C): copies the selected region of the base screenshot when
    /// there is one, otherwise the whole rendered image.
    @objc func copy(_ sender: Any?) { copyToClipboard() }

    /// Edit › Paste (⌘V): adds the pasteboard image as a new, selected image layer.
    @objc func paste(_ sender: Any?) {
        guard grabbitDocument.hasImage else { NSSound.beep(); return }
        annotationOverlay.finalizeEditing()
        let pb = NSPasteboard.general
        let baseSize = grabbitDocument.displayedBaseImage.size
        guard baseSize.width > 0, baseSize.height > 0 else { return }

        // Copies keep normalized coordinates, which only map back onto the
        // document they came from; pasted into another one they'd be stretched
        // to its proportions. There, paste the picture at its pixel size instead.
        let here = ObjectIdentifier(grabbitDocument)
        // With the pointer over the picture, the paste is centred on it;
        // otherwise (from the Edit menu, say) it goes where it always did.
        let pointer = pastePoint()

        // Our own copy of annotations: recreate them as the same kinds of object.
        if let copy = lastItemsCopy, copy.changeCount == pb.changeCount, copy.source == here {
            let offset: CGVector
            if let pointer, let bounds = copy.items.bounds {
                offset = PastePlacement.offset(moving: bounds, to: pointer)
            } else {
                let step = CGFloat(copy.pastes + 1)
                offset = CGVector(dx: step * 12 / max(1, annotationOverlay.imageDisplayRect.width),
                                  dy: -step * 12 / max(1, annotationOverlay.imageDisplayRect.height))
            }
            let ids = grabbitDocument.paste(copy.items, offset: offset)
            lastItemsCopy?.pastes += 1
            if annotationOverlay.activeTool != .select { activateSelectMode() }
            annotationOverlay.select(ids: ids)
            window?.makeFirstResponder(annotationOverlay)
            return
        }

        let last = lastRegionCopy.flatMap { $0.changeCount == pb.changeCount ? $0 : nil }
        if let last, last.source == here {
            // Our own copy, same document: paste near where it came from, nudged so it's visible.
            let nudge = CGSize(width: 12 / max(1, annotationOverlay.imageDisplayRect.width),
                               height: 12 / max(1, annotationOverlay.imageDisplayRect.height))
            addImageLayer(last.image, rect: pointer.map { PastePlacement.around($0, size: last.rect.size) }
                          ?? PastePlacement.nearOriginal(last.rect, nudge: nudge))
            return
        }
        // Our region copy from another document (pixel-exact, no PNG round-trip),
        // or whatever image is on the pasteboard.
        guard let image = last?.image
                ?? NSImage(pasteboard: pb)?.cgImage(forProposedRect: nil, context: nil, hints: nil)
        else { NSSound.beep(); return }
        let centred = PastePlacement.centred(pixelSize: CGSize(width: image.width, height: image.height),
                                             in: baseSize)
        addImageLayer(image, rect: pointer.map { PastePlacement.around($0, size: centred.size) } ?? centred)
    }

    /// Where the pointer is on the picture (normalized), when it's over the
    /// visible part of it; nil when it's elsewhere (the menu bar, the sidebar).
    private func pastePoint() -> CGPoint? {
        guard let win = window, win.isKeyWindow else { return nil }
        let inWindow = win.mouseLocationOutsideOfEventStream
        guard zoomScroll.bounds.contains(zoomScroll.convert(inWindow, from: nil)) else { return nil }
        let p = annotationOverlay.convert(inWindow, from: nil)
        guard annotationOverlay.imageDisplayRect.contains(p) else { return nil }
        return annotationOverlay.toNorm(p)
    }

    /// Edit › Copy to New Layer (⌘J): duplicates the selected region in place as
    /// a movable image layer, without touching the clipboard.
    @objc func copySelectionToLayer(_ sender: Any?) {
        guard let sel = annotationOverlay.selectionRect,
              let image = grabbitDocument.basePixels(in: sel) else { NSSound.beep(); return }
        addImageLayer(image, rect: sel)
    }

    private func addImageLayer(_ image: CGImage, rect: CGRect) {
        if annotationOverlay.activeTool != .select { activateSelectMode() }
        let layer = ImageLayer(zOrder: grabbitDocument.nextZOrder(), rect: rect, image: image)
        grabbitDocument.addImageLayer(layer)
        annotationOverlay.selectImageLayer(id: layer.id)
        window?.makeFirstResponder(annotationOverlay)
    }

    // MARK: - Flatten

    /// "Merge Selected into Layer": merge the selected items into one image layer.
    @objc func flattenSelectedToLayer(_ sender: Any?) {
        annotationOverlay.finalizeEditing()
        let ids = annotationOverlay.selectedAnnotationIDs
        guard !ids.isEmpty else { NSSound.beep(); return }
        guard let layerID = grabbitDocument.mergeIntoLayer(
                ids: ids, displayWidth: captureView.bounds.width) else { NSSound.beep(); return }
        if annotationOverlay.activeTool != .select { activateSelectMode() }
        annotationOverlay.selectImageLayer(id: layerID)
    }

    /// "Flatten Selected": bake the selected items into the screenshot.
    /// Only the selected items are baked. Anything left unbaked stays an
    /// annotation above the screenshot, so an item that was beneath the
    /// selection and overlaps it will now draw on top of it.
    @objc func flattenSelected(_ sender: Any?) {
        annotationOverlay.finalizeEditing()
        let ids = annotationOverlay.selectedAnnotationIDs
        guard !ids.isEmpty else { NSSound.beep(); return }
        annotationOverlay.clearSelection()
        grabbitDocument.bakeIntoBase(ids: ids, displayWidth: captureView.bounds.width)
    }

    /// "Flatten All": bake every annotation and layer into the screenshot.
    @objc func flattenAll(_ sender: Any?) {
        annotationOverlay.finalizeEditing()
        let ids = grabbitDocument.allAnnotationIDs
        guard !ids.isEmpty else { NSSound.beep(); return }
        annotationOverlay.clearSelection()
        grabbitDocument.bakeIntoBase(ids: ids, displayWidth: captureView.bounds.width)
    }

    // MARK: - OCR tool

    @objc private func toggleOCRTool(_ sender: NSButton) {
        if sender.state == .on {
            syncToolbarState(to: .ocr)
            annotationOverlay.activeTool = .ocr
            window?.makeFirstResponder(annotationOverlay)
        } else {
            syncToolbarState(to: .none)
            annotationOverlay.activeTool = .none
        }
    }

    private func performOCR(normRect: CGRect) {
        let img = grabbitDocument.currentImage

        guard let cgFull = img.cgImage(forProposedRect: nil, context: nil, hints: nil)
        else { return }

        // Use the actual CGImage pixel dimensions — these may differ from img.size
        // on Retina displays (e.g. img.size = 500×300 but cgImage = 1000×600).
        let cgW = CGFloat(cgFull.width)
        let cgH = CGFloat(cgFull.height)

        // normRect uses the overlay's coordinate convention: y=0 at the BOTTOM of
        // the image. CGImage.cropping(to:) uses y=0 at the TOP. Flip the Y axis.
        let pixelRect = CGRect(
            x:      normRect.origin.x * cgW,
            y:      (1.0 - normRect.origin.y - normRect.height) * cgH,
            width:  normRect.width  * cgW,
            height: normRect.height * cgH
        ).integral

        guard pixelRect.width > 1, pixelRect.height > 1,
              let cgCropped = cgFull.cropping(to: pixelRect)
        else { return }

        // Run Vision on a background thread so the UI stays responsive.
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true

            let handler = VNImageRequestHandler(cgImage: cgCropped, options: [:])
            var extractedText = ""
            do {
                try handler.perform([request])
                let observations = request.results ?? []
                extractedText = observations
                    .compactMap { $0.topCandidates(1).first?.string }
                    .joined(separator: "\n")
            } catch {
                NSLog("Grabbit: OCR failed: \(error)")
            }

            DispatchQueue.main.async {
                self?.showOCRResult(extractedText)
            }
        }
    }

    private func showOCRResult(_ text: String) {
        guard let win = window else { return }

        // ── Sheet window ────────────────────────────────────────────────────────
        let sheet = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 300),
            styleMask: [.titled],
            backing: .buffered,
            defer: false)
        sheet.title = "Extracted Text"

        let content = sheet.contentView!

        // ── Scrollable, editable text area ───────────────────────────────────────
        // NSTextView.scrollableTextView() returns a correctly wired scroll+text pair.
        let scrollView = NSTextView.scrollableTextView()
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        let textView = scrollView.documentView as! NSTextView

        textView.isEditable      = true
        textView.isSelectable    = true
        textView.isRichText      = false
        textView.font            = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
        textView.textColor       = .labelColor
        textView.backgroundColor = .textBackgroundColor
        textView.drawsBackground = true
        textView.textContainerInset = NSSize(width: 6, height: 6)
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled  = false
        textView.string = text.isEmpty ? "(No text detected)" : text

        // ── Buttons ──────────────────────────────────────────────────────────────
        let copyBtn = NSButton(title: "Copy", target: nil, action: nil)
        copyBtn.bezelStyle = .rounded
        copyBtn.translatesAutoresizingMaskIntoConstraints = false

        let closeBtn = NSButton(title: "Close", target: nil, action: nil)
        closeBtn.bezelStyle    = .rounded
        closeBtn.keyEquivalent = "\u{1b}"
        closeBtn.translatesAutoresizingMaskIntoConstraints = false

        let btnRow = NSStackView(views: [copyBtn, closeBtn])
        btnRow.orientation = .horizontal; btnRow.spacing = 8
        btnRow.translatesAutoresizingMaskIntoConstraints = false

        content.addSubview(scrollView)
        content.addSubview(btnRow)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: content.topAnchor, constant: 16),
            scrollView.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            scrollView.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),
            scrollView.bottomAnchor.constraint(equalTo: btnRow.topAnchor, constant: -12),
            btnRow.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),
            btnRow.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -16),
        ])

        // ── Button actions ───────────────────────────────────────────────────────
        copyBtn.target = self
        copyBtn.action = #selector(copyOCRText(_:))
        closeBtn.target = self
        closeBtn.action = #selector(dismissSheet(_:))

        // Stash the text view so the copy handler can read it.
        objc_setAssociatedObject(sheet, &OCRKeys.textView, textView, .OBJC_ASSOCIATION_RETAIN)

        win.beginSheet(sheet)
    }

    @objc private func copyOCRText(_ sender: Any?) {
        guard let sheet = window?.attachedSheet else { return }
        let textView = objc_getAssociatedObject(sheet, &OCRKeys.textView) as? NSTextView
        let str = textView?.string ?? ""
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(str, forType: .string)
    }

    // MARK: - Resize tool

    @objc private func resizeToolClicked(_ sender: NSButton) {
        // Resize is a momentary action, not a toggle — reset button state immediately.
        sender.state = .off
        showResizeDialog()
    }

    /// Hard upper bound on either dimension. 8192 × 8192 @ 4 bytes = 256 MB,
    /// which is already very large. Going beyond this risks OOM crashes.
    private static let resizeMaxPx: Int = 8192

    private func showResizeDialog() {
        guard let win = window else { return }
        let img = grabbitDocument.currentImage
        // Use the actual pixel dimensions from the CGImage backing, not NSImage.size
        // which is in points and would show half the real pixel count on Retina displays.
        let cgImg = img.cgImage(forProposedRect: nil, context: nil, hints: nil)
        let origW = cgImg.map { CGFloat($0.width)  } ?? img.size.width
        let origH = cgImg.map { CGFloat($0.height) } ?? img.size.height
        let maxPx = Self.resizeMaxPx

        // ── Sheet window ────────────────────────────────────────────────────────
        let sheet = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 185),
            styleMask: [.titled],
            backing: .buffered,
            defer: false)
        sheet.title = "Resize Image"

        let content = sheet.contentView!

        // ── Labels ──────────────────────────────────────────────────────────────
        let wLabel = NSTextField(labelWithString: "Width:")
        wLabel.alignment = .right
        wLabel.translatesAutoresizingMaskIntoConstraints = false

        let hLabel = NSTextField(labelWithString: "Height:")
        hLabel.alignment = .right
        hLabel.translatesAutoresizingMaskIntoConstraints = false

        let pxLabel1 = NSTextField(labelWithString: "px")
        pxLabel1.translatesAutoresizingMaskIntoConstraints = false
        let pxLabel2 = NSTextField(labelWithString: "px")
        pxLabel2.translatesAutoresizingMaskIntoConstraints = false

        // ── Text fields ─────────────────────────────────────────────────────────
        let wField = NSTextField()
        wField.stringValue = "\(Int(origW))"
        wField.alignment = .right
        wField.translatesAutoresizingMaskIntoConstraints = false
        wField.widthAnchor.constraint(equalToConstant: 72).isActive = true

        let hField = NSTextField()
        hField.stringValue = "\(Int(origH))"
        hField.alignment = .right
        hField.translatesAutoresizingMaskIntoConstraints = false
        hField.widthAnchor.constraint(equalToConstant: 72).isActive = true

        // ── Lock button ─────────────────────────────────────────────────────────
        let lockBtn = NSButton(checkboxWithTitle: "Lock aspect ratio", target: nil, action: nil)
        lockBtn.state = .on
        lockBtn.translatesAutoresizingMaskIntoConstraints = false

        // ── Warning label (hidden until a value exceeds the cap) ─────────────────
        let warningLabel = NSTextField(labelWithString: "Max \(maxPx) px per side.")
        warningLabel.textColor = .systemOrange
        warningLabel.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        warningLabel.translatesAutoresizingMaskIntoConstraints = false
        warningLabel.isHidden = true

        // ── Action buttons ───────────────────────────────────────────────────────
        let cancelBtn = NSButton(title: "Cancel", target: nil, action: nil)
        cancelBtn.bezelStyle = .rounded
        cancelBtn.keyEquivalent = "\u{1b}"
        cancelBtn.translatesAutoresizingMaskIntoConstraints = false

        let applyBtn = NSButton(title: "Apply", target: nil, action: nil)
        applyBtn.bezelStyle = .rounded
        applyBtn.keyEquivalent = "\r"
        applyBtn.translatesAutoresizingMaskIntoConstraints = false

        // ── Layout ───────────────────────────────────────────────────────────────
        let wRow = NSStackView(views: [wLabel, wField, pxLabel1])
        wRow.orientation = .horizontal; wRow.spacing = 6; wRow.alignment = .centerY
        wRow.translatesAutoresizingMaskIntoConstraints = false

        let hRow = NSStackView(views: [hLabel, hField, pxLabel2])
        hRow.orientation = .horizontal; hRow.spacing = 6; hRow.alignment = .centerY
        hRow.translatesAutoresizingMaskIntoConstraints = false

        let btnRow = NSStackView(views: [cancelBtn, applyBtn])
        btnRow.orientation = .horizontal; btnRow.spacing = 8
        btnRow.translatesAutoresizingMaskIntoConstraints = false

        // Align the two row labels to the same width.
        wLabel.widthAnchor.constraint(equalToConstant: 52).isActive = true
        hLabel.widthAnchor.constraint(equalToConstant: 52).isActive = true

        let stack = NSStackView(views: [wRow, hRow, lockBtn, warningLabel, btnRow])
        stack.orientation = .vertical; stack.spacing = 10; stack.alignment = .leading
        stack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: content.bottomAnchor, constant: -16),
            btnRow.trailingAnchor.constraint(equalTo: stack.trailingAnchor),
        ])

        // ── Validation helper ────────────────────────────────────────────────────
        // Shows the warning and updates the Apply button title if either value
        // exceeds the cap. Called after every field change.
        let validate = {
            let w = Int(wField.stringValue) ?? 0
            let h = Int(hField.stringValue) ?? 0
            let over = w > maxPx || h > maxPx
            warningLabel.isHidden = !over
            applyBtn.title = over ? "Apply (clamped)" : "Apply"
        }

        // ── Aspect-ratio enforcement ─────────────────────────────────────────────
        var updatingFields = false

        let wDelegate = ResizeFieldDelegate { [weak lockBtn] newVal in
            guard !updatingFields, lockBtn?.state == .on, origW > 0 else {
                validate(); return
            }
            updatingFields = true
            let ratio = origH / origW
            hField.stringValue = "\(max(1, Int(round(newVal * ratio))))"
            updatingFields = false
            validate()
        }
        let hDelegate = ResizeFieldDelegate { [weak lockBtn] newVal in
            guard !updatingFields, lockBtn?.state == .on, origH > 0 else {
                validate(); return
            }
            updatingFields = true
            let ratio = origW / origH
            wField.stringValue = "\(max(1, Int(round(newVal * ratio))))"
            updatingFields = false
            validate()
        }
        wField.delegate = wDelegate
        hField.delegate = hDelegate

        // ── Button actions ───────────────────────────────────────────────────────
        cancelBtn.target = self
        cancelBtn.action = #selector(dismissSheet(_:))

        applyBtn.target = self
        applyBtn.action = #selector(applyResizeFromSheet(_:))

        // Stash context on the sheet so the apply handler can read it.
        objc_setAssociatedObject(sheet, &ResizeKeys.wField,    wField,    .OBJC_ASSOCIATION_RETAIN)
        objc_setAssociatedObject(sheet, &ResizeKeys.hField,    hField,    .OBJC_ASSOCIATION_RETAIN)
        objc_setAssociatedObject(sheet, &ResizeKeys.wDelegate, wDelegate, .OBJC_ASSOCIATION_RETAIN)
        objc_setAssociatedObject(sheet, &ResizeKeys.hDelegate, hDelegate, .OBJC_ASSOCIATION_RETAIN)

        win.beginSheet(sheet)
    }

    @objc private func dismissSheet(_ sender: Any?) {
        guard let sheet = window?.attachedSheet else { return }
        window?.endSheet(sheet, returnCode: .cancel)
    }

    @objc private func applyResizeFromSheet(_ sender: Any?) {
        guard let sheet = window?.attachedSheet else { return }
        let wField = objc_getAssociatedObject(sheet, &ResizeKeys.wField) as? NSTextField
        let hField = objc_getAssociatedObject(sheet, &ResizeKeys.hField) as? NSTextField

        // Parse and hard-clamp to the safe maximum before doing any work.
        let maxPx = Self.resizeMaxPx
        let rawW = Int(wField?.stringValue ?? "0") ?? 0
        let rawH = Int(hField?.stringValue ?? "0") ?? 0
        let newW = CGFloat(min(maxPx, max(1, rawW)))
        let newH = CGFloat(min(maxPx, max(1, rawH)))

        window?.endSheet(sheet, returnCode: .OK)

        let img = grabbitDocument.currentImage
        guard let srcCG = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        // Compare against actual pixel dimensions, not point-based NSImage.size.
        guard newW != CGFloat(srcCG.width) || newH != CGFloat(srcCG.height) else { return }

        // Draw into a CGContext at exactly the requested pixel dimensions.
        guard let ctx = CGContext(
                data: nil,
                width: Int(newW), height: Int(newH),
                bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return }
        ctx.interpolationQuality = .high
        ctx.draw(srcCG, in: CGRect(x: 0, y: 0, width: newW, height: newH))
        guard let resizedCG = ctx.makeImage() else { return }
        // Set NSImage.size = pixel dimensions so the rest of the pipeline treats
        // size as pixels (1 pt = 1 px), consistent with how we write to disk.
        let resized = NSImage(cgImage: resizedCG, size: NSSize(width: newW, height: newH))

        grabbitDocument.applyResize(to: resized)
    }

    /// `normRect` is relative to the image as shown, like the annotations,
    /// which keep their place on the picture.
    private func applyCrop(normRect: CGRect) {
        grabbitDocument.setCanvas(shownRect: normRect, actionName: "Crop")
        deactivateCropTool()
    }

    // MARK: - Zoom

    @objc private func zoomIn() {
        let newMag = min(8.0, zoomScroll.magnification * 1.25)
        let center = CGPoint(x: zoomScroll.documentView!.frame.midX,
                             y: zoomScroll.documentView!.frame.midY)
        zoomScroll.setMagnification(newMag, centeredAt: center); updateZoomLabel()
    }

    @objc private func zoomOut() {
        let newMag = max(0.1, zoomScroll.magnification / 1.25)
        let center = CGPoint(x: zoomScroll.documentView!.frame.midX,
                             y: zoomScroll.documentView!.frame.midY)
        zoomScroll.setMagnification(newMag, centeredAt: center); updateZoomLabel()
    }

    // View menu: ⌘+ (and ⌘=) / ⌘−, routed via the responder chain.
    @objc func zoomInFromMenu(_ sender: Any?)  { zoomIn() }
    @objc func zoomOutFromMenu(_ sender: Any?) { zoomOut() }

    @objc private func zoomDidEnd(_ note: Notification) { updateZoomLabel() }

    func updateZoomLabel() {
        zoomLabel.stringValue = "\(Int(round(zoomScroll.magnification * 100)))%"
        annotationOverlay.needsDisplay = true   // handles are sized for the zoom
        canvasHandles?.refresh()
    }

    @objc private func canvasMoved(_ note: Notification) {
        canvasHandles?.refresh()
        // The picture moved under a still pointer: the lens shows what's under it now.
        if loupePoint != nil, let win = window {
            updateLoupe(at: annotationOverlay.convert(win.mouseLocationOutsideOfEventStream, from: nil))
        }
    }

    /// Compute and apply a magnification that fits the image comfortably in the
    /// visible scroll area, capped at 1.0 so we never zoom in past 100%.
    func applyFitZoom() {
        guard let img = grabbitDocument.currentImage as NSImage?,
              let scrollView = zoomScroll else { return }

        // image.size is stored in pixels (CaptureSession sets size = pixel dimensions).
        // NSImageView renders the image at image.size points at magnification=1, so a
        // 1840px capture occupies 1840pt in the document view. We compute the magnification
        // needed to fit those points into the visible scroll area.
        let imgW = img.size.width
        let imgH = img.size.height
        guard imgW > 0, imgH > 0 else { return }

        // Use scrollView.frame (reliable after layout) minus the canvas padding.
        let pad: CGFloat = 32
        let availW = scrollView.frame.width  - pad * 2
        let availH = scrollView.frame.height - pad * 2
        guard availW > 0, availH > 0 else { return }

        // Scale to fit, but never zoom in beyond 100%.
        let fitMag = min(1.0, min(availW / imgW, availH / imgH))
        let clampedMag = fitMag.clamped(to: scrollView.minMagnification...scrollView.maxMagnification)

        scrollView.magnification = clampedMag
        updateZoomLabel()
    }

    // MARK: - Sidebar control actions

    /// Border and shadow aren't undoable edits, but they're saved with the
    /// image, so mark it changed (which schedules an autosave).
    private func effectsEdited() { grabbitDocument.updateChangeCount(.changeDone) }

    @objc private func borderToggleChanged(_ btn: NSButton) {
        grabbitDocument.borderEnabled = btn.state == .on
        refreshBaseImage(); grabbitDocument.savePrefs(); effectsEdited()
    }

    @objc private func shadowToggleChanged(_ btn: NSButton) {
        grabbitDocument.shadowEnabled = btn.state == .on
        refreshShadow(); grabbitDocument.savePrefs(); effectsEdited()
    }

    @objc private func borderWeightChanged(_ s: NSSlider) {
        grabbitDocument.borderWeight = CGFloat(s.doubleValue)
        borderWeightLabel.stringValue = fmt(grabbitDocument.borderWeight)
        refreshBaseImage(); grabbitDocument.savePrefs(); effectsEdited()
    }

    @objc private func shadowXChanged(_ s: NSSlider) {
        grabbitDocument.shadowOffsetX = CGFloat(s.doubleValue)
        shadowXLabel.stringValue = fmt(grabbitDocument.shadowOffsetX)
        refreshShadow(); grabbitDocument.savePrefs(); effectsEdited()
    }

    @objc private func shadowYChanged(_ s: NSSlider) {
        grabbitDocument.shadowOffsetY = CGFloat(s.doubleValue)
        shadowYLabel.stringValue = fmt(grabbitDocument.shadowOffsetY)
        refreshShadow(); grabbitDocument.savePrefs(); effectsEdited()
    }

    @objc private func shadowBlurChanged(_ s: NSSlider) {
        grabbitDocument.shadowBlur = CGFloat(s.doubleValue)
        shadowBlurLabel.stringValue = fmt(grabbitDocument.shadowBlur)
        refreshShadow(); grabbitDocument.savePrefs(); effectsEdited()
    }

    @objc private func shadowOpacityChanged(_ s: NSSlider) {
        grabbitDocument.shadowOpacity = CGFloat(s.doubleValue) / 100
        shadowOpacityLabel.stringValue = fmtPct(grabbitDocument.shadowOpacity)
        refreshShadow(); grabbitDocument.savePrefs(); effectsEdited()
    }

    @objc private func arrowWeightChanged(_ s: NSSlider) {
        grabbitDocument.arrowWeight = max(1, CGFloat(s.doubleValue))
        annotationOverlay.currentWeight = grabbitDocument.arrowWeight
        annotationOverlay.updateSelected(weight: grabbitDocument.arrowWeight)
        arrowWeightLabel.stringValue = fmt(grabbitDocument.arrowWeight)
        grabbitDocument.savePrefs()
    }

    @objc private func arrowStyleChanged(_ popup: NSPopUpButton) {
        let d = grabbitDocument
        let heads = ArrowHead.allCases, lines = LineStyle.allCases
        d.arrowStartHead = heads[max(0, arrowStartPopup.indexOfSelectedItem)]
        d.arrowLineStyle = lines[max(0, arrowLinePopup.indexOfSelectedItem)]
        d.arrowEndHead   = heads[max(0, arrowEndPopup.indexOfSelectedItem)]
        annotationOverlay.currentStartHead = d.arrowStartHead
        annotationOverlay.currentLineStyle = d.arrowLineStyle
        annotationOverlay.currentEndHead   = d.arrowEndHead
        annotationOverlay.updateSelected(startHead: d.arrowStartHead, endHead: d.arrowEndHead,
                                         lineStyle: d.arrowLineStyle)
        d.savePrefs()
    }

    @objc private func textFontChanged(_ popup: NSPopUpButton) {
        let fonts = ["Helvetica-Bold", "Helvetica", "Arial-BoldMT", "ArialMT",
                     "Courier-Bold", "Courier", "TimesNewRomanPS-BoldMT",
                     "TimesNewRomanPSMT", "Georgia-Bold", "Georgia",
                     "Menlo-Bold", "Menlo-Regular", "Monaco"]
        guard popup.indexOfSelectedItem >= 0, popup.indexOfSelectedItem < fonts.count else { return }
        grabbitDocument.textFontName = fonts[popup.indexOfSelectedItem]
        annotationOverlay.currentFontName = grabbitDocument.textFontName
        annotationOverlay.updateSelectedText(fontName: grabbitDocument.textFontName)
        grabbitDocument.savePrefs()
    }

    @objc private func textFontSizeChanged(_ s: NSSlider) {
        grabbitDocument.textFontSize = CGFloat(s.doubleValue)
        textFontSizeLabel.stringValue = fmt(grabbitDocument.textFontSize)
        annotationOverlay.currentFontSize = grabbitDocument.textFontSize
        annotationOverlay.updateSelectedText(fontSize: grabbitDocument.textFontSize)
        grabbitDocument.savePrefs()
    }

    @objc private func textOutlineWeightChanged(_ s: NSSlider) {
        grabbitDocument.textOutlineWeight = CGFloat(s.doubleValue)
        textOutlineWeightLabel.stringValue = fmt(grabbitDocument.textOutlineWeight)
        annotationOverlay.currentOutlineWeight = grabbitDocument.textOutlineWeight
        annotationOverlay.updateSelectedText(outlineWeight: grabbitDocument.textOutlineWeight)
        grabbitDocument.savePrefs()
    }

    @objc private func shapeTypeChanged(_ picker: NSSegmentedControl) {
        guard shapeTypePickerOrder.indices.contains(picker.selectedSegment) else { return }
        grabbitDocument.shapeType = shapeTypePickerOrder[picker.selectedSegment]
        annotationOverlay.currentShapeType = grabbitDocument.shapeType
        annotationOverlay.updateSelectedShape(shapeType: grabbitDocument.shapeType)
        grabbitDocument.savePrefs()
    }

    @objc private func shapeBorderWeightChanged(_ s: NSSlider) {
        grabbitDocument.shapeBorderWeight = CGFloat(s.doubleValue.rounded())   // the label shows whole numbers
        shapeBorderWeightLabel.stringValue = fmt(grabbitDocument.shapeBorderWeight)
        annotationOverlay.currentBorderWeight = grabbitDocument.shapeBorderWeight
        annotationOverlay.updateSelectedShape(borderWeight: grabbitDocument.shapeBorderWeight)
        grabbitDocument.savePrefs()
    }

    @objc private func blurIntensityChanged(_ s: NSSlider) {
        let intensity = CGFloat(s.doubleValue)
        blurIntensityLabel.stringValue = "\(Int(intensity))"
        annotationOverlay.currentBlurIntensity = intensity
        annotationOverlay.updateSelectedBlur(intensity: intensity)
        annotationOverlay.needsDisplay = true
    }

    @objc private func blurStyleChanged(_ popup: NSPopUpButton) {
        let style: BlurStyle = popup.indexOfSelectedItem == 0 ? .blur : .pixelate
        annotationOverlay.currentBlurStyle = style
        annotationOverlay.updateSelectedBlur(style: style)
        annotationOverlay.needsDisplay = true
    }

    @objc private func highlightOpacityChanged(_ s: NSSlider) {
        grabbitDocument.highlightOpacity = CGFloat(s.doubleValue) / 100
        highlightOpacityLabel.stringValue = fmtPct(grabbitDocument.highlightOpacity)
        annotationOverlay.currentHighlightOpacity = grabbitDocument.highlightOpacity
        annotationOverlay.updateSelectedHighlight(opacity: grabbitDocument.highlightOpacity)
        annotationOverlay.needsDisplay = true
    }

    @objc private func spotlightShapeChanged(_ popup: NSPopUpButton) {
        let types: [ShapeType] = [.rectangle, .circle, .roundedRectangle]
        guard popup.indexOfSelectedItem >= 0, popup.indexOfSelectedItem < types.count else { return }
        grabbitDocument.spotlightShapeType = types[popup.indexOfSelectedItem]
        annotationOverlay.currentSpotlightShapeType = grabbitDocument.spotlightShapeType
        annotationOverlay.updateSelectedSpotlight(shapeType: grabbitDocument.spotlightShapeType)
        annotationOverlay.needsDisplay = true
    }

    @objc private func spotlightOpacityChanged(_ s: NSSlider) {
        grabbitDocument.spotlightOverlayOpacity = CGFloat(s.doubleValue) / 100
        spotlightOpacityLabel.stringValue = fmtPct(grabbitDocument.spotlightOverlayOpacity)
        annotationOverlay.currentSpotlightOverlayOpacity = grabbitDocument.spotlightOverlayOpacity
        annotationOverlay.updateSelectedSpotlight(overlayOpacity: grabbitDocument.spotlightOverlayOpacity)
        annotationOverlay.needsDisplay = true
    }

    @objc private func stepDiameterChanged(_ s: NSSlider) {
        grabbitDocument.stepDiameter = CGFloat(s.doubleValue)
        stepDiameterLabel.stringValue = fmt(grabbitDocument.stepDiameter)
        annotationOverlay.currentStepDiameter = grabbitDocument.stepDiameter
        annotationOverlay.updateSelectedStep(diameter: grabbitDocument.stepDiameter)
        annotationOverlay.needsDisplay = true
        grabbitDocument.savePrefs()
    }

    @objc private func stepNumberChanged(_ field: NSTextField) {
        let n = max(1, min(99, field.integerValue))
        field.integerValue = n
        annotationOverlay.updateSelectedStep(number: n)
        annotationOverlay.needsDisplay = true
    }

    // MARK: - Balloon properties

    @objc private func balloonShapeChanged(_ picker: NSSegmentedControl) {
        guard shapeTypePickerOrder.indices.contains(picker.selectedSegment) else { return }
        grabbitDocument.balloonShapeType = shapeTypePickerOrder[picker.selectedSegment]
        annotationOverlay.currentBalloonShapeType = grabbitDocument.balloonShapeType
        annotationOverlay.updateSelectedBalloon(shapeType: grabbitDocument.balloonShapeType)
        grabbitDocument.savePrefs()
    }

    @objc private func balloonFontChanged(_ popup: NSPopUpButton) {
        guard Self.balloonFontNames.indices.contains(popup.indexOfSelectedItem) else { return }
        grabbitDocument.balloonFontName = Self.balloonFontNames[popup.indexOfSelectedItem]
        annotationOverlay.currentBalloonFontName = grabbitDocument.balloonFontName
        annotationOverlay.updateSelectedBalloon(fontName: grabbitDocument.balloonFontName)
        grabbitDocument.savePrefs()
    }

    @objc private func balloonFontSizeChanged(_ s: NSSlider) {
        grabbitDocument.balloonFontSize = CGFloat(s.doubleValue.rounded())
        balloonFontSizeLabel.stringValue = fmt(grabbitDocument.balloonFontSize)
        annotationOverlay.currentBalloonFontSize = grabbitDocument.balloonFontSize
        annotationOverlay.updateSelectedBalloon(fontSize: grabbitDocument.balloonFontSize)
        grabbitDocument.savePrefs()
    }

    @objc private func balloonBorderWeightChanged(_ s: NSSlider) {
        grabbitDocument.balloonBorderWeight = CGFloat(s.doubleValue.rounded())
        balloonBorderWeightLabel.stringValue = fmt(grabbitDocument.balloonBorderWeight)
        annotationOverlay.currentBalloonBorderWeight = grabbitDocument.balloonBorderWeight
        annotationOverlay.updateSelectedBalloon(borderWeight: grabbitDocument.balloonBorderWeight)
        grabbitDocument.savePrefs()
    }

    @objc private func balloonOpacityChanged(_ s: NSSlider) {
        grabbitDocument.balloonOpacity = CGFloat(s.doubleValue.rounded()) / 100
        balloonOpacityLabel.stringValue = fmtPct(grabbitDocument.balloonOpacity)
        annotationOverlay.currentBalloonOpacity = grabbitDocument.balloonOpacity
        annotationOverlay.updateSelectedBalloon(opacity: grabbitDocument.balloonOpacity)
        grabbitDocument.savePrefs()
    }

    // MARK: - Fill

    @objc private func fillToleranceChanged(_ s: NSSlider) {
        fillTolerance = CGFloat(s.doubleValue.rounded()) / 100
        fillToleranceLabel.stringValue = fmtPct(fillTolerance)
        saveDouble(Double(fillTolerance), key: Prefs.fillTolerance)
    }

    @objc private func fillGlobalChanged(_ b: NSButton) {
        fillGlobal = b.state == .on
        UserDefaults.standard.set(fillGlobal, forKey: Prefs.fillGlobal)
    }

    private func performFill(at point: CGPoint) {
        let style = FillStyle(color: fillColor, tolerance: fillTolerance, global: fillGlobal)
        if grabbitDocument.fill(at: point, color: fillColor, tolerance: fillTolerance, global: fillGlobal) {
            StyleLibraries.fills.record(style)
        }
    }

    /// Shows the lens over `point` (in the overlay's coordinates) when it's
    /// over the picture, or hides it.
    private func updateLoupe(at point: CGPoint?) {
        loupePoint = point
        guard let point, fillLensOn, annotationOverlay.activeTool == .fill,
              annotationOverlay.imageDisplayRect.contains(point),
              let (image, x, y) = grabbitDocument.basePixel(at: annotationOverlay.toNorm(point)) else {
            loupe.hide()
            annotationOverlay.fillLensShowing = false
            return
        }
        loupe.show(at: canvas.convert(point, from: annotationOverlay), image: image, x: x, y: y)
        annotationOverlay.fillLensShowing = true
    }

    /// Z with the Fill tool: the lens on or off.
    private func toggleFillLens() {
        fillLensOn.toggle()
        UserDefaults.standard.set(fillLensOn, forKey: Prefs.fillLens)
        if let win = window {
            let p = annotationOverlay.convert(win.mouseLocationOutsideOfEventStream, from: nil)
            updateLoupe(at: annotationOverlay.bounds.contains(p) ? p : nil)
        }
        annotationOverlay.refreshCursor()
    }

    /// Makes `s` the fill tool's settings.
    private func applyFillStyle(_ s: FillStyle) {
        fillColor = s.color.nsColor; fillTolerance = CGFloat(s.tolerance); fillGlobal = s.global
        saveColor(fillColor, key: Prefs.fillColor)
        saveDouble(Double(fillTolerance), key: Prefs.fillTolerance)
        UserDefaults.standard.set(fillGlobal, forKey: Prefs.fillGlobal)
        fillColorWell.color             = fillColor
        fillToleranceSlider.doubleValue = Double(fillTolerance * 100)
        fillToleranceLabel.stringValue  = fmtPct(fillTolerance)
        fillGlobalToggle.state          = fillGlobal ? .on : .off
    }

    // MARK: - Recent styles

    private func reloadStylePanels() {
        textStylesPanel.items = StyleLibraries.texts.entries.map { e in
            .init(pinned: e.pinned, tooltip: e.style.summary, draw: { e.style.drawPreview(in: $0) })
        }
        fillStylesPanel.items = StyleLibraries.fills.entries.map { e in
            .init(pinned: e.pinned, tooltip: e.style.summary, draw: { e.style.drawPreview(in: $0) })
        }
        arrowStylesPanel.items = StyleLibraries.arrows.entries.map { e in
            .init(pinned: e.pinned, tooltip: e.style.summary, draw: { e.style.drawPreview(in: $0) })
        }
        shapeStylesPanel.items = StyleLibraries.shapes.entries.map { e in
            .init(pinned: e.pinned, tooltip: e.style.summary, draw: { e.style.drawPreview(in: $0) })
        }
        balloonStylesPanel.items = StyleLibraries.balloons.entries.map { e in
            .init(pinned: e.pinned, tooltip: e.style.summary, draw: { e.style.drawPreview(in: $0) })
        }
    }

    /// Shows an arrow style in the sidebar's arrow controls.
    private func syncArrowControls(_ s: ArrowStyle) {
        arrowWeightSlider.doubleValue = s.weight
        arrowWeightLabel.stringValue  = fmt(CGFloat(s.weight))
        arrowColorWell.color          = s.color.nsColor
        arrowStartPopup.selectItem(at: ArrowHead.allCases.firstIndex(of: s.startHead) ?? 0)
        arrowLinePopup.selectItem(at: LineStyle.allCases.firstIndex(of: s.lineStyle) ?? 0)
        arrowEndPopup.selectItem(at: ArrowHead.allCases.firstIndex(of: s.endHead) ?? 0)
    }

    /// Makes `s` the style for new arrows and applies it to the selected arrows.
    private func applyArrowStyle(_ s: ArrowStyle) {
        let d = grabbitDocument
        d.arrowWeight    = CGFloat(s.weight)
        d.arrowColor     = s.color.nsColor
        d.arrowStartHead = s.startHead
        d.arrowEndHead   = s.endHead
        d.arrowLineStyle = s.lineStyle
        d.savePrefs()
        rewireArrowDefaults(from: d)
        syncArrowControls(s)

        let ids = annotationOverlay.selectedAnnotationIDs
        let targets = d.arrows.filter { ids.contains($0.id) }.map(\.id)
        guard !targets.isEmpty else { return }
        for id in targets {
            d.updateArrow(id: id, weight: d.arrowWeight, color: d.arrowColor, startHead: s.startHead,
                          endHead: s.endHead, lineStyle: s.lineStyle)
        }
        d.undoManager?.setActionName("Apply Style")
    }

    private func rewireArrowDefaults(from d: GrabbitDocument) {
        annotationOverlay.currentWeight    = d.arrowWeight
        annotationOverlay.currentColor     = d.arrowColor
        annotationOverlay.currentStartHead = d.arrowStartHead
        annotationOverlay.currentEndHead   = d.arrowEndHead
        annotationOverlay.currentLineStyle = d.arrowLineStyle
    }

    /// A pop-up of pictures (no titles), for the arrow style controls.
    private static func makeArrowStylePopup(_ items: [(NSImage, String)]) -> NSPopUpButton {
        let p = NSPopUpButton(frame: .zero, pullsDown: false)
        p.controlSize = .small
        p.imagePosition = .imageOnly
        for (image, name) in items {
            let item = NSMenuItem(title: "", action: nil, keyEquivalent: "")
            item.image = image
            item.toolTip = name
            item.setAccessibilityLabel(name)
            p.menu?.addItem(item)
        }
        return p
    }

    /// A small template picture of an arrow style, for the pop-ups.
    static func arrowStyleIcon(startHead: ArrowHead, endHead: ArrowHead, lineStyle: LineStyle) -> NSImage {
        let size = NSSize(width: 30, height: 14)
        let image = NSImage(size: size, flipped: false) { b in
            ArrowGeometry.draw(start: CGPoint(x: b.minX + 4, y: b.midY), end: CGPoint(x: b.maxX - 4, y: b.midY),
                               bend: nil, startHead: startHead, endHead: endHead, lineStyle: lineStyle,
                               weight: 1.5, color: .black, headLength: 6)
            return true
        }
        image.isTemplate = true
        return image
    }

    /// Makes `s` the style for new shapes and applies it to the selected shapes.
    private func applyTextStyle(_ s: TextStyle) {
        let d = grabbitDocument
        let ids = annotationOverlay.selectedAnnotationIDs
        d.applyTextStyle(s, to: d.textAnnotations.filter { ids.contains($0.id) }.map(\.id))
        // Selected texts now have this style: don't record it again on deselect.
        if let sel = textStyleAtSelect, ids.contains(sel.id) { textStyleAtSelect = (sel.id, s) }
        annotationOverlay.currentFontName      = d.textFontName
        annotationOverlay.currentFontSize      = d.textFontSize
        annotationOverlay.currentFontColor     = d.textFontColor
        annotationOverlay.currentOutlineColor  = d.textOutlineColor
        annotationOverlay.currentOutlineWeight = d.textOutlineWeight
        if let idx = Self.balloonFontNames.firstIndex(of: d.textFontName) { textFontPopup.selectItem(at: idx) }
        textFontSizeSlider.doubleValue     = Double(d.textFontSize)
        textFontSizeLabel.stringValue      = fmt(d.textFontSize)
        textFontColorWell.color            = d.textFontColor
        textOutlineColorWell.color         = d.textOutlineColor
        textOutlineWeightSlider.doubleValue = Double(d.textOutlineWeight)
        textOutlineWeightLabel.stringValue = fmt(d.textOutlineWeight)
    }

    private func applyShapeStyle(_ s: ShapeStyle) {
        let d = grabbitDocument
        d.shapeType         = s.shapeType.shapeType
        d.shapeBorderWeight = CGFloat(s.borderWeight)
        d.shapeBorderColor  = s.borderColor.nsColor
        d.shapeFillColor    = s.fillColor.nsColor
        d.savePrefs()
        annotationOverlay.currentShapeType    = d.shapeType
        annotationOverlay.currentBorderWeight = d.shapeBorderWeight
        annotationOverlay.currentBorderColor  = d.shapeBorderColor
        annotationOverlay.currentFillColor    = d.shapeFillColor
        annotationOverlay.currentCornerRadius = CGFloat(s.cornerRadius)
        shapeTypePicker.selectedSegment     = shapeTypePickerOrder.firstIndex(of: d.shapeType) ?? 0
        shapeBorderWeightSlider.doubleValue = s.borderWeight
        shapeBorderWeightLabel.stringValue  = fmt(d.shapeBorderWeight)
        shapeBorderColorWell.color          = d.shapeBorderColor
        shapeFillColorWell.color            = d.shapeFillColor

        let ids = annotationOverlay.selectedAnnotationIDs
        let targets = d.shapes.filter { ids.contains($0.id) }.map(\.id)
        guard !targets.isEmpty else { return }
        for id in targets {
            d.updateShape(id: id, shapeType: d.shapeType, borderWeight: d.shapeBorderWeight,
                          borderColor: d.shapeBorderColor, fillColor: d.shapeFillColor,
                          cornerRadius: CGFloat(s.cornerRadius))
        }
        d.undoManager?.setActionName("Apply Style")
    }

    /// Makes `s` the style for new balloons and applies it to the selected balloons.
    private func applyBalloonStyle(_ s: BalloonStyle) {
        let d = grabbitDocument
        d.balloonShapeType    = s.shapeType.shapeType
        d.balloonFontName     = s.fontName
        d.balloonFontSize     = CGFloat(s.fontSize)
        d.balloonTextColor    = s.textColor.nsColor
        d.balloonBorderWeight = CGFloat(s.borderWeight)
        d.balloonBorderColor  = s.borderColor.nsColor
        d.balloonFillColor    = s.fillColor.nsColor
        d.balloonOpacity      = CGFloat(s.opacity)
        d.savePrefs()
        applyBalloonDefaults(from: d)
        syncBalloonControls(shapeType: d.balloonShapeType, fontName: d.balloonFontName,
                            fontSize: d.balloonFontSize, textColor: d.balloonTextColor,
                            borderWeight: d.balloonBorderWeight, borderColor: d.balloonBorderColor,
                            fillColor: d.balloonFillColor, opacity: d.balloonOpacity)

        let targets = annotationOverlay.selectedBalloonIDs
        guard !targets.isEmpty else { return }
        for id in targets {
            d.updateBalloon(id: id, shapeType: d.balloonShapeType, fontName: d.balloonFontName,
                            fontSize: d.balloonFontSize, textColor: d.balloonTextColor,
                            borderWeight: d.balloonBorderWeight, borderColor: d.balloonBorderColor,
                            fillColor: d.balloonFillColor, opacity: d.balloonOpacity,
                            actionName: "Apply Style")
        }
        annotationOverlay.balloonStyleDidChange()
    }

    /// Shows the given balloon settings in the sidebar controls.
    private func syncBalloonControls(shapeType: ShapeType, fontName: String, fontSize: CGFloat,
                                     textColor: NSColor, borderWeight: CGFloat, borderColor: NSColor,
                                     fillColor: NSColor, opacity: CGFloat) {
        balloonShapePicker.selectedSegment = shapeTypePickerOrder.firstIndex(of: shapeType) ?? 0
        if let idx = Self.balloonFontNames.firstIndex(of: fontName) { balloonFontPopup.selectItem(at: idx) }
        balloonFontSizeSlider.doubleValue     = Double(fontSize)
        balloonFontSizeLabel.stringValue      = fmt(fontSize)
        balloonTextColorWell.color            = textColor
        balloonBorderWeightSlider.doubleValue = Double(borderWeight)
        balloonBorderWeightLabel.stringValue  = fmt(borderWeight)
        balloonBorderColorWell.color          = borderColor
        balloonFillColorWell.color            = fillColor
        balloonOpacitySlider.doubleValue      = Double(opacity * 100)
        balloonOpacityLabel.stringValue       = fmtPct(opacity)
    }

    /// Copies a document's balloon defaults into the overlay's settings for new balloons.
    private func applyBalloonDefaults(from doc: GrabbitDocument) {
        annotationOverlay.currentBalloonShapeType    = doc.balloonShapeType
        annotationOverlay.currentBalloonFontName     = doc.balloonFontName
        annotationOverlay.currentBalloonFontSize     = doc.balloonFontSize
        annotationOverlay.currentBalloonTextColor    = doc.balloonTextColor
        annotationOverlay.currentBalloonBorderWeight = doc.balloonBorderWeight
        annotationOverlay.currentBalloonBorderColor  = doc.balloonBorderColor
        annotationOverlay.currentBalloonFillColor    = doc.balloonFillColor
        annotationOverlay.currentBalloonOpacity      = doc.balloonOpacity
    }

    // MARK: - NSTextFieldDelegate

    func controlTextDidEndEditing(_ obj: Notification) {
        guard let field = obj.object as? NSTextField, field === stepNumberField else { return }
        let n = max(1, min(99, field.integerValue))
        field.integerValue = n
        annotationOverlay.updateSelectedStep(number: n)
        annotationOverlay.needsDisplay = true
    }

    @objc private func colorPanelChanged() {
        if borderColorWell.isActive {
            grabbitDocument.borderColor = borderColorWell.color; refreshBaseImage(); effectsEdited()
        } else if shadowColorWell.isActive {
            grabbitDocument.shadowColor = shadowColorWell.color; refreshShadow(); effectsEdited()
        } else if arrowColorWell.isActive {
            grabbitDocument.arrowColor = arrowColorWell.color
            annotationOverlay.currentColor = grabbitDocument.arrowColor
            annotationOverlay.updateSelected(color: grabbitDocument.arrowColor)
        } else if textFontColorWell.isActive {
            grabbitDocument.textFontColor = textFontColorWell.color
            annotationOverlay.currentFontColor = grabbitDocument.textFontColor
            annotationOverlay.updateSelectedText(fontColor: grabbitDocument.textFontColor)
        } else if textOutlineColorWell.isActive {
            grabbitDocument.textOutlineColor = textOutlineColorWell.color
            annotationOverlay.currentOutlineColor = grabbitDocument.textOutlineColor
            annotationOverlay.updateSelectedText(outlineColor: grabbitDocument.textOutlineColor)
        } else if shapeBorderColorWell.isActive {
            grabbitDocument.shapeBorderColor = shapeBorderColorWell.color
            annotationOverlay.currentBorderColor = grabbitDocument.shapeBorderColor
            annotationOverlay.updateSelectedShape(borderColor: grabbitDocument.shapeBorderColor)
        } else if shapeFillColorWell.isActive {
            grabbitDocument.shapeFillColor = shapeFillColorWell.color
            annotationOverlay.currentFillColor = grabbitDocument.shapeFillColor
            annotationOverlay.updateSelectedShape(fillColor: grabbitDocument.shapeFillColor)
        } else if fillColorWell.isActive {
            fillColor = fillColorWell.color
            saveColor(fillColor, key: Prefs.fillColor)
        } else if highlightColorWell.isActive {
            grabbitDocument.highlightColor = highlightColorWell.color
            annotationOverlay.currentHighlightColor = grabbitDocument.highlightColor
            annotationOverlay.updateSelectedHighlight(color: grabbitDocument.highlightColor)
        } else if spotlightOverlayColorWell.isActive {
            grabbitDocument.spotlightOverlayColor = spotlightOverlayColorWell.color
            annotationOverlay.currentSpotlightOverlayColor = grabbitDocument.spotlightOverlayColor
            annotationOverlay.updateSelectedSpotlight(overlayColor: grabbitDocument.spotlightOverlayColor)
            annotationOverlay.needsDisplay = true
        } else if stepFillColorWell.isActive {
            grabbitDocument.stepFillColor = stepFillColorWell.color
            annotationOverlay.currentStepFillColor = grabbitDocument.stepFillColor
            annotationOverlay.updateSelectedStep(fillColor: grabbitDocument.stepFillColor)
            annotationOverlay.needsDisplay = true
        } else if stepTextColorWell.isActive {
            grabbitDocument.stepTextColor = stepTextColorWell.color
            annotationOverlay.currentStepTextColor = grabbitDocument.stepTextColor
            annotationOverlay.updateSelectedStep(textColor: grabbitDocument.stepTextColor)
            annotationOverlay.needsDisplay = true
        } else if balloonTextColorWell.isActive {
            grabbitDocument.balloonTextColor = balloonTextColorWell.color
            annotationOverlay.currentBalloonTextColor = grabbitDocument.balloonTextColor
            annotationOverlay.updateSelectedBalloon(textColor: grabbitDocument.balloonTextColor)
        } else if balloonBorderColorWell.isActive {
            grabbitDocument.balloonBorderColor = balloonBorderColorWell.color
            annotationOverlay.currentBalloonBorderColor = grabbitDocument.balloonBorderColor
            annotationOverlay.updateSelectedBalloon(borderColor: grabbitDocument.balloonBorderColor)
        } else if balloonFillColorWell.isActive {
            grabbitDocument.balloonFillColor = balloonFillColorWell.color
            annotationOverlay.currentBalloonFillColor = grabbitDocument.balloonFillColor
            annotationOverlay.updateSelectedBalloon(fillColor: grabbitDocument.balloonFillColor)
        }
        grabbitDocument.savePrefs()
    }

    // MARK: - Library sync helpers (called from EditorWindowController+Library.swift)

    /// Resets all annotation overlay drawing state to match a document's settings.
    func rewireOverlayState(from doc: GrabbitDocument) {
        rewireArrowDefaults(from: doc)
        annotationOverlay.currentFontName            = doc.textFontName
        annotationOverlay.currentFontSize            = doc.textFontSize
        annotationOverlay.currentFontColor           = doc.textFontColor
        annotationOverlay.currentOutlineColor        = doc.textOutlineColor
        annotationOverlay.currentOutlineWeight       = doc.textOutlineWeight
        annotationOverlay.currentShapeType           = doc.shapeType
        annotationOverlay.currentBorderWeight        = doc.shapeBorderWeight
        annotationOverlay.currentBorderColor         = doc.shapeBorderColor
        annotationOverlay.currentFillColor           = doc.shapeFillColor
        annotationOverlay.currentHighlightColor      = doc.highlightColor
        annotationOverlay.currentHighlightOpacity    = doc.highlightOpacity
        annotationOverlay.currentSpotlightOverlayColor   = doc.spotlightOverlayColor
        annotationOverlay.currentSpotlightOverlayOpacity = doc.spotlightOverlayOpacity
        annotationOverlay.currentSpotlightShapeType      = doc.spotlightShapeType
        annotationOverlay.currentStepDiameter        = doc.stepDiameter
        annotationOverlay.currentStepFillColor       = doc.stepFillColor
        annotationOverlay.currentStepTextColor       = doc.stepTextColor
        applyBalloonDefaults(from: doc)
        annotationOverlay.activeTool = .none
    }

    /// Pushes a document's model state into all sidebar controls.
    func syncSidebarToDocument(_ doc: GrabbitDocument) {
        borderToggle.state      = doc.borderEnabled ? .on : .off
        shadowToggle.state      = doc.shadowEnabled ? .on : .off
        borderWeightSlider.doubleValue  = Double(doc.borderWeight)
        borderWeightLabel.stringValue   = fmt(doc.borderWeight)
        borderColorWell.color           = doc.borderColor
        shadowXSlider.doubleValue       = Double(doc.shadowOffsetX)
        shadowXLabel.stringValue        = fmt(doc.shadowOffsetX)
        shadowYSlider.doubleValue       = Double(doc.shadowOffsetY)
        shadowYLabel.stringValue        = fmt(doc.shadowOffsetY)
        shadowBlurSlider.doubleValue    = Double(doc.shadowBlur)
        shadowBlurLabel.stringValue     = fmt(doc.shadowBlur)
        shadowColorWell.color           = doc.shadowColor
        shadowOpacitySlider.doubleValue = Double(doc.shadowOpacity * 100)
        shadowOpacityLabel.stringValue  = fmtPct(doc.shadowOpacity)

        syncArrowControls(ArrowStyle(weight: doc.arrowWeight, color: doc.arrowColor,
                                     startHead: doc.arrowStartHead, endHead: doc.arrowEndHead,
                                     lineStyle: doc.arrowLineStyle))

        let fontList = ["Helvetica-Bold", "Helvetica", "Arial-BoldMT", "ArialMT",
                        "Courier-Bold", "Courier", "TimesNewRomanPS-BoldMT",
                        "TimesNewRomanPSMT", "Georgia-Bold", "Georgia",
                        "Menlo-Bold", "Menlo-Regular", "Monaco"]
        if let idx = fontList.firstIndex(of: doc.textFontName) {
            textFontPopup.selectItem(at: idx)
        }
        textFontSizeSlider.doubleValue      = Double(doc.textFontSize)
        textFontSizeLabel.stringValue       = fmt(doc.textFontSize)
        textFontColorWell.color             = doc.textFontColor
        textOutlineColorWell.color          = doc.textOutlineColor
        textOutlineWeightSlider.doubleValue = Double(doc.textOutlineWeight)
        textOutlineWeightLabel.stringValue  = fmt(doc.textOutlineWeight)

        shapeTypePicker.selectedSegment = shapeTypePickerOrder.firstIndex(of: doc.shapeType) ?? 0
        shapeBorderWeightSlider.doubleValue = Double(doc.shapeBorderWeight)
        shapeBorderWeightLabel.stringValue  = fmt(doc.shapeBorderWeight)
        shapeBorderColorWell.color          = doc.shapeBorderColor
        shapeFillColorWell.color            = doc.shapeFillColor

        highlightColorWell.color            = doc.highlightColor
        highlightOpacitySlider.doubleValue  = Double(doc.highlightOpacity * 100)
        highlightOpacityLabel.stringValue   = fmtPct(doc.highlightOpacity)

        let spotlightShapeTypes: [ShapeType] = [.rectangle, .circle, .roundedRectangle]  // popup order
        if let idx = spotlightShapeTypes.firstIndex(of: doc.spotlightShapeType) {
            spotlightShapePopup.selectItem(at: idx)
        }
        spotlightOverlayColorWell.color    = doc.spotlightOverlayColor
        spotlightOpacitySlider.doubleValue = Double(doc.spotlightOverlayOpacity * 100)
        spotlightOpacityLabel.stringValue  = fmtPct(doc.spotlightOverlayOpacity)

        stepDiameterSlider.doubleValue = Double(doc.stepDiameter)
        stepDiameterLabel.stringValue  = fmt(doc.stepDiameter)
        stepFillColorWell.color        = doc.stepFillColor
        stepTextColorWell.color        = doc.stepTextColor
        let nextStep = min(99, (doc.stepBadges.map { $0.number }.max() ?? 0) + 1)
        stepNumberField.integerValue = nextStep
        stepNumberField.isEditable   = false

        syncBalloonControls(shapeType: doc.balloonShapeType, fontName: doc.balloonFontName,
                            fontSize: doc.balloonFontSize, textColor: doc.balloonTextColor,
                            borderWeight: doc.balloonBorderWeight, borderColor: doc.balloonBorderColor,
                            fillColor: doc.balloonFillColor, opacity: doc.balloonOpacity)
    }

    /// Deactivates all toolbar/annotation tool buttons; called when switching entries.
    func syncToolbarStateForSwitch() {
        arrowToolButton.state     = .off
        textToolButton.state      = .off
        shapeToolButton.state     = .off
        blurToolButton.state      = .off
        highlightToolButton.state = .off
        fillToolButton.state      = .off
        ocrToolButton.state       = .off
        spotlightToolButton.state = .off
        stepToolButton.state      = .off
        selectToolButton.state    = .off
        balloonToolButton.state   = .off
        cropToolButton.state      = .off
        toolMode                  = .none
        sidebar.setToolMode(.none)
    }

    /// Hides the crop overlay and resets the crop button; called when switching entries.
    func deactivateCropToolForSwitch() {
        cropToolButton.state = .off
        cropOverlay.isHidden = true
        cropOverlay.reset()
        canvasHandles?.refresh()
    }

    // MARK: - Save / Copy

    @objc func copyImage(_ sender: Any?) { copyToClipboard() }

    /// Exports the current image as a flat PNG/JPEG/TIFF (annotations are baked in).
    @objc func saveAs(_ sender: Any?) {
        annotationOverlay.finalizeEditing()
        guard let win = window else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png, .jpeg, .tiff]
        panel.title = "Export Image"
        panel.nameFieldStringValue = grabbitDocument.fileURL?.lastPathComponent ?? "capture.png"
        panel.isExtensionHidden = false
        panel.beginSheetModal(for: win) { [weak self] response in
            guard let self, response == .OK, let url = panel.url else { return }
            do {
                try self.grabbitDocument.write(to: url, ofType: url.pathExtension)
                self.grabbitDocument.fileURL = url
            } catch {
                self.grabbitDocument.presentError(error)
            }
        }
    }

    /// Saves annotations to the .grabbit sidecar (Cmd+S). The base PNG is only
    /// rewritten when the image itself changed (e.g. crop or resize); to export
    /// a flat image use Export… (Cmd+Shift+S).
    @objc func save(_ sender: Any?) {
        annotationOverlay.finalizeEditing()
        stashCurrentEntry()
        grabbitDocument.updateChangeCount(.changeCleared)
    }

    /// Copies what's selected (when `region` is true): the selected screenshot
    /// area, or else the selected items / layers as they look. With nothing
    /// selected (or `region` false) it copies the whole rendered image.
    private func copyToClipboard(region: Bool = true) {
        annotationOverlay.finalizeEditing()
        let pb = NSPasteboard.general
        func put(_ image: CGImage, from rect: CGRect) {
            pb.clearContents()
            pb.writeObjects([NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))])
            // so ⌘V pastes it back in place
            lastRegionCopy = (image, rect, pb.changeCount, ObjectIdentifier(grabbitDocument))
        }
        if region, let sel = annotationOverlay.selectionRect {
            guard let pixels = grabbitDocument.basePixels(in: sel) else { NSSound.beep(); return }
            put(pixels, from: sel)
            return
        }
        let ids = annotationOverlay.selectedAnnotationIDs
        if region, !ids.isEmpty {
            // Keep the objects themselves for pasting here (types preserved), and
            // put a picture of them on the pasteboard for other apps.
            pb.clearContents()
            if let (image, _) = grabbitDocument.renderedLayer(only: ids, displayWidth: captureView.bounds.width) {
                pb.writeObjects([NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))])
            }
            lastItemsCopy = (grabbitDocument.clipboard(for: ids), pb.changeCount, 0,
                             ObjectIdentifier(grabbitDocument))
            return
        }
        let displayWidth = captureView.bounds.width
        pb.clearContents()
        pb.writeObjects([grabbitDocument.rendered(displayWidth: displayWidth)])
    }

    // MARK: - Refresh

    func refreshBaseImage() {
        let doc = grabbitDocument
        captureView.image = (doc.borderEnabled && doc.borderWeight > 0)
            ? doc.withBorder(doc.currentImage)
            : doc.currentImage
        annotationOverlay.needsDisplay = true
    }

    func refreshShadow() {
        let doc = grabbitDocument
        captureView.wantsLayer = true
        canvas.wantsLayer = true
        canvas.layer?.masksToBounds = false
        guard let layer = captureView.layer else { return }
        layer.masksToBounds = false
        layer.shadowOpacity = doc.shadowEnabled ? Float(doc.shadowOpacity) : 0
        layer.shadowRadius  = doc.shadowBlur
        layer.shadowOffset  = CGSize(width: doc.shadowOffsetX, height: doc.shadowOffsetY)
        layer.shadowColor   = doc.shadowColor.cgColor
    }

    // MARK: - Empty state / load image

    func applyEmptyState() {
        captureView.image = nil
        annotationOverlay.isHidden = true
        cropOverlay.isHidden = true
        canvasHandles?.refresh()
        placeholderLabel.font = NSFont.systemFont(ofSize: 16, weight: .regular)
        placeholderLabel.stringValue = "Use File › New from Clipboard to open an image"
        placeholderLabel.isHidden = false
        arrowToolButton.isEnabled     = false
        textToolButton.isEnabled      = false
        shapeToolButton.isEnabled     = false
        blurToolButton.isEnabled      = false
        highlightToolButton.isEnabled = false
        fillToolButton.isEnabled      = false
        spotlightToolButton.isEnabled = false
        stepToolButton.isEnabled      = false
        balloonToolButton.isEnabled   = false
        cropToolButton.isEnabled      = false
        resizeToolButton.isEnabled    = false
        ocrToolButton.isEnabled       = false
        selectToolButton.isEnabled    = false
    }

    /// Shows a "multiple selected" message in the editor area when several
    /// thumbnails are cmd-selected at once. Tools are disabled until a single
    /// entry is active.
    func applyMultiSelectState(count: Int) {
        captureView.image = nil
        annotationOverlay.isHidden = true
        cropOverlay.isHidden = true
        canvasHandles?.refresh()
        placeholderLabel.font = NSFont.systemFont(ofSize: 28, weight: .medium)
        placeholderLabel.stringValue = "\(count) images selected"
        placeholderLabel.isHidden = false
        arrowToolButton.isEnabled     = false
        textToolButton.isEnabled      = false
        shapeToolButton.isEnabled     = false
        blurToolButton.isEnabled      = false
        highlightToolButton.isEnabled = false
        fillToolButton.isEnabled      = false
        spotlightToolButton.isEnabled = false
        stepToolButton.isEnabled      = false
        balloonToolButton.isEnabled   = false
        cropToolButton.isEnabled      = false
        resizeToolButton.isEnabled    = false
        ocrToolButton.isEnabled       = false
        selectToolButton.isEnabled    = false
    }

    func applyActiveState() {
        annotationOverlay.isHidden = false
        canvasHandles?.refresh()
        placeholderLabel.isHidden  = true
        arrowToolButton.isEnabled     = true
        textToolButton.isEnabled      = true
        shapeToolButton.isEnabled     = true
        blurToolButton.isEnabled      = true
        highlightToolButton.isEnabled = true
        fillToolButton.isEnabled      = true
        spotlightToolButton.isEnabled = true
        stepToolButton.isEnabled      = true
        balloonToolButton.isEnabled   = true
        cropToolButton.isEnabled      = true
        resizeToolButton.isEnabled    = true
        ocrToolButton.isEnabled       = true
        selectToolButton.isEnabled    = true
    }

    /// Replace the current image (used by "Open…" and "New from Clipboard").
    func replaceImage(_ image: NSImage, completion: ((Bool) -> Void)? = nil) {
        guard grabbitDocument.isDirty,
              let win = window else {
            grabbitDocument.loadImage(image)
            completion?(true)
            return
        }

        let alert = NSAlert()
        alert.messageText = "Save changes before opening a new image?"
        alert.informativeText = "Your current image has unsaved changes."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Don't Save")
        alert.addButton(withTitle: "Cancel")
        alert.alertStyle = .warning

        alert.beginSheetModal(for: win) { [weak self] response in
            guard let self else { return }
            switch response {
            case .alertFirstButtonReturn:
                self.saveAs(nil)
                self.grabbitDocument.loadImage(image)
                completion?(true)
            case .alertSecondButtonReturn:
                self.grabbitDocument.loadImage(image)
                completion?(true)
            default:
                completion?(false)
            }
        }
    }

    /// Close the current image, returning the editor to the empty state. The
    /// image stays in the library (saved first); click its thumbnail to reopen.
    /// The document itself is left alone: blanking it would mark the image
    /// changed and the next save would overwrite the library PNG.
    @objc func closeImage(_ sender: Any?) {
        guard grabbitDocument.hasImage, currentLibraryIndex >= 0 else { return }
        stashCurrentEntry()
        currentLibraryIndex = -1
        selectedIndices.removeAll()
        refreshThumbSelectionHighlights()
        applyEmptyState()
    }

    // MARK: - NSWindowDelegate

    func windowDidBecomeKey(_ notification: Notification) {
        guard !hasAppliedInitialZoom, grabbitDocument.hasImage else { return }
        hasAppliedInitialZoom = true
        // Defer one run-loop cycle so Auto Layout has finished its first pass
        // and the scroll view has its real bounds before we compute the fit zoom.
        DispatchQueue.main.async { [weak self] in self?.applyFitZoom() }
    }

    func windowWillReturnUndoManager(_ window: NSWindow) -> UndoManager? {
        // Use the active document's private undo manager so each library item
        // has its own independent Cmd+Z / Cmd+Shift+Z history.
        return grabbitDocument.undoManager
    }

    func windowWillClose(_ notification: Notification) {
        if let m = toolShortcutMonitor { NSEvent.removeMonitor(m); toolShortcutMonitor = nil }
        NotificationCenter.default.removeObserver(self,
            name: NSColorPanel.colorDidChangeNotification, object: nil)
        NotificationCenter.default.removeObserver(self,
            name: NSScrollView.didEndLiveMagnifyNotification, object: zoomScroll)
        saveAllEntries()
        // Nil all document callbacks to break retain cycles.
        for doc in libraryDocuments {
            doc.onAnnotationsChanged = nil
            doc.onImageChanged       = nil
            doc.onEdited             = nil
        }
        EditorWindowController.shared = nil
        NSApp.setActivationPolicy(.accessory)
    }

    // MARK: - Menu tool actions (routed via responder chain from Tools menu)

    @objc func activateCropTool(_ sender: Any?)      { guard cropToolButton.isEnabled      else { return }; cropToolButton.performClick(nil) }
    @objc func activateResizeTool(_ sender: Any?)    { guard resizeToolButton.isEnabled    else { return }; resizeToolButton.performClick(nil) }
    @objc func activateOCRTool(_ sender: Any?)       { guard ocrToolButton.isEnabled       else { return }; ocrToolButton.performClick(nil) }
    @objc func activateArrowTool(_ sender: Any?)     { guard arrowToolButton.isEnabled     else { return }; arrowToolButton.performClick(nil) }
    @objc func activateTextTool(_ sender: Any?)      { guard textToolButton.isEnabled      else { return }; textToolButton.performClick(nil) }
    @objc func activateShapeTool(_ sender: Any?)     { guard shapeToolButton.isEnabled     else { return }; shapeToolButton.performClick(nil) }
    @objc func activateBlurTool(_ sender: Any?)      { guard blurToolButton.isEnabled      else { return }; blurToolButton.performClick(nil) }
    @objc func activateHighlightTool(_ sender: Any?) { guard highlightToolButton.isEnabled else { return }; highlightToolButton.performClick(nil) }
    @objc func activateSpotlightTool(_ sender: Any?) { guard spotlightToolButton.isEnabled else { return }; spotlightToolButton.performClick(nil) }
    @objc func activateStepTool(_ sender: Any?)      { guard stepToolButton.isEnabled      else { return }; stepToolButton.performClick(nil) }
    @objc func activateSelectTool(_ sender: Any?)    { guard selectToolButton.isEnabled    else { return }; selectToolButton.performClick(nil) }
    @objc func activateBalloonTool(_ sender: Any?)   { guard balloonToolButton.isEnabled   else { return }; balloonToolButton.performClick(nil) }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        let toolSelectors: [Selector] = [
            #selector(activateCropTool(_:)),   #selector(activateResizeTool(_:)),
            #selector(activateOCRTool(_:)),    #selector(activateArrowTool(_:)),
            #selector(activateTextTool(_:)),   #selector(activateShapeTool(_:)),
            #selector(activateBlurTool(_:)),   #selector(activateHighlightTool(_:)),
            #selector(activateSpotlightTool(_:)), #selector(activateStepTool(_:)),
            #selector(activateSelectTool(_:)), #selector(activateBalloonTool(_:)),
        ]
        if let action = menuItem.action, toolSelectors.contains(action) {
            return grabbitDocument.hasImage
        }
        switch menuItem.action {
        case #selector(copy(_:)), #selector(zoomInFromMenu(_:)), #selector(zoomOutFromMenu(_:)):
            return grabbitDocument.hasImage
        case #selector(flattenSelectedToLayer(_:)), #selector(flattenSelected(_:)):
            return grabbitDocument.hasImage && !annotationOverlay.selectedAnnotationIDs.isEmpty
        case #selector(flattenAll(_:)):
            return grabbitDocument.hasImage && !grabbitDocument.allAnnotationIDs.isEmpty
        case #selector(paste(_:)):
            return grabbitDocument.hasImage
                && NSPasteboard.general.canReadObject(forClasses: [NSImage.self], options: nil)
        case #selector(copySelectionToLayer(_:)):
            return grabbitDocument.hasImage && annotationOverlay.selectionRect != nil
        default:
            return true
        }
    }

    // MARK: - Tool keyboard shortcuts

    func updateToolShortcuts(_ shortcuts: ToolShortcutsConfig) {
        toolShortcuts = shortcuts
    }

    private func setupToolShortcutMonitor() {
        toolShortcutMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self,
                  self.window?.isKeyWindow == true,
                  self.window?.attachedSheet == nil else { return event }
            let fr = self.window?.firstResponder
            if fr is NSTextView || fr is NSTextField { return event }
            if self.handleToolShortcut(event) { return nil }
            return event
        }
    }

    private func handleToolShortcut(_ event: NSEvent) -> Bool {
        let mods = carbonModifiers(from: event.modifierFlags)
        let kc   = UInt32(event.keyCode)

        // Z (on its own) switches the Fill tool's lens on and off.
        if annotationOverlay.activeTool == .fill, mods == 0,
           event.charactersIgnoringModifiers?.lowercased() == "z" {
            if !event.isARepeat { toggleFillLens() }
            return true
        }
        func matches(_ cfg: HotkeyConfig) -> Bool { cfg.keyCode == kc && cfg.modifiers == mods }

        if matches(toolShortcuts.crop),      cropToolButton.isEnabled      { cropToolButton.performClick(nil);      return true }
        if matches(toolShortcuts.resize),    resizeToolButton.isEnabled    { resizeToolButton.performClick(nil);    return true }
        if matches(toolShortcuts.ocr),       ocrToolButton.isEnabled       { ocrToolButton.performClick(nil);       return true }
        if matches(toolShortcuts.arrow),     arrowToolButton.isEnabled     { arrowToolButton.performClick(nil);     return true }
        if matches(toolShortcuts.text),      textToolButton.isEnabled      { textToolButton.performClick(nil);      return true }
        if matches(toolShortcuts.shape),     shapeToolButton.isEnabled     { shapeToolButton.performClick(nil);     return true }
        if matches(toolShortcuts.blur),      blurToolButton.isEnabled      { blurToolButton.performClick(nil);      return true }
        if matches(toolShortcuts.highlight), highlightToolButton.isEnabled { highlightToolButton.performClick(nil); return true }
        if matches(toolShortcuts.spotlight), spotlightToolButton.isEnabled { spotlightToolButton.performClick(nil); return true }
        if matches(toolShortcuts.step),      stepToolButton.isEnabled      { stepToolButton.performClick(nil);      return true }
        if matches(toolShortcuts.select),    selectToolButton.isEnabled    { selectToolButton.performClick(nil);    return true }
        if matches(toolShortcuts.balloon),   balloonToolButton.isEnabled   { balloonToolButton.performClick(nil);   return true }
        return false
    }

    private func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var mods: UInt32 = 0
        if flags.contains(.command) { mods |= UInt32(cmdKey) }
        if flags.contains(.option)  { mods |= UInt32(optionKey) }
        if flags.contains(.shift)   { mods |= UInt32(shiftKey) }
        if flags.contains(.control) { mods |= UInt32(controlKey) }
        return mods
    }

    // MARK: - Utility

    static func imageDisplayRect(for image: NSImage, in view: NSView) -> CGRect {
        let vw = view.bounds.width, vh = view.bounds.height
        let iw = image.size.width,  ih = image.size.height
        let scale = min(1.0, min(vw / iw, vh / ih))
        let sw = iw * scale, sh = ih * scale
        return CGRect(x: (vw - sw) / 2, y: (vh - sh) / 2, width: sw, height: sh)
    }
}

// MARK: - Resize helpers

/// Keys for objc_setAssociatedObject used to pass context to the sheet handlers.
private enum ResizeKeys {
    static var wField:    UInt8 = 0
    static var hField:    UInt8 = 1
    static var wDelegate: UInt8 = 2
    static var hDelegate: UInt8 = 3
}

/// NSTextField delegate that fires a callback whenever the user edits the value,
/// used to keep width/height in sync when aspect ratio is locked.
private class ResizeFieldDelegate: NSObject, NSTextFieldDelegate {
    private let onChange: (CGFloat) -> Void
    init(_ onChange: @escaping (CGFloat) -> Void) { self.onChange = onChange }

    func controlTextDidChange(_ obj: Notification) {
        guard let field = obj.object as? NSTextField,
              let val = Double(field.stringValue) else { return }
        onChange(CGFloat(val))
    }
}

// MARK: - OCR associated-object keys

private enum OCRKeys {
    static var textView: UInt8 = 0
}

// MARK: - Footer resize handle

private class FooterResizeHandle: NSView {

    static let minHeight: CGFloat = 60
    static let maxHeight: CGFloat = 300

    /// Called during drag with the clamped new height.
    var onResize: ((CGFloat) -> Void)?
    /// Returns the current footer height at drag start.
    var startHeight: (() -> CGFloat)?

    private var dragStartWindowY: CGFloat = 0
    private var dragStartH:       CGFloat = 0

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .resizeUpDown)
    }

    override func mouseDown(with event: NSEvent) {
        dragStartWindowY = event.locationInWindow.y
        dragStartH       = startHeight?() ?? 110
    }

    override func mouseDragged(with event: NSEvent) {
        // Dragging up (positive delta) grows the footer because it sits at the bottom.
        let delta  = event.locationInWindow.y - dragStartWindowY
        let newH   = min(Self.maxHeight, max(Self.minHeight, dragStartH + delta))
        onResize?(newH)
    }
}
