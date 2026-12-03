import AppKit

// MARK: - TabbedEditorSidebar

class TabbedEditorSidebar: NSView {
    private let tabControl:       NSSegmentedControl
    private let propertiesScroll: NSScrollView
    private let effectsScroll:    NSScrollView
    private let effectsStack:     NSStackView
    private let propertiesStack:  NSStackView
    private var noToolView:       NSView!
    private var selectHelpView:   NSView!
    private var selectHeaderView: NSView!
    private var arrowPropViews:   [NSView] = []
    private var textPropViews:    [NSView] = []
    private var shapePropViews:   [NSView] = []
    private var blurPropViews:    [NSView] = []
    private var highlightPropViews:  [NSView] = []
    private var spotlightPropViews:  [NSView] = []
    private var stepPropViews:       [NSView] = []
    private var balloonPropViews:    [NSView] = []
    /// Sections added with `addToolSection`, by the tool that shows them.
    private var toolSections:        [ToolMode: [NSView]] = [:]

    init(
        arrowWeightSlider: NSSlider, arrowWeightLabel: NSTextField, arrowColorWell: NSColorWell,
        arrowStyleControl: NSView, arrowStylesPanel: NSView,
        textFontPopup: NSPopUpButton,
        textFontSizeSlider: NSSlider, textFontSizeLabel: NSTextField,
        textFontColorWell: NSColorWell,
        textOutlineColorWell: NSColorWell,
        textOutlineWeightSlider: NSSlider, textOutlineWeightLabel: NSTextField,
        textStylesPanel: NSView,
        shapeTypePicker: NSSegmentedControl,
        shapeBorderWeightSlider: NSSlider, shapeBorderWeightLabel: NSTextField,
        shapeBorderColorWell: NSColorWell,
        shapeFillColorWell: NSColorWell,
        blurIntensitySlider: NSSlider, blurIntensityLabel: NSTextField,
        blurStylePopup: NSPopUpButton,
        highlightColorWell: NSColorWell,
        highlightOpacitySlider: NSSlider, highlightOpacityLabel: NSTextField,
        spotlightShapePopup: NSPopUpButton,
        spotlightOverlayColorWell: NSColorWell,
        spotlightOpacitySlider: NSSlider, spotlightOpacityLabel: NSTextField,
        stepDiameterSlider: NSSlider, stepDiameterLabel: NSTextField,
        stepFillColorWell: NSColorWell,
        stepTextColorWell: NSColorWell,
        stepNumberField: NSTextField,
        balloonShapePicker: NSSegmentedControl,
        balloonFontPopup: NSPopUpButton,
        balloonFontSizeSlider: NSSlider, balloonFontSizeLabel: NSTextField,
        balloonTextColorWell: NSColorWell,
        balloonBorderWeightSlider: NSSlider, balloonBorderWeightLabel: NSTextField,
        balloonBorderColorWell: NSColorWell,
        balloonFillColorWell: NSColorWell,
        balloonOpacitySlider: NSSlider, balloonOpacityLabel: NSTextField,
        shapeStylesPanel: NSView, balloonStylesPanel: NSView
    ) {
        tabControl = NSSegmentedControl(
            labels: ["Properties", "Effects"],
            trackingMode: .selectOne, target: nil, action: nil
        )
        tabControl.selectedSegment = 0
        tabControl.controlSize = .small
        tabControl.translatesAutoresizingMaskIntoConstraints = false

        effectsStack = NSStackView()
        effectsStack.orientation = .vertical
        effectsStack.alignment = .left
        effectsStack.spacing = 0
        effectsStack.translatesAutoresizingMaskIntoConstraints = false

        propertiesStack = NSStackView()
        propertiesStack.orientation = .vertical
        propertiesStack.alignment = .left
        propertiesStack.spacing = 0
        propertiesStack.translatesAutoresizingMaskIntoConstraints = false

        let ps = NSScrollView()
        ps.hasVerticalScroller = true; ps.autohidesScrollers = true
        ps.drawsBackground = false
        ps.translatesAutoresizingMaskIntoConstraints = false
        let pClip = FlippedClipView()
        pClip.drawsBackground = false
        ps.contentView = pClip
        ps.documentView = propertiesStack
        propertiesScroll = ps

        let es = NSScrollView()
        es.hasVerticalScroller = true; es.autohidesScrollers = true
        es.drawsBackground = false
        es.translatesAutoresizingMaskIntoConstraints = false
        let eClip = FlippedClipView()
        eClip.drawsBackground = false
        es.contentView = eClip
        es.documentView = effectsStack
        effectsScroll = es

        super.init(frame: .zero)

        wantsLayer = true
        updateSidebarBackground()

        let sep = NSBox()
        sep.boxType = .custom
        sep.borderWidth = 0
        sep.fillColor = NSColor.separatorColor
        sep.cornerRadius = 0
        sep.translatesAutoresizingMaskIntoConstraints = false

        let tabDivider = NSBox()
        tabDivider.boxType = .separator
        tabDivider.translatesAutoresizingMaskIntoConstraints = false

        addSubview(sep)
        addSubview(tabControl)
        addSubview(tabDivider)
        addSubview(propertiesScroll)
        addSubview(effectsScroll)

        NSLayoutConstraint.activate([
            sep.topAnchor.constraint(equalTo: topAnchor),
            sep.bottomAnchor.constraint(equalTo: bottomAnchor),
            sep.leadingAnchor.constraint(equalTo: leadingAnchor),
            sep.widthAnchor.constraint(equalToConstant: 1),

            tabControl.topAnchor.constraint(equalTo: topAnchor, constant: 10),
            tabControl.leadingAnchor.constraint(equalTo: sep.trailingAnchor, constant: 10),
            tabControl.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),

            tabDivider.topAnchor.constraint(equalTo: tabControl.bottomAnchor, constant: 8),
            tabDivider.heightAnchor.constraint(equalToConstant: 1),
            tabDivider.leadingAnchor.constraint(equalTo: sep.trailingAnchor),
            tabDivider.trailingAnchor.constraint(equalTo: trailingAnchor),

            propertiesScroll.topAnchor.constraint(equalTo: tabDivider.bottomAnchor),
            propertiesScroll.bottomAnchor.constraint(equalTo: bottomAnchor),
            propertiesScroll.leadingAnchor.constraint(equalTo: sep.trailingAnchor),
            propertiesScroll.trailingAnchor.constraint(equalTo: trailingAnchor),

            effectsScroll.topAnchor.constraint(equalTo: tabDivider.bottomAnchor),
            effectsScroll.bottomAnchor.constraint(equalTo: bottomAnchor),
            effectsScroll.leadingAnchor.constraint(equalTo: sep.trailingAnchor),
            effectsScroll.trailingAnchor.constraint(equalTo: trailingAnchor),

            propertiesStack.topAnchor.constraint(equalTo: pClip.topAnchor),
            propertiesStack.leadingAnchor.constraint(equalTo: pClip.leadingAnchor),
            propertiesStack.widthAnchor.constraint(equalTo: pClip.widthAnchor),
            effectsStack.topAnchor.constraint(equalTo: eClip.topAnchor),
            effectsStack.leadingAnchor.constraint(equalTo: eClip.leadingAnchor),
            effectsStack.widthAnchor.constraint(equalTo: eClip.widthAnchor),
        ])

