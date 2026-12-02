import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins

// MARK: - Shared blur filter (used by both export rendering and live overlay preview)

func blurFilter(ciImage: CIImage, pixelRect: CGRect,
                style: BlurStyle, intensity: CGFloat,
                imageSize: CGSize) -> CIImage? {
    let t = max(0.01, intensity / 100.0)

    switch style {
    case .blur:
        let shortSide = min(pixelRect.width, pixelRect.height)
        let radius = t * shortSide * 0.45
        guard let clampFilter = CIFilter(name: "CIAffineClamp") else { return nil }
        clampFilter.setValue(ciImage, forKey: kCIInputImageKey)
        clampFilter.setValue(CGAffineTransform.identity, forKey: "inputTransform")
        guard let clamped = clampFilter.outputImage else { return nil }
        guard let blurFilter = CIFilter(name: "CIGaussianBlur") else { return nil }
        blurFilter.setValue(clamped, forKey: kCIInputImageKey)
        blurFilter.setValue(radius,  forKey: kCIInputRadiusKey)
        return blurFilter.outputImage?.cropped(to: pixelRect)

    case .pixelate:
        let shortSide = min(pixelRect.width, pixelRect.height)
        let pixelSize = max(1.0, t * shortSide * 0.1)
        guard let filter = CIFilter(name: "CIPixellate") else { return nil }
        filter.setValue(ciImage.cropped(to: pixelRect), forKey: kCIInputImageKey)
        filter.setValue(pixelSize, forKey: kCIInputScaleKey)
        filter.setValue(CIVector(cgPoint: CGPoint(x: pixelRect.minX, y: pixelRect.minY)),
                        forKey: kCIInputCenterKey)
        return filter.outputImage?.cropped(to: pixelRect)
    }
}

// MARK: - CGContext drawing helper
//
// All rendering uses CGContext directly so output pixel dimensions are exactly
// NSImage.size (which we keep == pixel dimensions throughout the pipeline).
// lockFocus() must NOT be used for export rendering because on a Retina display
// it creates a 2× backing store, doubling the output pixel count.

private func makeBitmapContext(width: Int, height: Int) -> CGContext? {
    CGContext(
        data: nil, width: width, height: height,
        bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )
}

/// Draws `base` into a new CGContext of the same pixel size, then calls `draw`
/// with an NSGraphicsContext wrapping that CGContext so AppKit drawing APIs
/// (NSBezierPath, NSAttributedString, etc.) work at 1 pt = 1 px.
/// Returns an NSImage whose size == pixel dimensions.
private func drawOverBase(_ base: NSImage, draw: (CGSize) -> Void) -> NSImage {
    let w = Int(base.size.width), h = Int(base.size.height)
    guard w > 0, h > 0,
          let baseCG = base.cgImage(forProposedRect: nil, context: nil, hints: nil),
          let ctx = makeBitmapContext(width: w, height: h)
    else { return base }

    // Draw the base image.
    ctx.draw(baseCG, in: CGRect(x: 0, y: 0, width: w, height: h))

    // Push an NSGraphicsContext so AppKit drawing APIs work in this CGContext.
    // scaleFactor:1 means 1 pt == 1 px — no Retina doubling.
    let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: false)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = nsCtx
    draw(CGSize(width: w, height: h))
    NSGraphicsContext.restoreGraphicsState()

    guard let result = ctx.makeImage() else { return base }
    return NSImage(cgImage: result, size: base.size)
}

// MARK: - GrabbitDocument rendering

extension GrabbitDocument {

    // MARK: - Full render pipeline

    /// Renders the document to a flat NSImage suitable for export or clipboard.
    /// `displayWidth` is the width of the image as shown in the editor (points),
    /// used to compute the pixel-to-display scale for stroke weights.
    func rendered(displayWidth: CGFloat = 0) -> NSImage {
        var img = (borderEnabled && borderWeight > 0) ? withBorder(currentImage) : currentImage
        img = withAnnotations(img, displayWidth: displayWidth)
        if shadowEnabled && shadowOpacity > 0 { img = withShadow(img) }
        return img
    }

