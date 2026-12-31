import AppKit
import UniformTypeIdentifiers

/// Target object for NSMenuItem actions. Must be retained for the menu's lifetime,
/// so we keep a strong reference on the ShelfMenu container.
@MainActor
final class ShelfItemActions: NSObject {
    let item: ShelfItem
    let selectedItems: [ShelfItem]   // includes `item` when present in selection;
                                     // [item] for non-selection right-clicks
    let shelfID: UUID
    weak var manager: ShelfManager?
    weak var conversionService: ConversionService?
    weak var ocrService: OCRService?

    init(
        item: ShelfItem,
        selectedItems: [ShelfItem],
        shelfID: UUID,
        manager: ShelfManager?,
        conversionService: ConversionService?,
        ocrService: OCRService?
    ) {
        self.item = item
        self.selectedItems = selectedItems
        self.shelfID = shelfID
        self.manager = manager
        self.conversionService = conversionService
        self.ocrService = ocrService
    }

    private var selectedURLs: [URL] {
        selectedItems.compactMap(\.fileURL).filter {
            FileManager.default.fileExists(atPath: $0.path)
        }
    }

    @objc func openWith(_ sender: NSMenuItem) {
        guard let appURL = sender.representedObject as? URL else { return }
        let urls = selectedURLs
        guard !urls.isEmpty else { return }
        let config = NSWorkspace.OpenConfiguration()
        NSWorkspace.shared.open(urls, withApplicationAt: appURL, configuration: config)
    }

    @objc func open() {
        let urls = selectedURLs
        guard !urls.isEmpty else { return }
        for url in urls {
            NSWorkspace.shared.open(url)
        }
    }

    @objc func showInFinder() {
        let urls = selectedURLs
        guard !urls.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }

    @objc func quickLook() {
        guard let manager else { return }
        if selectedItems.count > 1 {
            let urls = Array(selectedURLs.reversed())
            QuickLookController.shared.show(urls: urls, startingAt: 0)
            return
        }
        // Match the expanded view's newest-first display order.
        let urls = Array(manager.items(of: shelfID).reversed().compactMap(\.fileURL))
        let start = item.fileURL.flatMap { urls.firstIndex(of: $0) } ?? 0
        QuickLookController.shared.show(urls: urls, startingAt: start)
    }

    @objc func copyToPasteboard() {
        let objects = selectedItems.compactMap(\.pasteboardWriter)
        guard !objects.isEmpty else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects(objects)
    }

    @objc func share() {
        ShareCoordinator.shared.share(items: selectedItems)
    }

    @objc func moveToTrash() {
        let fm = FileManager.default
        var urlToItem: [String: ShelfItem] = [:]
        var urlsToRecycle: [URL] = []
        var immediateItems: [ShelfItem] = []

        for candidate in selectedItems {
            if let url = candidate.fileURL, fm.fileExists(atPath: url.path) {
                urlToItem[url.standardizedFileURL.path] = candidate
                urlsToRecycle.append(url)
            } else {
                immediateItems.append(candidate)
            }
        }

        if urlsToRecycle.isEmpty {
            guard !immediateItems.isEmpty else { return }
            manager?.captureTrashUndo(items: immediateItems, trashedURLs: [:], in: shelfID)
            for candidate in immediateItems {
                manager?.removeItem(id: candidate.id, from: shelfID)
            }
            return
        }

        let shelfRef = shelfID
        NSWorkspace.shared.recycle(urlsToRecycle) { [weak self] trashed, error in
            Task { @MainActor in
                guard !trashed.isEmpty else {
                    Self.showFailureAlert(error?.localizedDescription)
                    return
                }
                let trashedItems = trashed.keys.compactMap {
                    urlToItem[$0.standardizedFileURL.path]
                }
                let allRemoved = immediateItems + trashedItems
                self?.manager?.captureTrashUndo(
                    items: allRemoved,
                    trashedURLs: trashed,
                    in: shelfRef
                )
                for removed in allRemoved {
                    self?.manager?.removeItem(id: removed.id, from: shelfRef)
                }
            }
        }
    }