        // ── Properties: "no tool" placeholder ───────────────────────────────────
        let placeholder = NSTextField(labelWithString: "Select a tool from the\ntoolbar to see its properties.")
        placeholder.font = NSFont.systemFont(ofSize: 12)
        placeholder.textColor = .secondaryLabelColor
        placeholder.alignment = .center
        placeholder.lineBreakMode = .byWordWrapping
        placeholder.maximumNumberOfLines = 0
        placeholder.translatesAutoresizingMaskIntoConstraints = false

        let ntBox = NSView()
        ntBox.translatesAutoresizingMaskIntoConstraints = false
        ntBox.addSubview(placeholder)
        NSLayoutConstraint.activate([
            placeholder.topAnchor.constraint(equalTo: ntBox.topAnchor, constant: 24),
            placeholder.bottomAnchor.constraint(equalTo: ntBox.bottomAnchor, constant: -24),
            placeholder.leadingAnchor.constraint(equalTo: ntBox.leadingAnchor, constant: 14),
            placeholder.trailingAnchor.constraint(equalTo: ntBox.trailingAnchor, constant: -14),
        ])
        propertiesStack.addArrangedSubview(ntBox)
        noToolView = ntBox

        // ── Properties: select tool help ────────────────────────────────────────
        let selectHelp = NSTextField(wrappingLabelWithString:
            "Click an annotation or layer to select it; ⇧/⌘-click to select several.\n\n" +
            "Drag on empty space — or ⌥-drag anywhere — to select an area of the screenshot (⇧ for a square):\n" +
            "⌘C  copy the area (or the selected items)\n" +
            "⌘V  paste as a movable layer\n" +
            "⌘J  copy straight to a new layer\n" +
            "Drag the area to copy it and move the copy\n" +
            "⌘-drag the area to cut it out (leaves it transparent)\n\n" +
            "Right-click for:\n" +
            "Flatten Selected (⌘E) — bake selected into the screenshot\n" +
            "Merge Selected into Layer (⌥⌘E) — one movable layer\n" +
            "Flatten All (⇧⌘E) — bake everything\n\n" +
            "Drag a layer's corners to resize (⇧ to change proportions).")
        selectHelp.font = NSFont.systemFont(ofSize: 12)
        selectHelp.textColor = .secondaryLabelColor
        selectHelp.translatesAutoresizingMaskIntoConstraints = false
        let shBox = NSView()
        shBox.translatesAutoresizingMaskIntoConstraints = false
        shBox.addSubview(selectHelp)
        NSLayoutConstraint.activate([
            selectHelp.topAnchor.constraint(equalTo: shBox.topAnchor, constant: 16),
            selectHelp.bottomAnchor.constraint(equalTo: shBox.bottomAnchor, constant: -16),
            selectHelp.leadingAnchor.constraint(equalTo: shBox.leadingAnchor, constant: 14),
            selectHelp.trailingAnchor.constraint(equalTo: shBox.trailingAnchor, constant: -14),
        ])
        let selectHeader = makeSectionBox("SELECTION")
        propertiesStack.addArrangedSubview(selectHeader)
        propertiesStack.addArrangedSubview(shBox)
        shBox.widthAnchor.constraint(equalTo: propertiesStack.widthAnchor).isActive = true
        selectHeader.isHidden = true; shBox.isHidden = true
        selectHeaderView = selectHeader
        selectHelpView   = shBox

