import CoreGraphics
import Foundation

/// Joins frames of a scrolling area, taken while the user scrolls down, into
/// one tall image.
///
/// Each new frame is matched against the last one it accepted: rows that
/// stay put (a toolbar, a cookie bar) are the fixed header and footer, and
/// the rest is the scrolling area, which has moved up by some number of
/// pixels. That distance is found by matching rows that appear only once in
/// each frame, then checked over the whole overlap. Only what scrolled into
/// view is added, so the header appears once at the top and the footer once
/// at the bottom.
///
/// Frames that don't fit (unchanged, scrolled back up, or moved so far that
/// nothing overlaps) are skipped; the next frame is compared with the last
/// good one again, so scrolling back down to where it was picks up again.
///
/// Rows are compared exactly, which is what screen captures of a scrolled
/// page give (content moves by whole pixels).
final class ScrollStitcher {

    enum Step: Equatable {
        case first              // the first frame
        case added(rows: Int)   // scrolled down; this many new rows
        case unchanged          // nothing moved
        case backwards          // scrolled up: ignored until it's back
        case noMatch            // too far, too fast, or something changed
        case full               // the image has reached `maxHeight`
    }

    let maxHeight: Int
    /// Columns at the right edge left out of the matching (where an overlay
    /// scroll bar appears while scrolling).
    let ignoreRight: Int
    /// The fewest overlapping rows a match needs.
    let minOverlap: Int

    private(set) var width = 0
    private(set) var frameHeight = 0
    private var colorSpace: CGColorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

    private struct Frame { var pixels: [UInt8]; var hashes: [UInt64] }
    /// The last accepted frame and where its top row is in the result.
    private var ref: Frame?
    private var refTop = 0
    /// The result so far: rows 0..<rows (RGBA, top row first). The rest of the
    /// last frame (from `rows - refTop` down) is added by `result()`.
    private var out: [UInt8] = []
    private var rows = 0
    private var lastStep = 0

    init(maxHeight: Int = 30_000, ignoreRight: Int = 0, minOverlap: Int = 8) {
        self.maxHeight = maxHeight
        self.ignoreRight = ignoreRight
        self.minOverlap = minOverlap
    }

    /// How tall the image would be if it ended now.
    var height: Int { ref == nil ? 0 : max(rows, refTop + frameHeight) }

    var frameCount: Int { ref == nil ? 0 : 1 + acceptedCount }
    private var acceptedCount = 0

    // MARK: Adding frames

    @discardableResult
    func add(_ image: CGImage) -> Step {
        guard let frame = render(image) else { return .noMatch }
        guard let ref else {
            width = image.width; frameHeight = image.height
            if let cs = image.colorSpace, cs.model == .rgb { colorSpace = cs }
            self.ref = frame; refTop = 0
            return .first
        }
        guard image.width == width, image.height == frameHeight else { return .noMatch }
        let h = frameHeight
        let a = ref.hashes, b = frame.hashes

        // Fixed bands: rows that are the same, in the same place, in both.
        var top = 0
        while top < h, a[top] == b[top] { top += 1 }
        if top == h { return .unchanged }
        var bottom = 0
        while bottom < h - top, a[h - 1 - bottom] == b[h - 1 - bottom] { bottom += 1 }
        let zone = top..<(h - bottom)

        guard let d = offset(from: a, to: b, in: zone) else { return .noMatch }
        if d < 0 { return .backwards }
        if refTop + d + h > maxHeight { return .full }

        // What the last frame showed that's now behind the new one's header
        // (on the first match: the header itself and what's below it)...
        let before = height
        let newTop = refTop + d
        append(ref, from: rows - refTop, to: min(d + top, h - bottom))
        // ...then what scrolled into view.
        append(frame, from: max(top, rows - newTop), to: h - bottom)

        self.ref = frame; refTop = newTop; lastStep = d
        acceptedCount += 1
        return .added(rows: height - before)
    }

    /// How far the scrolling `zone` moved up from `a` to `b` (negative: down),
    /// or nil when it can't be told.
    private func offset(from a: [UInt64], to b: [UInt64], in zone: Range<Int>) -> Int? {
        // Rows that appear once in each frame's zone vote for an offset.
        func unique(_ hs: [UInt64]) -> [UInt64: Int] {
            var seen: [UInt64: Int] = [:]
            for y in zone { seen[hs[y]] = seen[hs[y]] == nil ? y : -1 }
            return seen.filter { $0.value >= 0 }
        }
        let ua = unique(a), ub = unique(b)
        var votes: [Int: Int] = [:]
        for (hash, yb) in ub { if let ya = ua[hash] { votes[ya - yb, default: 0] += 1 } }
        // Most votes first; on a tie, the one nearest the last step.
        let ranked = votes.filter { $0.key != 0 }.sorted {
            $0.value != $1.value ? $0.value > $1.value : abs($0.key - lastStep) < abs($1.key - lastStep)
        }
        // Check the best few over the whole overlap.
        for (d, _) in ranked.prefix(4) {
            let overlap = d > 0 ? zone.lowerBound..<(zone.upperBound - d)
                                : (zone.lowerBound - d)..<zone.upperBound
            guard overlap.count >= minOverlap else { continue }
            var same = 0
            for y in overlap where b[y] == a[y + d] { same += 1 }
            if same * 100 >= overlap.count * 95 { return d }
        }
        return nil
    }

    // MARK: Result

    /// The stitched image: everything added so far plus the rest of the last
    /// frame (its footer).
    func result() -> CGImage? {
        guard let ref else { return nil }
        var pixels = out
        let first = max(0, rows - refTop)
        if first < frameHeight {
            let bpr = width * 4
            pixels.append(contentsOf: ref.pixels[(first * bpr)..<(frameHeight * bpr)])
        }
        let total = pixels.count / (width * 4)
        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(width: width, height: total, bitsPerComponent: 8, bitsPerPixel: 32,
                       bytesPerRow: width * 4, space: colorSpace,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    // MARK: Pixels

    /// Adds frame rows `from..<to` to the result (nothing when `to <= from`).
    private func append(_ f: Frame, from: Int, to: Int) {
        let from = max(0, from), to = min(frameHeight, to)
        guard from < to else { return }
        let bpr = width * 4
        out.append(contentsOf: f.pixels[(from * bpr)..<(to * bpr)])
        rows += to - from
    }

    /// The frame's pixels (RGBA, top row first) and a hash of each row.
    private func render(_ image: CGImage) -> Frame? {
        let w = image.width, h = image.height
        guard w > 0, h > 0 else { return nil }
        let space = (image.colorSpace?.model == .rgb ? image.colorSpace : nil) ?? colorSpace
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        let ok = pixels.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                      bytesPerRow: w * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { return nil }
        let matchBytes = max(1, w - ignoreRight) * 4
        var hashes = [UInt64](repeating: 0, count: h)
        pixels.withUnsafeBytes { buf in
            for y in 0..<h {
                // FNV-1a over 8 bytes at a time, then the odd bytes.
                var hash: UInt64 = 0xcbf29ce484222325
                let row = y * w * 4
                var i = 0
                while i + 8 <= matchBytes {
                    hash = (hash ^ buf.loadUnaligned(fromByteOffset: row + i, as: UInt64.self)) &* 0x100000001b3
                    i += 8
                }
                while i < matchBytes {
                    hash = (hash ^ UInt64(buf[row + i])) &* 0x100000001b3
                    i += 1
                }
                hashes[y] = hash
            }
        }
        return Frame(pixels: pixels, hashes: hashes)
    }
}