    @objc func rename() {
        guard let manager else { return }
        if selectedItems.count > 1 {
            let renamable = selectedItems.compactMap { candidate -> (UUID, URL)? in
                guard candidate.type != .text,
                      let url = candidate.fileURL,
                      FileManager.default.fileExists(atPath: url.path)
                else { return nil }
                return (candidate.id, url)
            }
            guard !renamable.isEmpty else { return }
            guard let pattern = Self.promptBatchRename() else { return }
            let plan = BatchRenamePlan.make(for: renamable, pattern: pattern)
            let (renamedCount, failures) = manager.renameItems(plan, in: shelfID)
            if !failures.isEmpty {
                let alert = NSAlert()
                alert.messageText = renamedCount > 0
                    ? String(format: L("alert.batch-renamed.title"), renamedCount, failures.count)
                    : L("Batch Rename Failed")
                alert.informativeText = failures
                    .map { "• \($0.name) — \($0.error.localizedDescription)" }
                    .joined(separator: "\n")
                alert.alertStyle = .warning
                alert.addButton(withTitle: L("OK"))
                alert.runModal()
            }
            return
        }

        guard let url = item.fileURL,
              FileManager.default.fileExists(atPath: url.path) else { return }
        let current = url.lastPathComponent
        guard let newName = Self.promptRename(current: current),
              newName != current else { return }
        let newURL = url.deletingLastPathComponent().appendingPathComponent(newName)
        do {
            try manager.renameItem(id: item.id, to: newURL, in: shelfID)
        } catch {
            Self.showRenameError(error)
        }
    }

    @MainActor
    private static func promptBatchRename(defaultPattern: String = "File #") -> String? {
        let alert = NSAlert()
        alert.messageText = L("Batch Rename")
        alert.informativeText = L("alert.batch-rename.body")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        field.stringValue = defaultPattern
        alert.accessoryView = field
        alert.addButton(withTitle: L("Rename"))
        alert.addButton(withTitle: L("Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let trimmed = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed.replacingOccurrences(of: "/", with: ":")
    }

    @MainActor
    private static func promptRename(current: String) -> String? {
        let alert = NSAlert()
        alert.messageText = L("Rename")
        alert.informativeText = L("alert.rename.body")
        alert.alertStyle = .informational
        alert.addButton(withTitle: L("Rename"))
        alert.addButton(withTitle: L("Cancel"))

        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 22))
        field.stringValue = current
        alert.accessoryView = field
        // Pre-select the basename (stem) so typing replaces only the name and
        // keeps the extension — matches Finder's rename behavior. The window
        // must exist for makeFirstResponder, so wait for the next tick.
        DispatchQueue.main.async {
            alert.window.makeFirstResponder(field)
            if let editor = field.currentEditor() {
                let stem = (current as NSString).deletingPathExtension as NSString
                editor.selectedRange = NSRange(location: 0, length: stem.length)
            }
        }

        let response = alert.runModal()
        guard response == .alertFirstButtonReturn else { return nil }
        let trimmed = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        // "/" would move the file to another folder; Finder maps it to ":".
        return trimmed.isEmpty ? nil : trimmed.replacingOccurrences(of: "/", with: ":")
    }

    @MainActor
    private static func showRenameError(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = L("Couldn't rename")
        alert.informativeText = error.localizedDescription
        alert.alertStyle = .warning
        alert.addButton(withTitle: L("OK"))
        alert.runModal()
    }

    @objc func duplicateFile() {
        for url in selectedURLs {
            let ext = url.pathExtension
            let stem = url.deletingPathExtension().lastPathComponent + " copy"
            var candidate = url.deletingLastPathComponent().appendingPathComponent(stem)
            if !ext.isEmpty { candidate.appendPathExtension(ext) }
            var final = candidate
            var i = 2
            while FileManager.default.fileExists(atPath: final.path) {
                let name = stem + " \(i)"
                var u = url.deletingLastPathComponent().appendingPathComponent(name)
                if !ext.isEmpty { u.appendPathExtension(ext) }
                final = u
                i += 1
            }
            try? FileManager.default.copyItem(at: url, to: final)
        }
    }

    @objc func removeFromShelf() {
        for candidate in selectedItems {
            manager?.removeItem(id: candidate.id, from: shelfID)
        }
    }

    // MARK: - Image actions

    @objc func resizeImage() {
        let urls = selectedURLs
        guard !urls.isEmpty else { return }
        guard let max = ImageActionPrompts.resizeMaxDimension() else { return }
        runBatchImageAction(urls: urls) { ImageActions.resize(url: $0, maxDimension: max) }
    }