        // ── Properties: arrow tool section ──────────────────────────────────────
        let arrowHeader = makeSectionBox("ARROW")
        arrowHeader.isHidden = true
        propertiesStack.addArrangedSubview(arrowHeader)
        arrowPropViews.append(arrowHeader)

        let awRow = makeSidebarRow("Weight", arrowWeightSlider, arrowWeightLabel)
        awRow.isHidden = true
        propertiesStack.addArrangedSubview(awRow)
        arrowPropViews.append(awRow)

        let acRow = makeSidebarRow("Color", arrowColorWell)
        acRow.isHidden = true
        propertiesStack.addArrangedSubview(acRow)
        arrowPropViews.append(acRow)

        // Start head | line | end head.
        let asRow = makeSidebarRow("Style", arrowStyleControl)
        asRow.isHidden = true
        propertiesStack.addArrangedSubview(asRow)
        arrowPropViews.append(asRow)

        for v in [makeSectionBox("RECENT STYLES"), arrowStylesPanel] {
            v.translatesAutoresizingMaskIntoConstraints = false
            v.isHidden = true
            propertiesStack.addArrangedSubview(v)
            arrowPropViews.append(v)
        }
        arrowStylesPanel.widthAnchor.constraint(equalTo: propertiesStack.widthAnchor).isActive = true

        // ── Properties: text tool section ───────────────────────────────────────
        let textHeader = makeSectionBox("TEXT")
        textHeader.isHidden = true
        propertiesStack.addArrangedSubview(textHeader)
        textPropViews.append(textHeader)

        let tfFontRow = makeSidebarRow("Font", textFontPopup)
        tfFontRow.isHidden = true
        propertiesStack.addArrangedSubview(tfFontRow)
        textPropViews.append(tfFontRow)