    /// Composites every annotation over `base` in ascending z-order — the same
    /// order the editor overlay draws them in — so Bring Forward / Send Backward
    /// are honoured in exported and copied images.
    ///
    /// Blur regions sample the un-annotated base (matching the live preview), and
    /// all spotlights are drawn as one combined overlay at the lowest spotlight
    /// z-order so they don't mask each other (also matching the preview).
    func withAnnotations(_ base: NSImage, displayWidth: CGFloat,
                         only ids: Set<UUID>? = nil) -> NSImage {
        let items = annotationDrawItems(sampling: base, displayWidth: displayWidth, only: ids)
        guard !items.isEmpty else { return base }
        return drawOverBase(base) { size in
            for item in items { item.draw(size) }
        }
    }

    typealias AnnotationDrawItem = (z: Int, draw: (CGSize) -> Void)

    /// Draw closures for the annotations (all, or just `ids`), sorted by
    /// ascending z-order. Each draws into the current NSGraphicsContext at the
    /// given pixel size. Blur regions sample `sampling` (the un-annotated base).
    private func annotationDrawItems(sampling base: NSImage, displayWidth: CGFloat,
                                     only ids: Set<UUID>?) -> [AnnotationDrawItem] {
        struct Item { let z: Int; let draw: (CGSize) -> Void }
        var items: [Item] = []
        func included(_ id: UUID) -> Bool { ids?.contains(id) ?? true }
        let blurRegions = self.blurRegions.filter { included($0.id) }
        let highlights  = self.highlights.filter  { included($0.id) }
        let spotlights  = self.spotlights.filter  { included($0.id) }
        let stepBadges  = self.stepBadges.filter  { included($0.id) }
        let arrows      = self.arrows.filter      { included($0.id) }
        let textAnnotations = self.textAnnotations.filter { included($0.id) }
        let shapes      = self.shapes.filter      { included($0.id) }
        let imageLayers = self.imageLayers.filter { included($0.id) }
        let balloons    = self.balloons.filter    { included($0.id) }

        let ciBase = base.cgImage(forProposedRect: nil, context: nil, hints: nil)
            .map { CIImage(cgImage: $0) }
        let ciContext = CIContext()
        func strokeScale(_ size: CGSize) -> CGFloat {
            displayWidth > 0 ? size.width / displayWidth : 1
        }
        func pixelRect(_ norm: CGRect, _ size: CGSize) -> CGRect {
            CGRect(x: norm.origin.x * size.width,  y: norm.origin.y * size.height,
                   width: norm.width * size.width, height: norm.height * size.height).standardized
        }

        for region in blurRegions {
            items.append(Item(z: region.zOrder) { size in
                guard let ciBase else { return }
                let rect = pixelRect(region.rect, size)
                guard rect.width > 1, rect.height > 1,
                      let filtered = blurFilter(ciImage: ciBase, pixelRect: rect,
                                                style: region.style, intensity: region.intensity,
                                                imageSize: size),
                      let cg = ciContext.createCGImage(filtered, from: rect)
                else { return }
                NSGraphicsContext.current?.cgContext.draw(cg, in: rect)
            })
        }

        for h in highlights {
            items.append(Item(z: h.zOrder) { size in
                h.color.withAlphaComponent(min(max(h.opacity, 0.05), 0.85)).setFill()
                NSBezierPath(rect: pixelRect(h.rect, size)).fill()
            })
        }

        if let minZ = spotlights.map(\.zOrder).min() {
            let sorted = spotlights.sorted { $0.zOrder < $1.zOrder }
            items.append(Item(z: minZ) { size in
                // One overlay covering the whole image, with every spotlight punched out.
                let overlay = NSBezierPath(rect: CGRect(origin: .zero, size: size))
                for s in sorted {
                    let spotRect = pixelRect(s.rect, size)
                    switch s.shapeType {
                    case .rectangle:        overlay.appendRect(spotRect)
                    case .circle:           overlay.appendOval(in: spotRect)
                    case .roundedRectangle: overlay.appendRoundedRect(spotRect, xRadius: 10, yRadius: 10)
                    }
                }
                overlay.windingRule = .evenOdd
                // Use the first spotlight's color/opacity for the combined overlay.
                let first = sorted[0]
                first.overlayColor.withAlphaComponent(min(max(first.overlayOpacity, 0.05), 0.95)).setFill()
                overlay.fill()
            })
        }

        for badge in stepBadges {
            items.append(Item(z: badge.zOrder) { size in
                let cx = badge.center.x * size.width
                let cy = badge.center.y * size.height
                let d  = badge.diameter * strokeScale(size)
                let r  = d / 2
                let circle = NSBezierPath(ovalIn: CGRect(x: cx - r, y: cy - r, width: d, height: d))
                badge.fillColor.setFill(); circle.fill()
                let font  = NSFont.boldSystemFont(ofSize: d * 0.45)
                let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: badge.textColor]
                let attrStr = NSAttributedString(string: "\(badge.number)", attributes: attrs)
                let sz = attrStr.size()
                attrStr.draw(at: CGPoint(x: cx - sz.width / 2, y: cy - sz.height / 2))
            })
        }

