import AppKit

// MARK: - Library management extension for EditorWindowController
//
// Handles the thumbnail strip, multi-document switching, and library persistence.
// Sync-to-document helpers (rewireOverlayState, syncSidebarToDocument, etc.) live
// in EditorWindowController.swift to keep access to private ivars.

extension EditorWindowController {

    // MARK: - Bootstrap

    /// Populates the strip from existing library images. For each PNG that has a
    /// .grabbit sidecar, annotations are restored and the thumbnail reflects them.
    /// loadEntries returns newest→oldest so appending produces newest-on-left order.
    func loadExistingLibraryItems(excluding excluded: Set<URL> = []) {
        let entries = LibraryManager.shared.loadEntries(excluding: excluded)
        for entry in entries {
            guard let img = NSImage(contentsOf: entry.libraryURL) else { continue }
            let doc = GrabbitDocument(image: img)

            // Restore annotations from sidecar if one exists.
            if let data = LibraryManager.shared.loadSidecar(for: entry.libraryURL) {
                doc.applyAnnotations(data)
            }

            // Use a rendered composite for the thumbnail when annotations are present.
            var updatedEntry = entry
            let hasAnnotations = doc.arrows.count + doc.textAnnotations.count +
                doc.shapes.count + doc.blurRegions.count + doc.highlights.count +
                doc.spotlights.count + doc.stepBadges.count + doc.balloons.count > 0
            if hasAnnotations {
                let rendered = doc.rendered()
                updatedEntry.thumbnailImage = LibraryManager.shared.makeThumbnail(rendered)
            }

            addEntryToStrip(document: doc, entry: updatedEntry, prepend: false)
        }
    }

    /// Adds a new capture (already saved to disk) to the left of the strip and
    /// switches to it, zoomed to fit (it's a new image, so the zoom you had on
    /// the previous one means nothing here).
    func addLibraryEntry(document: GrabbitDocument,
                         libraryURL: URL?,
                         capturedAt: Date = Date()) {
        let thumb = LibraryManager.shared.makeThumbnail(document.currentImage)
        let url   = libraryURL
                 ?? LibraryManager.shared.libraryURL
                       .appendingPathComponent(UUID().uuidString + ".png")
        let entry = LibraryEntry(id: UUID(), libraryURL: url,
                                 capturedAt: capturedAt, thumbnailImage: thumb)

        // Bump the current index since we're prepending at position 0.
        if currentLibraryIndex >= 0 { currentLibraryIndex += 1 }

        addEntryToStrip(document: document, entry: entry, prepend: true)
        switchToEntry(at: 0, fit: true)
        scrollThumbStripToStart()
    }

    // MARK: - Switching