        let tfSizeRow = makeSidebarRow("Size", textFontSizeSlider, textFontSizeLabel)
        tfSizeRow.isHidden = true
        propertiesStack.addArrangedSubview(tfSizeRow)
        textPropViews.append(tfSizeRow)

        let tfColorRow = makeSidebarRow("Color", textFontColorWell)
        tfColorRow.isHidden = true
        propertiesStack.addArrangedSubview(tfColorRow)
        textPropViews.append(tfColorRow)

        let toColorRow = makeSidebarRow("Outline", textOutlineColorWell)
        toColorRow.isHidden = true
        propertiesStack.addArrangedSubview(toColorRow)
        textPropViews.append(toColorRow)

        let toWtRow = makeSidebarRow("Thickness", textOutlineWeightSlider, textOutlineWeightLabel)
        toWtRow.isHidden = true
        propertiesStack.addArrangedSubview(toWtRow)
        textPropViews.append(toWtRow)

        for v in [makeSectionBox("RECENT STYLES"), textStylesPanel] {
            v.translatesAutoresizingMaskIntoConstraints = false
            v.isHidden = true
            propertiesStack.addArrangedSubview(v)
            textPropViews.append(v)
        }
        textStylesPanel.widthAnchor.constraint(equalTo: propertiesStack.widthAnchor).isActive = true

        // ── Properties: shape tool section ──────────────────────────────────────
        let shapeHeader = makeSectionBox("SHAPE")
        shapeHeader.isHidden = true
        propertiesStack.addArrangedSubview(shapeHeader)
        shapePropViews.append(shapeHeader)

        // Shape primitives row (no label — the icons speak for themselves).
        shapeTypePicker.translatesAutoresizingMaskIntoConstraints = false
        let shapeTypeRow = NSStackView(views: [shapeTypePicker])
        shapeTypeRow.orientation = .horizontal
        shapeTypeRow.alignment = .centerY
        shapeTypeRow.edgeInsets = NSEdgeInsets(top: 4, left: 14, bottom: 4, right: 14)
        shapeTypeRow.isHidden = true
        propertiesStack.addArrangedSubview(shapeTypeRow)
        shapePropViews.append(shapeTypeRow)

        let shapeBorderRow = makeSidebarRow("Border", shapeBorderWeightSlider, shapeBorderWeightLabel)
        shapeBorderRow.isHidden = true
        propertiesStack.addArrangedSubview(shapeBorderRow)
        shapePropViews.append(shapeBorderRow)

        let shapeBorderColorRow = makeSidebarRow("Color", shapeBorderColorWell)
        shapeBorderColorRow.isHidden = true
        propertiesStack.addArrangedSubview(shapeBorderColorRow)
        shapePropViews.append(shapeBorderColorRow)

        let shapeFillColorRow = makeSidebarRow("Fill", shapeFillColorWell)
        shapeFillColorRow.isHidden = true
        propertiesStack.addArrangedSubview(shapeFillColorRow)
        shapePropViews.append(shapeFillColorRow)

        for v in [makeSectionBox("RECENT STYLES"), shapeStylesPanel] {
            v.translatesAutoresizingMaskIntoConstraints = false
            v.isHidden = true
            propertiesStack.addArrangedSubview(v)
            shapePropViews.append(v)
        }
        shapeStylesPanel.widthAnchor.constraint(equalTo: propertiesStack.widthAnchor).isActive = true

        // ── Properties: blur tool section ────────────────────────────────────────
        let blurHeader = makeSectionBox("BLUR")
        blurHeader.isHidden = true
        propertiesStack.addArrangedSubview(blurHeader)
        blurPropViews.append(blurHeader)

        let blurStyleRow = makeSidebarRow("Style", blurStylePopup)
        blurStyleRow.isHidden = true
        propertiesStack.addArrangedSubview(blurStyleRow)
        blurPropViews.append(blurStyleRow)

        let blurIntensityRow = makeSidebarRow("Intensity", blurIntensitySlider, blurIntensityLabel)
        blurIntensityRow.isHidden = true
        propertiesStack.addArrangedSubview(blurIntensityRow)
        blurPropViews.append(blurIntensityRow)

