import AppKit
import Testing
@testable import GrabbitCore

/// The .grabbit sidecar: everything on an image survives a save and reload,
/// and sidecars written by older versions still open.
@MainActor
@Suite("Sidecar file format")
struct FileFormatTests {

    /// Encodes to JSON and back, as a save then a relaunch would.
    func reloaded(_ doc: GrabbitDocument) throws -> GrabbitDocument {
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        let json = try encoder.encode(doc.encodeAnnotations())
        let data = try decoder.decode(GrabbitDocumentData.self, from: json)
        let fresh = makeDocument()
        fresh.applyAnnotations(data)
        return fresh
    }

    @Test func everyKindOfAnnotationRoundTrips() throws {
        let doc = makeDocument()
        action(doc) {
            doc.addArrow(arrow(from: CGPoint(x: 0.1, y: 0.2), to: CGPoint(x: 0.3, y: 0.4)))
            doc.addTextAnnotation(TextAnnotation(position: CGPoint(x: 0.5, y: 0.5), content: "Hello ✓",
                                                 fontName: "Helvetica", fontSize: 18, fontColor: .white,
                                                 outlineColor: .black, outlineWeight: 2))
            doc.addShape(Shape(rect: CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.3), shapeType: .roundedRectangle,
                               borderWeight: 4, borderColor: .blue, fillColor: .clear, cornerRadius: 14))
            doc.addBlurRegion(BlurRegion(rect: CGRect(x: 0.6, y: 0.6, width: 0.1, height: 0.1),
                                         intensity: 40, style: .pixelate))
            doc.addHighlight(Highlight(rect: CGRect(x: 0, y: 0, width: 0.5, height: 0.05), color: .yellow, opacity: 0.4))
            doc.addSpotlight(Spotlight(rect: CGRect(x: 0.2, y: 0.2, width: 0.3, height: 0.3),
                                       overlayColor: .black, overlayOpacity: 0.5, shapeType: .circle))
            doc.addStepBadge(StepBadge(center: CGPoint(x: 0.9, y: 0.1), number: 3, diameter: 40,
                                       fillColor: .systemBlue, textColor: .white))
            doc.addBalloon(Balloon(rect: CGRect(x: 0.4, y: 0.4, width: 0.3, height: 0.2), shapeType: .rectangle,
                                   tails: [CGPoint(x: 0.2, y: 0.1)], text: "Look", fontName: "Helvetica",
                                   fontSize: 16, textColor: .black, borderWeight: 2, borderColor: .black,
                                   fillColor: .white, opacity: 1))
            doc.addImageLayer(ImageLayer(rect: CGRect(x: 0.05, y: 0.05, width: 0.25, height: 0.25),
                                         image: Quadrants.image(width: 8, height: 6)))
        }
        let back = try reloaded(doc)

        #expect(back.arrows.map(\.start) == doc.arrows.map(\.start))
        #expect(back.arrows.map(\.end) == doc.arrows.map(\.end))
        #expect(back.textAnnotations.map(\.content) == ["Hello ✓"])
        #expect(back.shapes.first?.cornerRadius == 14)
        #expect(back.shapes.first?.shapeType == .roundedRectangle)
        #expect(back.blurRegions.first?.style == .pixelate)
        #expect(back.highlights.first?.rect == doc.highlights.first?.rect)
        #expect(back.spotlights.first?.shapeType == .circle)
        #expect(back.stepBadges.first?.number == 3)
        #expect(back.balloons.first?.tails == [CGPoint(x: 0.2, y: 0.1)])
        #expect(back.balloons.first?.text == "Look")
        // z-order survives, so stacking doesn't change on reload.
        let ids = Set(doc.allZOrderPairs().map(\.z))
        #expect(Set(back.allZOrderPairs().map(\.z)) == ids)
    }

    @Test func imageLayerPixelsRoundTrip() throws {
        let doc = makeDocument()
        action(doc) {
            doc.addImageLayer(ImageLayer(rect: CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.2),
                                         image: Quadrants.image(width: 8, height: 6)))
        }
        let layer = try #require(try reloaded(doc).imageLayers.first)
        #expect(layer.image.width == 8 && layer.image.height == 6)
        #expect(pixel(layer.image, x: 0, y: 0) == Quadrants.topLeft)
        #expect(pixel(layer.image, x: 7, y: 5) == Quadrants.bottomRight)
    }

    @Test func borderAndShadowRoundTrip() throws {
        let doc = makeDocument()
        doc.borderEnabled = true; doc.borderWeight = 7
        doc.shadowEnabled = true; doc.shadowBlur = 12; doc.shadowOpacity = 0.3
        let back = try reloaded(doc)
        #expect(back.borderEnabled && back.borderWeight == 7)
        #expect(back.shadowEnabled && back.shadowBlur == 12)
        #expect(abs(back.shadowOpacity - 0.3) < 0.0001)
    }

    @Test func sidecarsFromBeforeLayersAndBalloonsStillOpen() throws {
        // Written by versions before image layers and balloons existed.
        let doc = makeDocument()
        action(doc) { doc.addArrow(arrow()) }
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        var json = try #require(try JSONSerialization.jsonObject(
            with: encoder.encode(doc.encodeAnnotations())) as? [String: Any])
        json.removeValue(forKey: "imageLayers")
        json.removeValue(forKey: "balloons")

        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        let data = try decoder.decode(GrabbitDocumentData.self,
                                      from: JSONSerialization.data(withJSONObject: json))
        let back = makeDocument()
        back.applyAnnotations(data)
        #expect(back.arrows.count == 1)
        #expect(back.imageLayers.isEmpty && back.balloons.isEmpty)
    }

    @Test func loadingASidecarLeavesTheDocumentSaved() throws {
        // Opening an image must not schedule a pointless save.
        let doc = makeDocument()
        action(doc) { doc.addArrow(arrow()) }
        #expect(!(try reloaded(doc)).isDirty)
    }
}
