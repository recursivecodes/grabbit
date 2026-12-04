import AppKit
import ScreenCaptureKit

/// A scrolling capture in progress: the chosen area is outlined, a small
/// panel shows how long the image is so far, and frames of the area are taken
/// over and over while the user scrolls it. `ScrollStitcher` joins them; Done
/// sends the result on like any other capture.
///
/// Grabbit's own windows (the outline and the panel) are left out of the
/// frames, and mouse events pass through the outline, so the user scrolls the
/// app underneath as usual.
@MainActor
final class ScrollingCapture {

    private static var current: ScrollingCapture?

    /// Starts on `rect` (in the screen's points, y down from its top, as the
    /// region overlay gives it).
    static func start(rect: NSRect, screen: NSScreen) {
        current?.cancel()
        let capture = ScrollingCapture(rect: rect, screen: screen)
        current = capture
        capture.begin()
    }

    private let rect: NSRect          // whole points, y down
    private let screen: NSScreen
    private let outline: NSWindow
    private let panel: ScrollingCapturePanel
    private var task: Task<CGImage?, Never>?
    private var ending = false

    private init(rect: NSRect, screen: NSScreen) {
        // Whole points, so every frame lines up with whole pixels.
        let r = NSRect(x: rect.minX.rounded(), y: rect.minY.rounded(),
                       width: rect.width.rounded(), height: rect.height.rounded())
        self.rect = r
        self.screen = screen

        // The area in AppKit screen coordinates (y up).
        let onScreen = NSRect(x: screen.frame.minX + r.minX, y: screen.frame.maxY - r.maxY,
                              width: r.width, height: r.height)

        outline = NSWindow(contentRect: onScreen.insetBy(dx: -4, dy: -4), styleMask: .borderless,
                           backing: .buffered, defer: false)
        outline.isOpaque = false
        outline.backgroundColor = .clear
        outline.hasShadow = false
        outline.ignoresMouseEvents = true
        outline.level = .floating
        outline.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        outline.contentView = OutlineView()

        panel = ScrollingCapturePanel()
        panel.place(near: onScreen, on: screen)
    }

    private func begin() {
        panel.onDone   = { [weak self] in self?.finish() }
        panel.onCancel = { [weak self] in self?.cancel() }
        outline.orderFrontRegardless()
        panel.orderFrontRegardless()   // above the outline (see the macOS 13 grab)

        let scale = screen.backingScaleFactor
        let stitcher = ScrollStitcher(ignoreRight: Int(16 * scale))
        let grab = makeGrabber(scale: scale)
        task = Task.detached(priority: .userInitiated) { [weak self] in
            // Let the region overlay finish disappearing first.
            try? await Task.sleep(nanoseconds: 150_000_000)
            while !Task.isCancelled {
                if let frame = await grab() {
                    let step = stitcher.add(frame)
                    let size = (stitcher.width, stitcher.height)
                    await MainActor.run { self?.panel.show(step: step, width: size.0, height: size.1) }
                    if step == .full { break }
                }
                try? await Task.sleep(nanoseconds: 50_000_000)
            }
            return stitcher.result()
        }
    }

    /// A function that takes one frame of the area.
    private func makeGrabber(scale: CGFloat) -> () async -> CGImage? {
        let r = rect, screen = screen
        if #available(macOS 14.0, *) {
            let displayID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
                ?? CGMainDisplayID()
            let config = SCStreamConfiguration()
            config.sourceRect  = r
            config.width       = Int(r.width * scale)
            config.height      = Int(r.height * scale)
            config.scalesToFit = false
            config.showsCursor = false
            var filter: SCContentFilter?
            return {
                if filter == nil {
                    // Everything on the display except Grabbit's own windows.
                    guard let content = try? await SCShareableContent.excludingDesktopWindows(
                              false, onScreenWindowsOnly: true),
                          let display = content.displays.first(where: { $0.displayID == displayID })
                    else { return nil }
                    let me = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
                    filter = SCContentFilter(display: display, excludingApplications: me, exceptingWindows: [])
                }
                return try? await SCScreenshotManager.captureImage(contentFilter: filter!, configuration: config)
            }
        } else {
            // Everything below the outline window (the panel is above it).
            let below = CGWindowID(outline.windowNumber)
            let primaryHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
            let quartz = CGRect(x: screen.frame.minX + r.minX,
                                y: primaryHeight - screen.frame.maxY + r.minY,
                                width: r.width, height: r.height)
            return {
                CGWindowListCreateImage(quartz, .optionOnScreenBelowWindow, below,
                                        [.bestResolution, .boundsIgnoreFraming])
            }
        }
    }

    // MARK: Ending

    private func finish() {
        guard !ending, let task else { return }
        ending = true
        panel.showFinishing()
        task.cancel()
        Task { @MainActor in
            let image = await task.value
            close()
            if let image {
                CaptureSession.captureDidFinish(
                    image: NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height)))
            }
            CaptureSession.captureDidEnd()
        }
    }

    private func cancel() {
        guard !ending else { return }
        ending = true
        task?.cancel()
        close()
        CaptureSession.captureDidEnd()
    }

    private func close() {
        outline.orderOut(nil)
        panel.orderOut(nil)
        if Self.current === self { Self.current = nil }
    }
}