        // ── Properties: highlight tool section ───────────────────────────────────
        let highlightHeader = makeSectionBox("HIGHLIGHT")
        highlightHeader.isHidden = true
        propertiesStack.addArrangedSubview(highlightHeader)
        highlightPropViews.append(highlightHeader)

        let highlightColorRow = makeSidebarRow("Color", highlightColorWell)
        highlightColorRow.isHidden = true
        propertiesStack.addArrangedSubview(highlightColorRow)
        highlightPropViews.append(highlightColorRow)

        let highlightOpacityRow = makeSidebarRow("Opacity", highlightOpacitySlider, highlightOpacityLabel)
        highlightOpacityRow.isHidden = true
        propertiesStack.addArrangedSubview(highlightOpacityRow)
        highlightPropViews.append(highlightOpacityRow)

        // ── Properties: spotlight tool section ───────────────────────────────────
        let spotlightHeader = makeSectionBox("SPOTLIGHT")
        spotlightHeader.isHidden = true
        propertiesStack.addArrangedSubview(spotlightHeader)
        spotlightPropViews.append(spotlightHeader)

        let spotlightShapeRow = makeSidebarRow("Shape", spotlightShapePopup)
        spotlightShapeRow.isHidden = true
        propertiesStack.addArrangedSubview(spotlightShapeRow)
        spotlightPropViews.append(spotlightShapeRow)

        let spotlightColorRow = makeSidebarRow("Overlay", spotlightOverlayColorWell)
        spotlightColorRow.isHidden = true
        propertiesStack.addArrangedSubview(spotlightColorRow)
        spotlightPropViews.append(spotlightColorRow)

        let spotlightOpacityRow = makeSidebarRow("Opacity", spotlightOpacitySlider, spotlightOpacityLabel)
        spotlightOpacityRow.isHidden = true
        propertiesStack.addArrangedSubview(spotlightOpacityRow)
        spotlightPropViews.append(spotlightOpacityRow)

        // ── Properties: step tool section ────────────────────────────────────────
        let stepHeader = makeSectionBox("STEP")
        stepHeader.isHidden = true
        propertiesStack.addArrangedSubview(stepHeader)
        stepPropViews.append(stepHeader)

        let stepNumberRow = makeSidebarRow("Number", stepNumberField)
        stepNumberRow.isHidden = true
        propertiesStack.addArrangedSubview(stepNumberRow)
        stepPropViews.append(stepNumberRow)

        let stepDiameterRow = makeSidebarRow("Size", stepDiameterSlider, stepDiameterLabel)
        stepDiameterRow.isHidden = true
        propertiesStack.addArrangedSubview(stepDiameterRow)
        stepPropViews.append(stepDiameterRow)

        let stepColorRow = makeSidebarRow("Color", stepFillColorWell)
        stepColorRow.isHidden = true
        propertiesStack.addArrangedSubview(stepColorRow)
        stepPropViews.append(stepColorRow)

        let stepTextColorRow = makeSidebarRow("Number Color", stepTextColorWell)
        stepTextColorRow.isHidden = true
        propertiesStack.addArrangedSubview(stepTextColorRow)
        stepPropViews.append(stepTextColorRow)

