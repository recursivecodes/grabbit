import AppKit

// MARK: - LibraryThumbCell

/// A thumbnail cell in the library strip. Dynamically sized from the footer height.
/// Tapping selects the corresponding library entry.
class LibraryThumbCell: NSView {

    private static let aspectRatio: CGFloat = 120.0 / 98.0

    static func cellSize(forFooterHeight h: CGFloat) -> CGSize {
        let cellH = max(32, h - 12)
        return CGSize(width: (cellH * aspectRatio).rounded(), height: cellH)
    }

    var index: Int = 0

    var isSelected: Bool = false {
        didSet { needsDisplay = true }
    }

    var onSelect: (() -> Void)?
    var onCmdSelect: (() -> Void)?
    var onDuplicate: (() -> Void)?
    var onDelete: (() -> Void)?
    var onRevealInFinder: (() -> Void)?
    var onDeleteSelected: (() -> Void)?

    /// Returns the number of selected thumbnails if this cell is part of a
    /// multi-selection (≥ 2), else `nil`. Used to switch the context menu's
    /// Delete item into "Delete N Selected" mode.
    var multiSelectionCountIfActive: (() -> Int?)?

    var thumbnail: NSImage? {
        get { imageView.image }
        set { imageView.image = newValue }
    }

    private let imageView  = NSImageView()
    private let closeButton = CloseBadge()
    private var widthConstraint:  NSLayoutConstraint!
    private var heightConstraint: NSLayoutConstraint!
    private var isHovering = false

    // MARK: - Init