        for arrow in arrows {
            items.append(Item(z: arrow.zOrder) { size in
                let s = CGPoint(x: arrow.start.x * size.width, y: arrow.start.y * size.height)
                let e = CGPoint(x: arrow.end.x   * size.width, y: arrow.end.y   * size.height)
                self.renderArrowIntoContext(from: s, to: e,
                                            weight: arrow.weight * strokeScale(size),
                                            color: arrow.color)
            })
        }

        for ann in textAnnotations where !ann.content.isEmpty {
            items.append(Item(z: ann.zOrder) { size in
                let scale = strokeScale(size)
                let pt    = CGPoint(x: ann.position.x * size.width, y: ann.position.y * size.height)
                let font  = NSFont(name: ann.fontName, size: ann.fontSize * scale)
                            ?? NSFont.boldSystemFont(ofSize: ann.fontSize * scale)
                if ann.outlineWeight > 0 {
                    makeTextAttrStr(ann.content, font: font,
                                    fontColor: .clear, outlineColor: ann.outlineColor,
                                    outlineWeight: ann.outlineWeight * scale, strokeOnly: true)
                        .draw(at: pt)
                }
                makeTextAttrStr(ann.content, font: font,
                                fontColor: ann.fontColor, outlineColor: ann.outlineColor,
                                outlineWeight: ann.outlineWeight * scale, strokeOnly: false)
                    .draw(at: pt)
            })
        }

        for shape in shapes {
            items.append(Item(z: shape.zOrder) { size in
                let scale = strokeScale(size)
                let rect  = pixelRect(shape.rect, size)
                let path  = NSBezierPath()
                switch shape.shapeType {
                case .circle:           path.appendOval(in: rect)
                case .rectangle:        path.appendRect(rect)
                case .roundedRectangle:
                    let cr = max(0, min(shape.cornerRadius * scale, min(rect.width, rect.height) / 2))
                    path.appendRoundedRect(rect, xRadius: cr, yRadius: cr)
                }
                if shape.fillColor.alphaComponent > 0 {
                    shape.fillColor.setFill(); path.fill()
                }
                if shape.borderWeight > 0 {   // a 0-width stroke would still draw a hairline
                    shape.borderColor.setStroke()
                    path.lineWidth = shape.borderWeight * scale
                    path.stroke()
                }
            })
        }

        for layer in imageLayers {
            items.append(Item(z: layer.zOrder) { size in
                guard let ctx = NSGraphicsContext.current?.cgContext else { return }
                ctx.saveGState()
                ctx.interpolationQuality = .high
                ctx.draw(layer.image, in: pixelRect(layer.rect, size))
                ctx.restoreGState()
            })
        }