    @objc func convertTo(_ sender: NSMenuItem) {
        guard let target = sender.representedObject as? ConversionTarget else { return }
        guard let service = conversionService else { return }
        for it in selectedItems {
            guard let url = it.fileURL else { continue }
            // Skip items already converting — re-enqueue would just queue
            // a redundant task at the back of the line.
            guard service.progress[it.id] == nil else { continue }
            service.enqueue(
                sourceItemID: it.id,
                shelfID: shelfID,
                source: url,
                target: target
            )
        }
    }

    @objc func makeSearchable(_ sender: NSMenuItem) {
        guard let service = ocrService else { return }
        for it in selectedItems {
            guard let url = it.fileURL else { continue }
            // Skip items already running an OCR task — re-enqueue would just
            // queue a redundant task at the back of the line.
            guard service.progress[it.id] == nil else { continue }
            service.enqueueMakeSearchable(
                sourceItemID: it.id,
                shelfID: shelfID,
                source: url
            )
        }
    }

    @objc func extractText(_ sender: NSMenuItem) {
        guard let service = ocrService else { return }
        for it in selectedItems {
            guard let url = it.fileURL else { continue }
            guard service.progress[it.id] == nil else { continue }
            let isPDF = url.pathExtension.lowercased() == "pdf"
                || (try? url.resourceValues(forKeys: [.contentTypeKey]))?
                    .contentType?.conforms(to: .pdf) == true
            service.enqueueExtractText(
                sourceItemID: it.id,
                shelfID: shelfID,
                source: url,
                isPDF: isPDF
            )
        }
    }

    @objc func compressImage() {
        let urls = selectedURLs
        guard !urls.isEmpty else { return }
        guard let quality = ImageActionPrompts.compressionQuality() else { return }
        runBatchImageAction(urls: urls) { ImageActions.compress(url: $0, quality: quality) }
    }

    @objc func removeMetadata() {
        let urls = selectedURLs
        guard !urls.isEmpty else { return }
        runBatchImageAction(urls: urls) { ImageActions.removeMetadata(url: $0) }
    }

    @objc func createPDF() {
        let urls = selectedURLs
        guard !urls.isEmpty else { return }
        runImageAction { ImageActions.createPDF(from: urls) }
    }

    private func runBatchImageAction(urls: [URL], _ work: @escaping (URL) -> URL?) {
        let shelfRef = shelfID
        let managerRef = manager
        Task.detached {
            var produced: [URL] = []
            var hadFailure = false
            for url in urls {
                if let result = work(url) {
                    produced.append(result)
                } else {
                    hadFailure = true
                }
            }
            let finishedURLs = produced
            let failed = hadFailure
            await MainActor.run {
                for url in finishedURLs {
                    managerRef?.addFile(url: url, to: shelfRef)
                }
                if failed {
                    Self.showFailureAlert()
                }
            }
        }
    }

    private func runImageAction(_ work: @escaping () -> URL?) {
        let shelfRef = shelfID
        let managerRef = manager
        Task.detached {
            let result = work()
            await MainActor.run {
                if let result {
                    managerRef?.addFile(url: result, to: shelfRef)
                } else {
                    Self.showFailureAlert()
                }
            }
        }
    }

    @MainActor
    private static func showFailureAlert(_ detail: String? = nil) {
        let alert = NSAlert()
        alert.messageText = L("Action Failed")
        alert.informativeText = detail ?? L("alert.action-failed.body")
        alert.alertStyle = .warning
        alert.addButton(withTitle: L("OK"))
        alert.runModal()
    }
}

final class ShelfMenu: NSMenu {
    var actions: ShelfItemActions?
}