// MARK: - Outline

/// A dashed line just outside the area (so it never shows in the frames).
private final class OutlineView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(rect: bounds.insetBy(dx: 2, dy: 2))
        path.lineWidth = 2
        NSColor.white.withAlphaComponent(0.9).setStroke()
        path.stroke()
        path.setLineDash([6, 4], count: 2, phase: 0)
        NSColor.controlAccentColor.setStroke()
        path.stroke()
    }
}

// MARK: - Panel

/// The small floating panel: what to do, the size so far, Cancel and Done.
/// It doesn't take focus from the app being scrolled.
final class ScrollingCapturePanel: NSPanel {

    var onDone: (() -> Void)?
    var onCancel: (() -> Void)?

    private let message = NSTextField(labelWithString: "Scroll down slowly through the area")
    private let size    = NSTextField(labelWithString: "")
    private let done    = NSButton(title: "Done", target: nil, action: nil)
    private let cancelButton = NSButton(title: "Cancel", target: nil, action: nil)

    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 360, height: 64),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .floating
        isFloatingPanel = true
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]

        let bg = NSVisualEffectView()
        bg.material = .hudWindow
        bg.blendingMode = .behindWindow
        bg.state = .active
        bg.wantsLayer = true
        bg.layer?.cornerRadius = 10
        bg.layer?.masksToBounds = true
        contentView = bg

        message.font = .systemFont(ofSize: 12, weight: .medium)
        size.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        size.textColor = .secondaryLabelColor
        done.bezelStyle = .rounded
        done.keyEquivalent = "\r"
        done.target = self; done.action = #selector(doneClicked)
        cancelButton.bezelStyle = .rounded
        cancelButton.target = self; cancelButton.action = #selector(cancelClicked)

        let text = NSStackView(views: [message, size])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 2
        let row = NSStackView(views: [text, cancelButton, done])
        row.orientation = .horizontal
        row.spacing = 8
        row.edgeInsets = NSEdgeInsets(top: 10, left: 14, bottom: 10, right: 12)
        row.translatesAutoresizingMaskIntoConstraints = false
        bg.addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: bg.leadingAnchor),
            row.trailingAnchor.constraint(equalTo: bg.trailingAnchor),
            row.topAnchor.constraint(equalTo: bg.topAnchor),
            row.bottomAnchor.constraint(equalTo: bg.bottomAnchor),
        ])
        text.setContentHuggingPriority(.defaultLow, for: .horizontal)
        setContentSize(row.fittingSize)
    }

    /// Below the area if there's room, else above it, else inside its bottom edge.
    func place(near area: NSRect, on screen: NSScreen) {
        let vis = screen.visibleFrame, s = frame.size, gap: CGFloat = 12
        let x = min(max(area.midX - s.width / 2, vis.minX + 8), vis.maxX - s.width - 8)
        var y = area.minY - gap - s.height
        if y < vis.minY + 8 { y = area.maxY + gap }
        if y + s.height > vis.maxY - 8 { y = area.minY + gap }
        setFrameOrigin(NSPoint(x: x, y: y))
    }

    func show(step: ScrollStitcher.Step, width: Int, height: Int) {
        size.stringValue = "\(width) × \(height) px"
        switch step {
        case .first, .added, .unchanged:
            message.stringValue = "Scroll down slowly through the area"
        case .backwards:
            message.stringValue = "Scroll back down to carry on"
        case .noMatch:
            message.stringValue = "Lost the place: scroll back a little, more slowly"
        case .full:
            message.stringValue = "That's as long as it gets: click Done"
        }
    }

    func showFinishing() {
        message.stringValue = "Finishing…"
        done.isEnabled = false
        cancelButton.isEnabled = false
    }

    @objc private func doneClicked()   { onDone?() }
    @objc private func cancelClicked() { onCancel?() }
}
