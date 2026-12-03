import CoreGraphics

/// Where ⌘V puts a pasted image, as a rect in normalized image coordinates
/// (0–1, y=0 at the bottom) like every annotation.
enum PastePlacement {

    /// Back where it was copied from in the same image, nudged right and down
    /// by `nudge` (normalized) so it's visible, and kept inside the image.
    static func nearOriginal(_ copied: CGRect, nudge: CGSize) -> CGRect {
        CGRect(x: min(copied.minX + nudge.width, max(0, 1 - copied.width)),
               y: max(copied.minY - nudge.height, 0),
               width: copied.width, height: copied.height)
    }

    /// A rect of `size` centred on `point` (normalized: where the pointer is),
    /// moved just enough to stay inside the image when it fits.
    static func around(_ point: CGPoint, size: CGSize) -> CGRect {
        func place(_ centre: CGFloat, _ length: CGFloat) -> CGFloat {
            let start = centre - length / 2
            return length <= 1 ? min(max(start, 0), 1 - length) : start
        }
        return CGRect(x: place(point.x, size.width), y: place(point.y, size.height),
                      width: size.width, height: size.height)
    }

    /// How far to move copied items whose box is `bounds` so they're centred
    /// on `point` (and inside the image when they fit), as for `around`.
    static func offset(moving bounds: CGRect, to point: CGPoint) -> CGVector {
        let target = around(point, size: bounds.size)
        return CGVector(dx: target.minX - bounds.minX, dy: target.minY - bounds.minY)
    }

    /// An image of `pixelSize` at one image pixel per base-image pixel, scaled
    /// down (keeping its shape) to fit within 90% of the base image, centred.
    static func centred(pixelSize: CGSize, in baseSize: CGSize) -> CGRect {
        guard baseSize.width > 0, baseSize.height > 0 else { return .zero }
        var w = pixelSize.width / baseSize.width
        var h = pixelSize.height / baseSize.height
        let fit = min(1, 0.9 / max(w, h))
        w *= fit; h *= fit
        return CGRect(x: (1 - w) / 2, y: (1 - h) / 2, width: w, height: h)
    }
}
