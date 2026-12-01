import AppKit
import Testing
@testable import GrabbitCore

/// The library folder on disk: images, their sidecars, and safe rewrites.
/// Each test works in its own temporary folder, never the real library.
@MainActor
@Suite("Library on disk", .serialized)
struct LibraryTests {
    let lib = LibraryManager.shared

    /// Runs `body` with the library pointed at a fresh temporary folder.
    func withTemporaryLibrary(_ body: (URL) throws -> Void) rethrows {
        let dir = makeTempDirectory()
        let saved = UserDefaults.standard.string(forKey: Prefs.libraryPath)
        lib.libraryPath = dir.path
        defer {
            if let saved { lib.libraryPath = saved }
            else { UserDefaults.standard.removeObject(forKey: Prefs.libraryPath) }
            try? FileManager.default.removeItem(at: dir)
        }
        precondition(lib.libraryURL.standardizedFileURL == dir.standardizedFileURL)
        try body(dir)
    }

    @Test func sidecarsRoundTrip() throws {
        try withTemporaryLibrary { dir in
            let image = dir.appendingPathComponent("shot.png")
            let doc = makeDocument()
            action(doc) { doc.addArrow(arrow()) }
            let data = doc.encodeAnnotations()
            lib.updateSidecar(for: image, data: data)

            #expect(lib.sidecarURL(for: image).lastPathComponent == "shot.grabbit")
            let back = try #require(lib.loadSidecar(for: image))
            #expect(back.arrows.count == 1)
        }
    }

    @Test func aMissingOrDamagedSidecarIsIgnored() throws {
        try withTemporaryLibrary { dir in
            let image = dir.appendingPathComponent("shot.png")
            #expect(lib.loadSidecar(for: image) == nil)
            try Data("{ not json".utf8).write(to: lib.sidecarURL(for: image))
            #expect(lib.loadSidecar(for: image) == nil)
        }
    }

    @Test func rewritingAnImageReplacesItCompletely() throws {
        try withTemporaryLibrary { dir in
            let url = try #require(lib.saveCaptureCG(solidImage(width: 40, height: 30, RGBA(255, 0, 0))))
            let created = try url.resourceValues(forKeys: [.creationDateKey]).creationDate

            #expect(lib.overwriteImage(solidImage(width: 20, height: 10, RGBA(0, 0, 255)), at: url))

            let back = try #require(NSImage(contentsOf: url)?.cgImage(forProposedRect: nil, context: nil, hints: nil))
            #expect(back.width == 20 && back.height == 10)
            #expect(pixel(back, x: 5, y: 5) == RGBA(0, 0, 255))
            // The library is sorted by creation date, so a rewrite mustn't move it.
            #expect(try url.resourceValues(forKeys: [.creationDateKey]).creationDate == created)
            // No temporary file left behind.
            let names = try FileManager.default.contentsOfDirectory(atPath: dir.path)
            #expect(names == [url.lastPathComponent])
        }
    }

    @Test func theLibraryListsImagesOnly() throws {
        try withTemporaryLibrary { dir in
            let url = try #require(lib.saveCaptureCG(solidImage(width: 10, height: 10)))
            lib.updateSidecar(for: url, data: makeDocument().encodeAnnotations())
            try Data().write(to: dir.appendingPathComponent(".\(url.lastPathComponent).saving"))
            try Data().write(to: dir.appendingPathComponent("notes.txt"))

            let entries = lib.loadEntries()
            #expect(entries.map(\.libraryURL.lastPathComponent) == [url.lastPathComponent])
        }
    }

    @Test func theNewestImageComesFirst() throws {
        try withTemporaryLibrary { dir in
            // Named so that alphabetical order is the wrong answer.
            let older = dir.appendingPathComponent("b.png"), newer = dir.appendingPathComponent("a.png")
            for (url, age) in [(older, -3600.0), (newer, 0.0)] {
                #expect(lib.overwriteImage(solidImage(width: 4, height: 4), at: url))
                try FileManager.default.setAttributes([.creationDate: Date(timeIntervalSinceNow: age)],
                                                      ofItemAtPath: url.path)
            }
            #expect(lib.loadEntries().map(\.libraryURL.lastPathComponent) == ["a.png", "b.png"])
        }
    }
}