        // ── Properties: balloon tool section ─────────────────────────────────────
        let balloonHeader = makeSectionBox("BALLOON")
        balloonShapePicker.translatesAutoresizingMaskIntoConstraints = false
        let balloonShapeRow = NSStackView(views: [balloonShapePicker])
        balloonShapeRow.orientation = .horizontal
        balloonShapeRow.alignment = .centerY
        balloonShapeRow.edgeInsets = NSEdgeInsets(top: 4, left: 14, bottom: 4, right: 14)
        let balloonHelp = NSTextField(wrappingLabelWithString:
            "Drag to draw (or click). Double-click to edit the text.\n" +
            "Drag the green + to add a tail; drag a tail's tip back onto the balloon to remove it.")
        balloonHelp.font = NSFont.systemFont(ofSize: 11)
        balloonHelp.textColor = .secondaryLabelColor
        balloonHelp.translatesAutoresizingMaskIntoConstraints = false
        let balloonHelpBox = NSView()
        balloonHelpBox.translatesAutoresizingMaskIntoConstraints = false
        balloonHelpBox.addSubview(balloonHelp)
        NSLayoutConstraint.activate([
            balloonHelp.topAnchor.constraint(equalTo: balloonHelpBox.topAnchor, constant: 10),
            balloonHelp.bottomAnchor.constraint(equalTo: balloonHelpBox.bottomAnchor, constant: -4),
            balloonHelp.leadingAnchor.constraint(equalTo: balloonHelpBox.leadingAnchor, constant: 14),
            balloonHelp.trailingAnchor.constraint(equalTo: balloonHelpBox.trailingAnchor, constant: -14),
        ])
        let balloonRows: [NSView] = [
            balloonHeader,
            balloonShapeRow,
            makeSidebarRow("Font", balloonFontPopup),
            makeSidebarRow("Size", balloonFontSizeSlider, balloonFontSizeLabel),
            makeSidebarRow("Color", balloonTextColorWell),
            makeSidebarRow("Border", balloonBorderWeightSlider, balloonBorderWeightLabel),
            makeSidebarRow("Border Color", balloonBorderColorWell),
            makeSidebarRow("Fill", balloonFillColorWell),
            makeSidebarRow("Opacity", balloonOpacitySlider, balloonOpacityLabel),
            makeSectionBox("RECENT STYLES"),
            balloonStylesPanel,
            balloonHelpBox,
        ]
        for row in balloonRows {
            row.isHidden = true
            propertiesStack.addArrangedSubview(row)
            balloonPropViews.append(row)
        }
        balloonHelpBox.widthAnchor.constraint(equalTo: propertiesStack.widthAnchor).isActive = true
        balloonStylesPanel.translatesAutoresizingMaskIntoConstraints = false
        balloonStylesPanel.widthAnchor.constraint(equalTo: propertiesStack.widthAnchor).isActive = true

        // Start showing Properties tab
        effectsScroll.isHidden = true