    init(index: Int, entry: LibraryEntry, footerHeight: CGFloat) {
        self.index = index
        super.init(frame: .zero)

        wantsLayer = true
        layer?.cornerRadius = 6

        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.imageAlignment = .alignCenter
        imageView.image = entry.thumbnailImage
        imageView.translatesAutoresizingMaskIntoConstraints = false
        imageView.wantsLayer = true
        imageView.layer?.cornerRadius = 4
        imageView.layer?.masksToBounds = true

        addSubview(imageView)

        closeButton.translatesAutoresizingMaskIntoConstraints = false
        closeButton.isHidden = true
        closeButton.toolTip = "Delete this image"
        closeButton.onClick = { [weak self] in self?.onDelete?() }
        addSubview(closeButton)

        let sz = Self.cellSize(forFooterHeight: footerHeight)
        widthConstraint  = widthAnchor.constraint(equalToConstant: sz.width)
        heightConstraint = heightAnchor.constraint(equalToConstant: sz.height)

        let badge: CGFloat = 16
        NSLayoutConstraint.activate([
            widthConstraint, heightConstraint,

            imageView.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            imageView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            imageView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            imageView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),

            closeButton.widthAnchor.constraint(equalToConstant: badge),
            closeButton.heightAnchor.constraint(equalToConstant: badge),
            closeButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: 0),
            closeButton.topAnchor.constraint(equalTo: topAnchor, constant: 0),
        ])
    }

    func updateSize(footerHeight: CGFloat) {
        let sz = Self.cellSize(forFooterHeight: footerHeight)
        widthConstraint.constant  = sz.width
        heightConstraint.constant = sz.height
    }

    required init?(coder: NSCoder) { fatalError() }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)

        guard let ctx = NSGraphicsContext.current?.cgContext else { return }

        let inset: CGFloat = 1.5
        let rect = bounds.insetBy(dx: inset, dy: inset)
        let path = CGPath(roundedRect: rect, cornerWidth: 6, cornerHeight: 6, transform: nil)

        if isSelected {
            ctx.setFillColor(NSColor.controlAccentColor.withAlphaComponent(0.12).cgColor)
            ctx.addPath(path); ctx.fillPath()
            ctx.setStrokeColor(NSColor.controlAccentColor.cgColor)
            ctx.setLineWidth(2)
            ctx.addPath(path); ctx.strokePath()
        } else {
            ctx.setFillColor(NSColor.controlBackgroundColor.withAlphaComponent(0.6).cgColor)
            ctx.addPath(path); ctx.fillPath()
        }
    }

    // MARK: - Context menu

    override func menu(for event: NSEvent) -> NSMenu? {
        let m = NSMenu()
        let dup = NSMenuItem(title: "Duplicate", action: #selector(handleDuplicate), keyEquivalent: "")
        dup.target = self
        m.addItem(dup)
        let del = NSMenuItem(title: "Delete", action: #selector(handleDelete), keyEquivalent: "")
        del.target = self
        m.addItem(del)
        if let count = multiSelectionCountIfActive?(), count > 1 {
            let bulk = NSMenuItem(title: "Delete \(count) Selected",
                                  action: #selector(handleDeleteSelected), keyEquivalent: "")
            bulk.target = self
            m.addItem(bulk)
        }
        m.addItem(.separator())
        let reveal = NSMenuItem(title: "Reveal in Finder", action: #selector(handleReveal), keyEquivalent: "")
        reveal.target = self
        m.addItem(reveal)
        return m
    }

    @objc private func handleDuplicate()      { onDuplicate?() }
    @objc private func handleDelete()         { onDelete?() }
    @objc private func handleReveal()         { onRevealInFinder?() }
    @objc private func handleDeleteSelected() { onDeleteSelected?() }

    // MARK: - Mouse

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.command) {
            onCmdSelect?()
        } else {
            onSelect?()
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach { removeTrackingArea($0) }
        addTrackingArea(NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self, userInfo: nil))
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotificationCenter.default.removeObserver(
            self, name: NSView.boundsDidChangeNotification, object: nil)
        if let clip = enclosingScrollView?.contentView {
            clip.postsBoundsChangedNotifications = true
            NotificationCenter.default.addObserver(
                self, selector: #selector(scrollBoundsChanged),
                name: NSView.boundsDidChangeNotification, object: clip)
        }
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    /// When the strip scrolls horizontally, the cursor doesn't move but the cell
    /// slides under it — so NSTrackingArea can miss the transition. Re-check the
    /// cursor's position against our bounds and sync the hover state.
    @objc private func scrollBoundsChanged() {
        guard let window else { return }
        let inWindow = window.mouseLocationOutsideOfEventStream
        let inSelf   = convert(inWindow, from: nil)
        setHovering(bounds.contains(inSelf))
    }

    private func setHovering(_ hovering: Bool) {
        if isHovering == hovering { return }
        isHovering = hovering
        closeButton.isHidden = !hovering
        needsDisplay = true
    }

    override func mouseEntered(with event: NSEvent) { setHovering(true) }
    override func mouseExited(with event: NSEvent)  { setHovering(false) }
}

// MARK: - CloseBadge

/// Small circular red badge with a white X. Click triggers `onClick`.
private final class CloseBadge: NSView {

    var onClick: (() -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError() }

    override var wantsDefaultClipping: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let r = bounds.insetBy(dx: 1, dy: 1)

        ctx.setShadow(offset: CGSize(width: 0, height: -0.5), blur: 1.5,
                      color: NSColor.black.withAlphaComponent(0.6).cgColor)
        ctx.setFillColor(NSColor.systemRed.cgColor)
        ctx.fillEllipse(in: r)
        ctx.setShadow(offset: .zero, blur: 0, color: nil)

        ctx.setStrokeColor(NSColor.white.cgColor)
        ctx.setLineWidth(1.5)
        ctx.setLineCap(.round)
        let p: CGFloat = r.width * 0.30
        ctx.move(to: CGPoint(x: r.minX + p,    y: r.minY + p))
        ctx.addLine(to: CGPoint(x: r.maxX - p, y: r.maxY - p))
        ctx.move(to: CGPoint(x: r.minX + p,    y: r.maxY - p))
        ctx.addLine(to: CGPoint(x: r.maxX - p, y: r.minY + p))
        ctx.strokePath()
    }

    // Swallow mouseDown so the parent cell's mouseDown doesn't fire.
    override func mouseDown(with event: NSEvent) {}

    override func mouseUp(with event: NSEvent) {
        let inside = bounds.contains(convert(event.locationInWindow, from: nil))
        if inside { onClick?() }
    }
}
