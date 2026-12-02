import AppKit
import Testing
@testable import GrabbitCore

/// What a save writes, and when an image counts as changed. Autosave relies
/// on every change being noticed, and on the base PNG being rewritten only
/// when its pixels really changed.
@MainActor
@Suite("Saving")
struct SavingTests {

    @Test func aNewCaptureNeedsSaving() {
        let doc = GrabbitDocument(image: nsImage(solidImage(width: 10, height: 10)))
        #expect(doc.isDirty)
        #expect(doc.takeSaveSnapshot() != nil)
    }

    @Test func savingMarksTheDocumentSavedUntilTheNextChange() {
        let doc = makeDocument()
        #expect(!doc.isDirty)
        #expect(doc.takeSaveSnapshot() == nil, "nothing to write when nothing changed")

        action(doc) { doc.addArrow(arrow()) }
        #expect(doc.isDirty)
        let snapshot = doc.takeSaveSnapshot()
        #expect(snapshot?.annotations.arrows.count == 1)
        #expect(!doc.isDirty)
        #expect(doc.takeSaveSnapshot() == nil)
    }

    @Test func everyChangeAsksForAnAutosave() {
        let doc = makeDocument()
        var calls = 0
        doc.onEdited = { calls += 1 }

        action(doc) { doc.addArrow(arrow()) }
        #expect(calls == 1)
        _ = doc.takeSaveSnapshot()
        #expect(calls == 1, "a save is not an edit")
        doc.updateChangeCount(.changeDone)   // e.g. a border change
        #expect(calls == 2)
    }

    @Test func undoAfterASaveStillNeedsSaving() {
        // The disk holds the state with the arrow; undoing it is a change.
        let doc = makeDocument()
        action(doc) { doc.addArrow(arrow()) }
        _ = doc.takeSaveSnapshot()

        doc.undoManager?.undo()
        #expect(doc.arrows.isEmpty)
        #expect(doc.isDirty)
        #expect(doc.takeSaveSnapshot()?.annotations.arrows.isEmpty == true)
    }

    @Test func annotationsAloneDontRewriteTheBaseImage() {
        let doc = makeDocument()
        action(doc) { doc.addArrow(arrow()) }
        #expect(doc.takeSaveSnapshot()?.newBaseImage == nil)
    }

    @Test func aCropRewritesTheBaseImageOnce() throws {
        let doc = makeDocument(width: 200, height: 100)
        action(doc) { doc.setCanvas(baseRect: CGRect(x: 0, y: 0, width: 50, height: 40), actionName: "Crop") }

        let base = try #require(doc.takeSaveSnapshot()?.newBaseImage)
        #expect(base.width == 50 && base.height == 40)

        action(doc) { doc.addArrow(arrow()) }
        #expect(doc.takeSaveSnapshot()?.newBaseImage == nil, "already written")
    }

    @Test func undoingACropRewritesTheOriginal() throws {
        let doc = makeDocument(width: 200, height: 100)
        action(doc) { doc.setCanvas(baseRect: CGRect(x: 0, y: 0, width: 50, height: 40), actionName: "Crop") }
        _ = doc.takeSaveSnapshot()

        doc.undoManager?.undo()
        let base = try #require(doc.takeSaveSnapshot()?.newBaseImage)
        #expect(base.width == 200 && base.height == 100)
    }

    @Test func anEmptyDocumentIsNeverSaved() {
        // An editor with no image must not write anything to the library.
        let doc = GrabbitDocument()
        doc.updateChangeCount(.changeDone)
        #expect(doc.takeSaveSnapshot() == nil)
    }
}