        tabControl.target = self
        tabControl.action = #selector(tabChanged(_:))
    }

    required init?(coder: NSCoder) { fatalError() }

    // MARK: Appearance

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateSidebarBackground()
    }

    private func updateSidebarBackground() {
        // Resolve the dynamic color in the current appearance so the CALayer
        // (which doesn't track NSAppearance automatically) gets the right value.
        effectiveAppearance.performAsCurrentDrawingAppearance {
            self.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        }
    }

    // MARK: Tab switching

    @objc private func tabChanged(_ sender: NSSegmentedControl) {
        propertiesScroll.isHidden = sender.selectedSegment != 0
        effectsScroll.isHidden    = sender.selectedSegment != 1
    }

    func setToolMode(_ mode: ToolMode) {
        noToolView.isHidden = mode != .none
        selectHelpView.isHidden   = mode != .select
        selectHeaderView.isHidden = mode != .select
        let isArrow      = mode == .arrow
        let isText       = mode == .text
        let isShape      = mode == .shape
        let isBlur       = mode == .blur
        let isHighlight  = mode == .highlight
        let isSpotlight  = mode == .spotlight
        let isStep       = mode == .step
        arrowPropViews.forEach     { $0.isHidden = !isArrow }
        textPropViews.forEach      { $0.isHidden = !isText }
        shapePropViews.forEach     { $0.isHidden = !isShape }
        blurPropViews.forEach      { $0.isHidden = !isBlur }
        highlightPropViews.forEach { $0.isHidden = !isHighlight }
        spotlightPropViews.forEach { $0.isHidden = !isSpotlight }
        stepPropViews.forEach      { $0.isHidden = !isStep }
        balloonPropViews.forEach   { $0.isHidden = mode != .balloon }
        for (m, views) in toolSections { views.forEach { $0.isHidden = m != mode } }
        if mode != .none && tabControl.selectedSegment != 0 {
            tabControl.selectedSegment = 0
            propertiesScroll.isHidden = false
            effectsScroll.isHidden = true
        }
    }

    // MARK: Tool sections

    /// Adds a tool's section to the Properties tab, shown while `mode` is the
    /// active tool: a header, a row per control (label, control, value), then
    /// optionally the recent styles and a few lines of help.
    func addToolSection(_ mode: ToolMode, title: String,
                        rows: [(label: String, control: NSView, value: NSTextField?)],
                        stylesPanel: NSView? = nil, help: String? = nil) {
        var views: [NSView] = [makeSectionBox(title)]
        views += rows.map { makeSidebarRow($0.label, $0.control, $0.value) }
        if let panel = stylesPanel {
            views += [makeSectionBox("RECENT STYLES"), panel]
        }
        var helpBox: NSView?
        if let help {
            let label = NSTextField(wrappingLabelWithString: help)
            label.font = NSFont.systemFont(ofSize: 11)
            label.textColor = .secondaryLabelColor
            label.translatesAutoresizingMaskIntoConstraints = false
            let box = NSView()
            box.translatesAutoresizingMaskIntoConstraints = false
            box.addSubview(label)
            NSLayoutConstraint.activate([
                label.topAnchor.constraint(equalTo: box.topAnchor, constant: 10),
                label.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -4),
                label.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 14),
                label.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -14),
            ])
            views.append(box)
            helpBox = box
        }
        for v in views {
            v.isHidden = true
            propertiesStack.addArrangedSubview(v)
        }
        for v in [stylesPanel, helpBox].compactMap({ $0 }) {
            v.translatesAutoresizingMaskIntoConstraints = false
            v.widthAnchor.constraint(equalTo: propertiesStack.widthAnchor).isActive = true
        }
        toolSections[mode, default: []] += views
    }

    // MARK: Effects panel builders

    func addEffectSection(_ title: String, toggle: NSButton? = nil) {
        if !effectsStack.arrangedSubviews.isEmpty {
            let divider = NSBox(); divider.boxType = .separator
            effectsStack.addArrangedSubview(divider)
        }
        effectsStack.addArrangedSubview(makeSectionBox(title, toggle: toggle))
    }

    func addEffectRow(_ labelText: String, _ control: NSView, _ valLabel: NSTextField? = nil) {
        effectsStack.addArrangedSubview(makeSidebarRow(labelText, control, valLabel))
    }

    // MARK: Private builders

    private func makeSectionBox(_ title: String, toggle: NSButton? = nil) -> NSView {
        let lbl = NSTextField(labelWithString: title)
        lbl.font = NSFont.systemFont(ofSize: 10, weight: .semibold)
        lbl.textColor = .secondaryLabelColor
        lbl.translatesAutoresizingMaskIntoConstraints = false

        let box = NSView()
        box.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(lbl)
        NSLayoutConstraint.activate([
            lbl.topAnchor.constraint(equalTo: box.topAnchor, constant: 16),
            lbl.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -6),
            lbl.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 14),
        ])
        if let toggle = toggle {
            toggle.translatesAutoresizingMaskIntoConstraints = false
            box.addSubview(toggle)
            NSLayoutConstraint.activate([
                toggle.centerYAnchor.constraint(equalTo: lbl.centerYAnchor),
                toggle.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -14),
            ])
        }
        return box
    }

    private func makeSidebarRow(_ labelText: String, _ control: NSView,
                                _ valLabel: NSTextField? = nil) -> NSView {
        let lbl = NSTextField(labelWithString: labelText)
        lbl.font = NSFont.systemFont(ofSize: 12)
        lbl.translatesAutoresizingMaskIntoConstraints = false
        lbl.setContentHuggingPriority(.defaultHigh, for: .horizontal)
        lbl.setContentCompressionResistancePriority(.required, for: .horizontal)

        control.translatesAutoresizingMaskIntoConstraints = false
        control.setContentHuggingPriority(.defaultLow, for: .horizontal)

        var views: [NSView] = [lbl, control]
        if let vl = valLabel {
            vl.translatesAutoresizingMaskIntoConstraints = false
            vl.widthAnchor.constraint(equalToConstant: 36).isActive = true
            vl.setContentHuggingPriority(.required, for: .horizontal)
            views.append(vl)
        }

        let row = NSStackView(views: views)
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 8
        row.edgeInsets = NSEdgeInsets(top: 0, left: 14, bottom: 0, right: 14)
        row.heightAnchor.constraint(equalToConstant: 30).isActive = true
        return row
    }
}
