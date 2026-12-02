import CoreGraphics

/// Growing and cropping the canvas (the base image) so that every annotation
/// stays on the same spot of the picture.
///
/// Annotations are normalized to the image as shown: the base plus its border,
/// if any (`displayedBaseImage`). So a canvas change starts as a rect in those
/// coordinates and becomes a rect for the new base, in the current base's
/// units (its `size`, origin at its bottom-left).
enum CanvasGeometry {

    /// The new base rect for a canvas whose shown edges move to `shown`
    /// (normalized). `border` is the border width on each side (0 for none).
    /// With `outward`, edges round outward to whole units, so whatever `shown`
    /// was grown to include stays inside; otherwise they round to the nearest.
    static func baseRect(forShown shown: CGRect, baseSize: CGSize, border: CGFloat,
                         outward: Bool) -> CGRect {
        let sw = baseSize.width + 2 * border, sh = baseSize.height + 2 * border
        let r = shown.standardized
        // The border stays the same width, so the base's edges move exactly
        // as far as the shown edges do.
        var minX = r.minX * sw, maxX = r.maxX * sw - 2 * border
        var minY = r.minY * sh, maxY = r.maxY * sh - 2 * border
        if outward {
            // Allow for floating-point noise (1.1 × 200 is a hair over 220).
            let e: CGFloat = 1e-6
            minX = (minX + e).rounded(.down); minY = (minY + e).rounded(.down)
            maxX = (maxX - e).rounded(.up);   maxY = (maxY - e).rounded(.up)
        } else {
            minX.round(); minY.round(); maxX.round(); maxY.round()
        }
        maxX = max(maxX, minX + 1); maxY = max(maxY, minY + 1)
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    /// The shown rect covering the whole image and `rect` (normalized), or nil
    /// when `rect` is already inside the image.
    static func shownRect(including rect: CGRect) -> CGRect? {
        let r = rect.standardized, e: CGFloat = 1e-6
        guard r.minX < -e || r.minY < -e || r.maxX > 1 + e || r.maxY > 1 + e else { return nil }
        return CGRect(x: 0, y: 0, width: 1, height: 1).union(r)
    }

    /// Moves normalized coordinates from the old canvas to the new one, once
    /// the base has become `baseRect`.
    struct Remap {
        private let oldShown: CGSize, newShown: CGSize, origin: CGPoint

        init(baseSize: CGSize, border: CGFloat, baseRect: CGRect) {
            oldShown = CGSize(width: baseSize.width + 2 * border, height: baseSize.height + 2 * border)
            newShown = CGSize(width: baseRect.width + 2 * border, height: baseRect.height + 2 * border)
            // A point's distance from the base's corner moves by the corner's
            // move, and the border adds the same amount before and after.
            origin = baseRect.origin
        }

        func point(_ p: CGPoint) -> CGPoint {
            CGPoint(x: (p.x * oldShown.width  - origin.x) / newShown.width,
                    y: (p.y * oldShown.height - origin.y) / newShown.height)
        }

        func rect(_ r: CGRect) -> CGRect {
            CGRect(origin: point(r.origin),
                   size: CGSize(width:  r.width  * oldShown.width  / newShown.width,
                                height: r.height * oldShown.height / newShown.height))
        }
    }
}
