import AppKit
import Foundation
import Testing
@testable import GrabbitCore

/// Recent styles for the Text tool.
@MainActor
@Suite("Text styles")
struct TextStyleTests {

    private func text(_ content: String = "Hi", font: String = "Helvetica", size: CGFloat = 24,
                      color: NSColor = .black) -> TextAnnotation {
        TextAnnotation(position: CGPoint(x: 0.2, y: 0.5), content: content, fontName: font,
                       fontSize: size, fontColor: color, outlineColor: .white, outlineWeight: 0)
    }

    @Test func recentTextStylesPutTheNewestFirst() {
        let key = "test.textStyles.\(UUID().uuidString)"
        defer { UserDefaults.standard.removeObject(forKey: key) }
        let lib = StyleLibrary<TextStyle>(key: key)
        let a = TextStyle(text(font: "Georgia", size: 30, color: .systemRed))
        let b = TextStyle(text(font: "Menlo-Bold", size: 14))
        lib.record(a); lib.record(b); lib.record(a)
        #expect(lib.entries.map(\.style) == [a, b])
        #expect(StyleLibrary<TextStyle>(key: key).entries.map(\.style) == [a, b])
    }

    @Test func theOutlineColourOnlyCountsWhenThereIsAnOutline() {
        var plain = text(); plain.outlineColor = .red
        var other = text(); other.outlineColor = .blue
        #expect(TextStyle(plain) == TextStyle(other), "no outline: the same look")
        plain.outlineWeight = 2; other.outlineWeight = 2
        #expect(TextStyle(plain) != TextStyle(other))
    }

    @Test func applyingAStyleRestylesTheChosenTextsAndNewOnes() {
        let doc = makeDocument()
        let a = text("one"), b = text("two")
        action(doc) { doc.addTextAnnotation(a); doc.addTextAnnotation(b) }
        let style = TextStyle(fontName: "Georgia-Bold", fontSize: 40, fontColor: .systemBlue,
                              outlineColor: .white, outlineWeight: 3)
        action(doc) { doc.applyTextStyle(style, to: [a.id]) }

        let styled = doc.textAnnotations.first { $0.id == a.id }!
        #expect(TextStyle(styled) == style)
        #expect(styled.content == "one", "the words stay")
        #expect(TextStyle(doc.textAnnotations.first { $0.id == b.id }!) == TextStyle(b), "not chosen")
        #expect(doc.textFontName == "Georgia-Bold" && doc.textFontSize == 40 && doc.textOutlineWeight == 3,
                "new text gets the style")
        #expect(doc.undoManager?.undoActionName == "Text Style")

        doc.undoManager?.undo()
        #expect(TextStyle(doc.textAnnotations.first { $0.id == a.id }!) == TextStyle(a))
    }
}
