import CoreGraphics
import Foundation
import Testing
@testable import GrabbitCore

/// Stitching a scrolling capture from frames of a made-up page.
@Suite("Scrolling capture")
struct ScrollStitcherTests {

    private let width = 40

    /// One row of pixels (RGBA).
    private typealias Row = [UInt8]

    /// A long page: mostly rows that differ, with blank bands (like the white
    /// space between paragraphs) where many rows are the same.
    private func pageRow(_ y: Int) -> Row {
        if (y / 25) % 4 == 3 { return Row(repeating: 255, count: width * 4) }
        return (0..<width).flatMap { x in [UInt8(y % 251), UInt8((y * 7 + x) % 256), UInt8(y / 251 * 50 + 10), 255] }
    }
    private func headerRow(_ i: Int) -> Row {
        (0..<width).flatMap { x in [200, UInt8(i * 10 % 256), UInt8(x * 3), 255] }
    }
    private func footerRow(_ i: Int) -> Row {
        (0..<width).flatMap { x in [10, 220, UInt8((i * 13 + x) % 256), 255] }
    }

    /// The frame shown when the page is scrolled down by `s` rows.
    private func frame(_ s: Int, height: Int = 120, header: Int = 0, footer: Int = 0) -> [Row] {
        (0..<header).map(headerRow)
            + (0..<(height - header - footer)).map { pageRow(s + $0) }
            + (0..<footer).map(footerRow)
    }

    /// What the stitched image should be after scrolling down to `s`.
    private func expected(_ s: Int, height: Int = 120, header: Int = 0, footer: Int = 0) -> [Row] {
        (0..<header).map(headerRow)
            + (0..<(s + height - header - footer)).map(pageRow)
            + (0..<footer).map(footerRow)
    }

    private func image(_ rows: [Row]) -> CGImage {
        let data = Data(rows.flatMap { $0 })
        return CGImage(width: width, height: rows.count, bitsPerComponent: 8, bitsPerPixel: 32,
                       bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: CGDataProvider(data: data as CFData)!, decode: nil,
                       shouldInterpolate: false, intent: .defaultIntent)!
    }

    private func rows(of image: CGImage) -> [Row] {
        var px = [UInt8](repeating: 0, count: image.width * image.height * 4)
        px.withUnsafeMutableBytes { buf in
            let ctx = CGContext(data: buf.baseAddress, width: image.width, height: image.height,
                                bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        let bpr = image.width * 4
        return (0..<image.height).map { Array(px[($0 * bpr)..<(($0 + 1) * bpr)]) }
    }

    private func stitch(_ offsets: [Int], header: Int = 0, footer: Int = 0) -> (ScrollStitcher, [ScrollStitcher.Step]) {
        let s = ScrollStitcher()
        let steps = offsets.map { s.add(image(frame($0, header: header, footer: footer))) }
        return (s, steps)
    }

    // MARK: -

    @Test func oneFrameIsJustThatFrame() throws {
        let (s, steps) = stitch([0])
        #expect(steps == [.first])
        #expect(rows(of: try #require(s.result())) == frame(0))
    }

    @Test func scrollingDownAddsWhatComesIntoView() throws {
        let (s, steps) = stitch([0, 30, 75, 140, 200])
        #expect(steps == [.first, .added(rows: 30), .added(rows: 45), .added(rows: 65), .added(rows: 60)])
        let out = try #require(s.result())
        #expect(out.height == 320)
        #expect(rows(of: out) == expected(200))
    }

    @Test func aFixedHeaderAndFooterAppearOnce() throws {
        let (s, steps) = stitch([0, 20, 55, 90, 160], header: 14, footer: 9)
        #expect(steps.allSatisfy { if case .noMatch = $0 { false } else { true } })
        #expect(rows(of: try #require(s.result())) == expected(160, header: 14, footer: 9))
    }

    @Test func standingStillAndScrollingBackAreIgnored() throws {
        let (s, steps) = stitch([0, 40, 40, 10, 60, 100], header: 10)
        #expect(steps[2] == .unchanged)
        #expect(steps[3] == .backwards)
        #expect(steps[4] == .added(rows: 20), "matched against the frame at 40, not 10")
        #expect(rows(of: try #require(s.result())) == expected(100, header: 10))
    }

    @Test func aFrameThatMovedTooFarIsSkippedUntilOneOverlapsAgain() throws {
        // 120-row frames: from 0 to 200 nothing overlaps.
        let (s, steps) = stitch([0, 200, 90, 150])
        #expect(steps[1] == .noMatch)
        #expect(steps[2] == .added(rows: 90))
        #expect(rows(of: try #require(s.result())) == expected(150))
    }

    @Test func itStopsAtTheMaximumHeight() {
        let s = ScrollStitcher(maxHeight: 200)
        s.add(image(frame(0)))
        #expect(s.add(image(frame(60))) == .added(rows: 60))
        #expect(s.add(image(frame(100))) == .full)
        #expect(s.height == 180)
    }

    @Test func theScrollBarEdgeIsLeftOutOfTheMatch() throws {
        // A "scroll bar" in the last 4 columns that moves with every frame.
        func withBar(_ rows: [Row], at y: Int) -> [Row] {
            rows.enumerated().map { i, r in
                var r = r
                let on = abs(i - y) < 10
                for x in (width - 4)..<width { r[x * 4] = on ? 90 : 240; r[x * 4 + 1] = 90; r[x * 4 + 2] = 90 }
                return r
            }
        }
        let s = ScrollStitcher(ignoreRight: 4)
        #expect(s.add(image(withBar(frame(0), at: 10))) == .first)
        #expect(s.add(image(withBar(frame(50), at: 40))) == .added(rows: 50))
        #expect(s.add(image(withBar(frame(90), at: 70))) == .added(rows: 40))
    }
}