enum ShelfContextMenu {
    @MainActor
    static func make(
        for item: ShelfItem,
        selectedItems: [ShelfItem],
        shelfID: UUID,
        manager: ShelfManager?,
        conversionService: ConversionService?,
        ocrService: OCRService?
    ) -> NSMenu {
        let menu = ShelfMenu()
        menu.autoenablesItems = false  // honor the isEnabled values set below
        let actions = ShelfItemActions(
            item: item,
            selectedItems: selectedItems,
            shelfID: shelfID,
            manager: manager,
            conversionService: conversionService,
            ocrService: ocrService
        )
        menu.actions = actions
        let count = selectedItems.count
        let hasFile = selectedItems.contains { $0.fileURL != nil }
        let allImages = !selectedItems.isEmpty && selectedItems.allSatisfy { $0.type == .image }

        // Open With
        let openWithItem = NSMenuItem(title: L("Open With"), action: nil, keyEquivalent: "")
        openWithItem.submenu = makeOpenWithMenu(for: item, actions: actions)
        openWithItem.isEnabled = hasFile
        menu.addItem(openWithItem)

        // Show in Finder
        let show = NSMenuItem(
            title: L("Show in Finder"),
            action: #selector(ShelfItemActions.showInFinder),
            keyEquivalent: ""
        )
        show.target = actions
        show.isEnabled = hasFile
        menu.addItem(show)

        // Quick Look
        let ql = NSMenuItem(
            title: L("Quick Look"),
            action: #selector(ShelfItemActions.quickLook),
            keyEquivalent: " "
        )
        ql.keyEquivalentModifierMask = []
        ql.target = actions
        ql.isEnabled = hasFile
        menu.addItem(ql)

        // Copy
        let copyTitle = count > 1 ? String(format: L("Copy %lld Items"), count) : L("Copy")
        let copy = NSMenuItem(
            title: copyTitle,
            action: #selector(ShelfItemActions.copyToPasteboard),
            keyEquivalent: "c"
        )
        copy.target = actions
        menu.addItem(copy)

        // Share
        let share = NSMenuItem(
            title: L("Share…"),
            action: #selector(ShelfItemActions.share),
            keyEquivalent: ""
        )
        share.target = actions
        menu.addItem(share)

        menu.addItem(.separator())

        // Rename — single file rename or batch rename when multiple files are selected.
        let canRename = selectedItems.contains { ($0.fileURL != nil) && ($0.type != .text) }
        let renameTitle = count > 1
            ? String(format: L("Batch Rename %lld Items…"), count)
            : L("Rename…")
        let rename = NSMenuItem(
            title: renameTitle,
            action: #selector(ShelfItemActions.rename),
            keyEquivalent: ""
        )
        rename.target = actions
        rename.isEnabled = canRename
        menu.addItem(rename)

        menu.addItem(.separator())

        // Move to Trash
        let trashTitle = count > 1
            ? String(format: L("Move %lld Items to Trash"), count)
            : L("Move to Trash")
        let trash = NSMenuItem(
            title: trashTitle,
            action: #selector(ShelfItemActions.moveToTrash),
            keyEquivalent: ""
        )
        trash.target = actions
        menu.addItem(trash)

        menu.addItem(.separator())

        // All Actions submenu
        let allActions = NSMenuItem(title: L("All Actions"), action: nil, keyEquivalent: "")
        allActions.submenu = makeAllActionsMenu(
            actions: actions,
            hasFile: hasFile,
            isImage: allImages
        )
        menu.addItem(allActions)

        return menu
    }

    @MainActor
    private static func makeOpenWithMenu(for item: ShelfItem, actions: ShelfItemActions) -> NSMenu {
        let menu = NSMenu()
        guard let url = item.fileURL else {
            let none = NSMenuItem(title: L("No File"), action: nil, keyEquivalent: "")
            none.isEnabled = false
            menu.addItem(none)
            return menu
        }

        let defaultApp = NSWorkspace.shared.urlForApplication(toOpen: url)
        let allApps = NSWorkspace.shared.urlsForApplications(toOpen: url)

        if let defaultApp {
            let title = appDisplayName(defaultApp) + L("openwith.default.suffix")
            let mi = NSMenuItem(
                title: title,
                action: #selector(ShelfItemActions.openWith(_:)),
                keyEquivalent: ""
            )
            mi.target = actions
            mi.representedObject = defaultApp
            mi.image = appIcon(defaultApp)
            menu.addItem(mi)
            menu.addItem(.separator())
        }

        let others = allApps.filter { $0 != defaultApp }
            .sorted { appDisplayName($0).localizedCaseInsensitiveCompare(appDisplayName($1)) == .orderedAscending }

        if others.isEmpty && defaultApp == nil {
            let none = NSMenuItem(title: L("No Applications"), action: nil, keyEquivalent: "")
            none.isEnabled = false
            menu.addItem(none)
        } else {
            for appURL in others {
                let mi = NSMenuItem(
                    title: appDisplayName(appURL),
                    action: #selector(ShelfItemActions.openWith(_:)),
                    keyEquivalent: ""
                )
                mi.target = actions
                mi.representedObject = appURL
                mi.image = appIcon(appURL)
                menu.addItem(mi)
            }
        }

        return menu
    }

    @MainActor
    private static func makeAllActionsMenu(
        actions: ShelfItemActions,
        hasFile: Bool,
        isImage: Bool
    ) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false