    /// Shows the library image at `index`. Keeps the current zoom level unless
    /// `fit` is set (or nothing was showing), in which case it zooms to fit.
    func switchToEntry(at index: Int, fit: Bool = false) {
        guard index >= 0, index < libraryDocuments.count else { return }

        // Save magnification before stashing so we can restore it after the switch.
        let savedMagnification: CGFloat? = currentLibraryIndex >= 0 && !fit
            ? zoomScroll.magnification : nil

        if currentLibraryIndex >= 0, currentLibraryIndex != index {
            stashCurrentEntry()
        }

        let incoming = libraryDocuments[index]

        // Nil callbacks on the outgoing document.
        if currentLibraryIndex >= 0,
           currentLibraryIndex < libraryDocuments.count,
           libraryDocuments[currentLibraryIndex] !== incoming {
            let outgoing = libraryDocuments[currentLibraryIndex]
            outgoing.onAnnotationsChanged = nil
            outgoing.onImageChanged       = nil
            outgoing.onEdited             = nil
        }

        // Wire callbacks on the incoming document.
        incoming.onEdited = { [weak self, weak incoming] in
            if let self, let incoming { self.scheduleAutosave(incoming) }
        }
        incoming.onAnnotationsChanged = { [weak self] in
            self?.annotationOverlay.needsDisplay = true
        }
        incoming.onImageChanged = { [weak self] in
            guard let self else { return }
            self.captureView.image = self.grabbitDocument.currentImage
            self.refreshBaseImage()
            self.refreshShadow()
            self.annotationOverlay.needsDisplay = true
            if self.grabbitDocument.hasImage { self.applyActiveState() }
        }

        currentLibraryIndex        = index
        grabbitDocument            = incoming
        annotationOverlay.document = incoming

        // Cleanly exit any active tool.
        if !cropOverlay.isHidden { deactivateCropToolForSwitch() }
        annotationOverlay.finalizeEditing()
        syncToolbarStateForSwitch()

        // Sync overlay draw state and sidebar controls to the new document.
        rewireOverlayState(from: incoming)
        syncSidebarToDocument(incoming)

        updateThumbSelection(selectedIndex: index)

        refreshBaseImage()
        refreshShadow()
        if incoming.hasImage { applyActiveState() } else { applyEmptyState() }

        // Keep the zoom level when switching between existing entries; otherwise fit.
        hasAppliedInitialZoom = false
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if let zoom = savedMagnification, zoom > 0.01 {
                self.zoomScroll.magnification = zoom
                self.hasAppliedInitialZoom = true
                self.updateZoomLabel()
            } else {
                self.applyFitZoom()
            }
        }
    }

    // MARK: - Saving (automatic)
    //
    // Library images save themselves; there's no "unsaved changes" state for
    // the user to manage. An image is written a moment after the last edit
    // (`scheduleAutosave`), when you switch away from it, on ⌘S, and on close
    // or quit (`saveAllEntries`). A save writes the annotation sidecar
    // (.grabbit JSON), plus the base PNG only when the image itself changed
    // (crop, resize), through LibraryManager's serial queue so saves of the
    // same image land in order.

    /// How long editing has to pause before an autosave.
    private static let autosaveDelay: TimeInterval = 1.0

    /// Called on every edit: saves the image once editing pauses. Doesn't
    /// finish text that's still being typed; it's saved once committed.
    func scheduleAutosave(_ doc: GrabbitDocument) {
        autosaveWork?.cancel()
        let work = DispatchWorkItem { [weak self, weak doc] in
            guard let self, let doc,
                  let index = self.libraryDocuments.firstIndex(where: { $0 === doc }) else { return }
            self.persistEntry(at: index, thumbnail: true)
        }
        autosaveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.autosaveDelay, execute: work)
    }

    /// Saves the current image now (switching away, ⌘S), finishing any text
    /// being typed first.
    func stashCurrentEntry() {
        guard currentLibraryIndex >= 0 else { return }
        annotationOverlay.finalizeEditing()
        autosaveWork?.cancel()
        persistEntry(at: currentLibraryIndex, thumbnail: true)
    }

    /// Saves every image with changes and waits until they're on disk.
    /// Used on close and quit.
    func saveAllEntries() {
        annotationOverlay.finalizeEditing()
        autosaveWork?.cancel()
        for i in libraryDocuments.indices { persistEntry(at: i, thumbnail: false) }
        LibraryManager.shared.io.sync {}   // drain the queue
    }

    /// Writes entry `index` if it has changes since its last save. The
    /// snapshot is taken here on the main thread; the disk work runs on the
    /// library queue. With `thumbnail`, it also refreshes the strip thumbnail.
    func persistEntry(at index: Int, thumbnail: Bool) {
        guard index >= 0, index < libraryDocuments.count, index < libraryEntries.count else { return }
        let doc = libraryDocuments[index]
        guard let snapshot = doc.takeSaveSnapshot() else { return }
        let url = libraryEntries[index].libraryURL

        // CGImage is immutable and thread-safe; NSImage is not, so extract it here.
        var renderedCG: CGImage?, renderedSize = NSSize.zero
        if thumbnail {
            let rendered = doc.rendered(displayWidth: captureView.bounds.width)
            renderedCG = rendered.cgImage(forProposedRect: nil, context: nil, hints: nil)
            renderedSize = rendered.size
        }

        LibraryManager.shared.io.async { [weak self] in
            if let base = snapshot.newBaseImage { LibraryManager.shared.overwriteImage(base, at: url) }
            LibraryManager.shared.updateSidecar(for: url, data: snapshot.annotations)
            guard let thumb = renderedCG.map({
                LibraryManager.shared.makeThumbnailCG($0, originalSize: renderedSize)
            }) else { return }
            DispatchQueue.main.async { [weak self] in
                // Look the entry up again: the strip may have changed meanwhile.
                guard let self,
                      let i = self.libraryEntries.firstIndex(where: { $0.libraryURL == url }),
                      i < self.thumbCells.count else { return }
                self.libraryEntries[i].thumbnailImage = thumb
                self.thumbCells[i].thumbnail = thumb
            }
        }
    }

    // MARK: - Strip helpers

    func addEntryToStrip(document: GrabbitDocument, entry: LibraryEntry, prepend: Bool) {
        let footerH = thumbStripHeightConstraint?.constant ?? 110
        let cell = LibraryThumbCell(index: 0, entry: entry, footerHeight: footerH)

        // Dynamic index lookup so prepend / reordering never breaks selection.
        cell.onSelect = { [weak self, weak cell] in
            guard let self, let cell,
                  let idx = self.thumbCells.firstIndex(where: { $0 === cell }) else { return }
            self.switchToEntry(at: idx)
        }
        cell.onCmdSelect = { [weak self, weak cell] in
            guard let self, let cell,
                  let idx = self.thumbCells.firstIndex(where: { $0 === cell }) else { return }
            self.toggleSelection(at: idx)
        }
        cell.onDuplicate = { [weak self, weak cell] in
            guard let self, let cell,
                  let idx = self.thumbCells.firstIndex(where: { $0 === cell }) else { return }
            self.duplicateEntry(at: idx)
        }
        cell.onDelete = { [weak self, weak cell] in
            guard let self, let cell,
                  let idx = self.thumbCells.firstIndex(where: { $0 === cell }) else { return }
            self.deleteEntry(at: idx)
        }
        cell.onRevealInFinder = { [weak self, weak cell] in
            guard let self, let cell,
                  let idx = self.thumbCells.firstIndex(where: { $0 === cell }) else { return }
            NSWorkspace.shared.activateFileViewerSelecting([self.libraryEntries[idx].libraryURL])
        }
        cell.onDeleteSelected = { [weak self] in
            self?.deleteSelectedEntries()
        }
        cell.multiSelectionCountIfActive = { [weak self, weak cell] in
            guard let self, let cell,
                  let idx = self.thumbCells.firstIndex(where: { $0 === cell }) else { return nil }
            guard self.selectedIndices.count > 1,
                  self.selectedIndices.contains(idx) else { return nil }
            return self.selectedIndices.count
        }

        if prepend {
            libraryDocuments.insert(document, at: 0)
            libraryEntries.insert(entry, at: 0)
            thumbCells.insert(cell, at: 0)
            thumbStack.insertArrangedSubview(cell, at: 0)
        } else {
            libraryDocuments.append(document)
            libraryEntries.append(entry)
            thumbCells.append(cell)
            thumbStack.addArrangedSubview(cell)
        }
    }

    func updateThumbSelection(selectedIndex: Int) {
        selectedIndices = [selectedIndex]
        refreshThumbSelectionHighlights()
    }

    /// Syncs each cell's `isSelected` visual to `selectedIndices`.
    func refreshThumbSelectionHighlights() {
        for (i, cell) in thumbCells.enumerated() {
            cell.isSelected = selectedIndices.contains(i)
        }
    }

    /// Cmd-click handler: toggles membership of `index` in the multi-select set.
    /// - Single → single (different): switches to the new entry.
    /// - Single → multi (size ≥ 2): shows the "N selected" message.
    /// - Multi → single: switches the editor to the remaining entry.
    /// - Empty result: no-op so the user always sees something selected.
    func toggleSelection(at index: Int) {
        guard index >= 0, index < libraryDocuments.count else { return }

        // Seed multi-select from the current single selection if needed.
        if selectedIndices.isEmpty, currentLibraryIndex >= 0 {
            selectedIndices = [currentLibraryIndex]
        }

        var next = selectedIndices
        if next.contains(index) { next.remove(index) } else { next.insert(index) }

        if next.isEmpty { return }   // never let cmd-click drop to zero

        selectedIndices = next

        if next.count == 1, let only = next.first {
            // Back to a single selection — restore full editor.
            if currentLibraryIndex != only {
                switchToEntry(at: only)
            } else {
                refreshThumbSelectionHighlights()
                if grabbitDocument.hasImage {
                    refreshBaseImage()
                    refreshShadow()
                    applyActiveState()
                }
            }
        } else {
            // Multiple selected — show the message and disable editing.
            annotationOverlay.finalizeEditing()
            applyMultiSelectState(count: next.count)
            refreshThumbSelectionHighlights()
        }
    }

    func scrollThumbStripToStart() {
        DispatchQueue.main.async { [weak self] in
            guard let self, let first = self.thumbCells.first else { return }
            let frame = first.convert(first.bounds, to: self.thumbScroll.contentView)
            self.thumbScroll.contentView.scrollToVisible(frame)
        }
    }

    func scrollThumbStripToEnd() {
        DispatchQueue.main.async { [weak self] in
            guard let self, let last = self.thumbCells.last else { return }
            let frame = last.convert(last.bounds, to: self.thumbScroll.contentView)
            self.thumbScroll.contentView.scrollToVisible(frame)
        }
    }

    // MARK: - Context menu actions

    func duplicateEntry(at index: Int) {
        guard index >= 0,
              index < libraryDocuments.count,
              index < libraryEntries.count else { return }

        if index == currentLibraryIndex { annotationOverlay.finalizeEditing() }

        let doc     = libraryDocuments[index]
        let docData = doc.encodeAnnotations(capturedAt: Date())

        // CGImage is immutable and thread-safe. Wrapping it in a new NSImage gives the
        // background thread its own object that doesn't share state with the displayed image.
        let src = doc.currentImage
        guard let cgImg = src.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        let baseImage = NSImage(cgImage: cgImg, size: src.size)

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let newURL = LibraryManager.shared.saveCapture(baseImage) else { return }
            LibraryManager.shared.updateSidecar(for: newURL, data: docData)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                let newDoc = GrabbitDocument(image: baseImage)
                newDoc.applyAnnotations(docData)
                self.addLibraryEntry(document: newDoc, libraryURL: newURL, capturedAt: Date())
            }
        }
    }

    /// Bulk delete: removes every entry in `selectedIndices` after a single
    /// confirmation. Iterates highest-index-first so each removal doesn't shift
    /// the remaining slots.
    func deleteSelectedEntries() {
        let indices = selectedIndices.sorted(by: >)
        guard indices.count > 1 else {
            if let only = indices.first { deleteEntry(at: only) }
            return
        }

        let alert = NSAlert()
        alert.messageText = "Delete \(indices.count) images?"
        alert.informativeText = "These images and their annotations will be removed from the library and deleted from disk."
        alert.addButton(withTitle: "Delete")
        alert.addButton(withTitle: "Cancel")
        alert.alertStyle = .warning
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        let urlsToRemove = indices.compactMap { idx -> URL? in
            guard idx >= 0, idx < libraryEntries.count else { return nil }
            return libraryEntries[idx].libraryURL
        }

        LibraryManager.shared.io.async {   // after any save still in flight
            for url in urlsToRemove {
                try? FileManager.default.removeItem(at: url)
                let sidecar = LibraryManager.shared.sidecarURL(for: url)
                try? FileManager.default.removeItem(at: sidecar)
            }
        }

        let activeWasDeleted = selectedIndices.contains(currentLibraryIndex)
        let pivot = indices.last ?? 0   // smallest deleted index — used to pick a fallback

        for idx in indices {
            guard idx >= 0, idx < thumbCells.count else { continue }
            let cell = thumbCells[idx]
            thumbStack.removeArrangedSubview(cell)
            cell.removeFromSuperview()
            libraryDocuments.remove(at: idx)
            libraryEntries.remove(at: idx)
            thumbCells.remove(at: idx)
        }

        selectedIndices.removeAll()

        if libraryDocuments.isEmpty {
            currentLibraryIndex = -1
            applyEmptyState()
            return
        }

        if activeWasDeleted {
            currentLibraryIndex = -1
            switchToEntry(at: min(pivot, libraryDocuments.count - 1))
        } else {
            // Active entry survived — shift its index down by the number of
            // deleted slots that preceded it.
            let removedBefore = indices.filter { $0 < currentLibraryIndex }.count
            currentLibraryIndex -= removedBefore
            updateThumbSelection(selectedIndex: currentLibraryIndex)
            if grabbitDocument.hasImage {
                refreshBaseImage()
                refreshShadow()
                applyActiveState()
            }
        }
    }

    func deleteEntry(at index: Int) {
        guard index >= 0,
              index < libraryDocuments.count,
              index < libraryEntries.count,
              index < thumbCells.count else { return }

        let alert = NSAlert()
        alert.messageText = "Delete this image?"
        alert.informativeText = "The image and its annotations will be removed from the library and deleted from disk."
        alert.addButton(withTitle: "Delete")
        alert.addButton(withTitle: "Cancel")
        alert.alertStyle = .warning
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        let entry = libraryEntries[index]
        let cell  = thumbCells[index]

        LibraryManager.shared.io.async {   // after any save still in flight
            try? FileManager.default.removeItem(at: entry.libraryURL)
            // Also remove the annotation sidecar if one exists.
            let sidecarURL = LibraryManager.shared.sidecarURL(for: entry.libraryURL)
            try? FileManager.default.removeItem(at: sidecarURL)
        }

        thumbStack.removeArrangedSubview(cell)
        cell.removeFromSuperview()

        libraryDocuments.remove(at: index)
        libraryEntries.remove(at: index)
        thumbCells.remove(at: index)

        // Remap multi-select indices around the removed slot.
        selectedIndices = Set(selectedIndices.compactMap { i in
            if i == index { return nil }
            return i > index ? i - 1 : i
        })

        if libraryDocuments.isEmpty {
            currentLibraryIndex = -1
            selectedIndices.removeAll()
            applyEmptyState()
        } else if index == currentLibraryIndex {
            // Deleted the active entry; switch to the nearest remaining one.
            currentLibraryIndex = -1
            switchToEntry(at: min(index, libraryDocuments.count - 1))
        } else if index < currentLibraryIndex {
            currentLibraryIndex -= 1
            refreshThumbSelectionHighlights()
        } else {
            refreshThumbSelectionHighlights()
        }
    }
}