        for balloon in balloons {
            items.append(Item(z: balloon.zOrder) { size in
                let tips = balloon.tails.map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) }
                BalloonGeometry.draw(balloon, body: pixelRect(balloon.rect, size), tips: tips,
                                     scale: strokeScale(size))
            })
        }

        return items.sorted { $0.z < $1.z }.map { (z: $0.z, draw: $0.draw) }
    }

    // MARK: - Region copy / flatten

    /// The base image exactly as the editor displays it underneath the
    /// annotations (i.e. with the border, when enabled). Normalized annotation
    /// coordinates are relative to this image.
    var displayedBaseImage: NSImage {
        (borderEnabled && borderWeight > 0) ? withBorder(currentImage) : currentImage
    }

    /// Pixels of the un-annotated base image inside `normRect` (normalized,
    /// y=0 at bottom). Returns nil for an empty or out-of-bounds rect.
    func basePixels(in normRect: CGRect) -> CGImage? {
        let base = displayedBaseImage
        let w = Int(base.size.width), h = Int(base.size.height)
        guard let full = pixelExactCGImage(base) else { return nil }

        // CGImage cropping uses a top-left origin; our normalized rects are bottom-left.
        let r = normRect.standardized
        let crop = CGRect(x: r.minX * CGFloat(w), y: (1 - r.maxY) * CGFloat(h),
                          width: r.width * CGFloat(w), height: r.height * CGFloat(h))
            .integral
            .intersection(CGRect(x: 0, y: 0, width: w, height: h))
        guard !crop.isNull, crop.width >= 1, crop.height >= 1 else { return nil }
        return full.cropping(to: crop)
    }

    /// The base image (`currentImage`, no border) with `normRect` cleared to
    /// transparent. `normRect` is relative to the displayed base like every
    /// annotation rect, and is rounded outward exactly as `basePixels` does.
    func baseImage(clearing normRect: CGRect) -> NSImage? {
        let shown = displayedBaseImage
        let bw = (borderEnabled && borderWeight > 0) ? borderWeight : 0
        let w = Int(currentImage.size.width), h = Int(currentImage.size.height)
        guard let cg = pixelExactCGImage(currentImage),
              let ctx = makeBitmapContext(width: w, height: h) else { return nil }
        let r = normRect.standardized
        let clear = CGRect(x: r.minX * shown.size.width, y: r.minY * shown.size.height,
                           width: r.width * shown.size.width, height: r.height * shown.size.height)
            .integral
            .offsetBy(dx: -bw, dy: -bw)
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        ctx.clear(clear)
        guard let out = ctx.makeImage() else { return nil }
        return NSImage(cgImage: out, size: currentImage.size)
    }

    /// Renders only `ids` (in z-order) onto a transparent canvas the size of the
    /// displayed base, then crops to the visible (non-transparent) pixels.
    /// Returns the cropped image and its normalized rect, or nil if nothing
    /// visible was drawn.
    func renderedLayer(only ids: Set<UUID>, displayWidth: CGFloat) -> (CGImage, CGRect)? {
        let base  = displayedBaseImage
        let items = annotationDrawItems(sampling: base, displayWidth: displayWidth, only: ids)
        let w = Int(base.size.width), h = Int(base.size.height)
        guard !items.isEmpty, w > 0, h > 0,
              let ctx = makeBitmapContext(width: w, height: h) else { return nil }
        let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: false)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = nsCtx
        for item in items { item.draw(CGSize(width: w, height: h)) }
        NSGraphicsContext.restoreGraphicsState()

        // Bounding box of non-transparent pixels. Bitmap memory row 0 is the
        // top row of the image. RGBA premultipliedLast → alpha is byte 3.
        guard let data = ctx.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        let bpr = ctx.bytesPerRow
        var minX = w, minY = h, maxX = -1, maxY = -1
        for y in 0..<h {
            let row = data + y * bpr
            var x = 0
            while x < w {
                if row[x * 4 + 3] != 0 {
                    if x < minX { minX = x }
                    if x > maxX { maxX = x }
                    if y < minY { minY = y }
                    if y > maxY { maxY = y }
                }
                x += 1
            }
        }
        guard maxX >= minX, maxY >= minY, let full = ctx.makeImage() else { return nil }
        let cropTL = CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
        guard let cropped = full.cropping(to: cropTL) else { return nil }
        let norm = CGRect(x: CGFloat(minX) / CGFloat(w),
                          y: 1 - CGFloat(maxY + 1) / CGFloat(h),   // back to bottom-left origin
                          width: cropTL.width / CGFloat(w),
                          height: cropTL.height / CGFloat(h))
        return (cropped, norm)
    }

    /// The base image with `ids` baked in (z-order), at the base image's own
    /// size: the border (if enabled) is trimmed back off so it isn't applied
    /// twice, and no shadow is added.
    func bakedBaseImage(only ids: Set<UUID>, displayWidth: CGFloat) -> NSImage {
        let hasBorder = borderEnabled && borderWeight > 0
        let composite = withAnnotations(displayedBaseImage, displayWidth: displayWidth, only: ids)
        guard let cg = composite.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return currentImage
        }
        let out = hasBorder
            ? cg.cropping(to: CGRect(x: borderWeight, y: borderWeight,
                                     width: currentImage.size.width,
                                     height: currentImage.size.height).integral) ?? cg
            : cg
        return NSImage(cgImage: out, size: NSSize(width: out.width, height: out.height))
    }

    /// `image` as a CGImage of exactly image.size pixels (ignores DPI metadata).
    /// The base image on a canvas of `rect` (in the base's units, origin at
    /// its bottom-left): transparent where it reaches past the image, cropped
    /// where it's inside. Keeps the image's own pixel density.
    func canvasImage(_ rect: CGRect) -> NSImage? {
        let size = currentImage.size
        guard size.width > 0,
              let cg = currentImage.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let k = CGFloat(cg.width) / size.width   // pixels per unit
        let w = Int((rect.width * k).rounded()), h = Int((rect.height * k).rounded())
        guard w > 0, h > 0, let ctx = makeBitmapContext(width: w, height: h) else { return nil }
        ctx.interpolationQuality = .none
        ctx.draw(cg, in: CGRect(x: -rect.minX * k, y: -rect.minY * k,
                                width: CGFloat(cg.width), height: CGFloat(cg.height)))
        guard let out = ctx.makeImage() else { return nil }
        return NSImage(cgImage: out, size: rect.size)
    }

    func pixelExactCGImage(_ image: NSImage) -> CGImage? {
        let w = Int(image.size.width), h = Int(image.size.height)
        guard w > 0, h > 0, let ctx = makeBitmapContext(width: w, height: h) else { return nil }
        let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: false)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = nsCtx
        image.draw(in: CGRect(x: 0, y: 0, width: w, height: h))
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()
    }

    func withBorder(_ base: NSImage) -> NSImage {
        let bw = borderWeight
        let outW = Int(base.size.width  + bw * 2)
        let outH = Int(base.size.height + bw * 2)
        guard outW > 0, outH > 0,
              let baseCG = base.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let ctx = makeBitmapContext(width: outW, height: outH)
        else { return base }

        // Fill border color.
        if let cgColor = borderColor.cgColor as CGColor? {
            ctx.setFillColor(cgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: outW, height: outH))
        }
        // Draw base image inset by border width.
        ctx.draw(baseCG, in: CGRect(x: bw, y: bw,
                                    width: base.size.width, height: base.size.height))
        guard let result = ctx.makeImage() else { return base }
        return NSImage(cgImage: result,
                       size: NSSize(width: outW, height: outH))
    }

    func withShadow(_ base: NSImage) -> NSImage {
        let blur = shadowBlur
        let pad  = blur * 2 + max(abs(shadowOffsetX), abs(shadowOffsetY)) + 8
        let outW = Int(base.size.width  + pad * 2)
        let outH = Int(base.size.height + pad * 2)
        guard outW > 0, outH > 0,
              let baseCG = base.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let ctx = makeBitmapContext(width: outW, height: outH)
        else { return base }

        let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: false)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = nsCtx

        let sh = NSShadow()
        sh.shadowBlurRadius = blur
        sh.shadowOffset     = NSSize(width: shadowOffsetX, height: shadowOffsetY)
        sh.shadowColor      = shadowColor.withAlphaComponent(shadowOpacity)
        sh.set()

        // Draw base image into the padded canvas.
        let baseImg = NSImage(cgImage: baseCG, size: base.size)
        baseImg.draw(in: NSRect(x: pad, y: pad,
                                width: base.size.width, height: base.size.height))

        NSGraphicsContext.restoreGraphicsState()
        guard let result = ctx.makeImage() else { return base }
        return NSImage(cgImage: result,
                       size: NSSize(width: outW, height: outH))
    }

    // MARK: - Arrow drawing helper (used by both rendering and overlay preview)

    func renderArrowIntoContext(from: CGPoint, to: CGPoint, weight: CGFloat, color: NSColor) {
        guard hypot(to.x - from.x, to.y - from.y) > 3 else { return }
        let body = NSBezierPath()
        body.move(to: from); body.line(to: to)
        body.lineWidth = weight; body.lineCapStyle = .round
        color.setStroke(); body.stroke()
        let angle = atan2(to.y - from.y, to.x - from.x)
        let headLen = max(weight * 3.5, 12.0)
        let head = NSBezierPath(); head.lineCapStyle = .round
        for sign: CGFloat in [-.pi/6, .pi/6] {
            head.move(to: to)
            head.line(to: CGPoint(x: to.x - headLen * cos(angle + sign),
                                  y: to.y - headLen * sin(angle + sign)))
        }
        head.lineWidth = weight; color.setStroke(); head.stroke()
    }
}