        if let submenu = ConversionMenu.makeSubmenu(
            items: actions.selectedItems,
            target: actions,
            action: #selector(ShelfItemActions.convertTo(_:))
        ) {
            let title = actions.selectedItems.count > 1
                ? String(format: L("Convert %lld Items to"), actions.selectedItems.count)
                : L("Convert to")
            let entry = NSMenuItem(
                title: title,
                action: nil,
                keyEquivalent: ""
            )
            entry.image = NSImage(
                systemSymbolName: "arrow.triangle.2.circlepath",
                accessibilityDescription: nil
            )
            entry.submenu = submenu
            menu.addItem(entry)
        }

        // No separator — same logical group as Convert to ▶.
        OCRMenu.appendItems(
            to: menu,
            items: actions.selectedItems,
            target: actions,
            makeSearchableSelector: #selector(ShelfItemActions.makeSearchable(_:)),
            extractTextSelector: #selector(ShelfItemActions.extractText(_:))
        )

        if isImage {
            let count = actions.selectedItems.count
            menu.addItem(sectionHeader(L("Image Actions")))

            addItem(to: menu, title: L("Resize…"),
                    selector: #selector(ShelfItemActions.resizeImage),
                    symbol: "arrow.down.right.and.arrow.up.left",
                    target: actions)
            addItem(to: menu, title: L("Compress…"),
                    selector: #selector(ShelfItemActions.compressImage),
                    symbol: "arrow.down.to.line.compact",
                    target: actions)
            addItem(to: menu, title: L("Remove Metadata"),
                    selector: #selector(ShelfItemActions.removeMetadata),
                    symbol: "tag.slash",
                    target: actions)
            let pdfTitle = count > 1
                ? String(format: L("Create PDF from %lld Images"), count)
                : L("Create PDF")
            addItem(to: menu, title: pdfTitle,
                    selector: #selector(ShelfItemActions.createPDF),
                    symbol: "doc.badge.plus",
                    target: actions)

            menu.addItem(.separator())
            menu.addItem(sectionHeader(L("General Actions")))
        }

        let count = actions.selectedItems.count
        let openTitle = count > 1 ? String(format: L("Open %lld Items"), count) : L("Open")
        let open = NSMenuItem(
            title: openTitle,
            action: #selector(ShelfItemActions.open),
            keyEquivalent: ""
        )
        open.target = actions
        open.isEnabled = hasFile
        menu.addItem(open)

        let dupTitle = count > 1 ? String(format: L("Duplicate %lld Items"), count) : L("Duplicate")
        let duplicate = NSMenuItem(
            title: dupTitle,
            action: #selector(ShelfItemActions.duplicateFile),
            keyEquivalent: ""
        )
        duplicate.target = actions
        duplicate.isEnabled = hasFile
        menu.addItem(duplicate)

        menu.addItem(.separator())

        let removeTitle = count > 1
            ? String(format: L("Remove %lld Items from Shelf"), count)
            : L("Remove from Shelf")
        let remove = NSMenuItem(
            title: removeTitle,
            action: #selector(ShelfItemActions.removeFromShelf),
            keyEquivalent: ""
        )
        remove.target = actions
        menu.addItem(remove)

        return menu
    }

    private static func sectionHeader(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        item.attributedTitle = NSAttributedString(
            string: title,
            attributes: [
                .font: NSFont.systemFont(ofSize: 11, weight: .semibold),
                .foregroundColor: NSColor.secondaryLabelColor,
            ]
        )
        return item
    }

    @MainActor
    private static func addItem(
        to menu: NSMenu,
        title: String,
        selector: Selector,
        symbol: String,
        target: AnyObject
    ) {
        let item = NSMenuItem(title: title, action: selector, keyEquivalent: "")
        item.target = target
        if let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) {
            image.isTemplate = true
            item.image = image
        }
        menu.addItem(item)
    }

    private static func appDisplayName(_ url: URL) -> String {
        if let bundle = Bundle(url: url),
           let name = (bundle.localizedInfoDictionary?["CFBundleDisplayName"] as? String)
                        ?? (bundle.infoDictionary?["CFBundleDisplayName"] as? String)
                        ?? (bundle.infoDictionary?["CFBundleName"] as? String) {
            return name
        }
        return url.deletingPathExtension().lastPathComponent
    }

    private static func appIcon(_ url: URL) -> NSImage {
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        icon.size = NSSize(width: 16, height: 16)
        return icon
    }
}
