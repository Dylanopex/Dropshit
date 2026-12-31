import AppKit
import Foundation
import PDFKit
import Testing
@testable import ShelfDemo

@Suite("ShelfContextMenu Tests")
@MainActor
struct ShelfContextMenuTests {
    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ShelfContextMenuTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test func multiSelectShowsPluralTitlesAndImageActions() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let img1 = try TestImages.writeJPEG(to: dir.appendingPathComponent("1.jpg"))
        let img2 = try TestImages.writeJPEG(to: dir.appendingPathComponent("2.jpg"))
        let item1 = ShelfItem(type: .image, fileURL: img1)
        let item2 = ShelfItem(type: .image, fileURL: img2)

        let menu = ShelfContextMenu.make(
            for: item1,
            selectedItems: [item1, item2],
            shelfID: UUID(),
            manager: nil,
            conversionService: nil,
            ocrService: nil
        )
        let titles = menu.items.map(\.title)
        #expect(titles.contains("Copy 2 Items"))
        #expect(titles.contains("Move 2 Items to Trash"))
        #expect(titles.contains("Batch Rename 2 Items…"))

        let allActions = try #require(menu.items.first(where: { $0.title == "All Actions" })?.submenu)
        let subTitles = allActions.items.map(\.title)
        #expect(subTitles.contains("Create PDF from 2 Images"))
        #expect(subTitles.contains("Remove 2 Items from Shelf"))
        #expect(subTitles.contains("Duplicate 2 Items"))
        #expect(subTitles.contains("Open 2 Items"))
    }

    @Test func multiImageCreatePDFBuildsMultiPagePDF() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let img1 = try TestImages.writeJPEG(to: dir.appendingPathComponent("a.jpg"))
        let img2 = try TestImages.writeJPEG(to: dir.appendingPathComponent("b.jpg"))
        let pdfURL = try #require(ImageActions.createPDF(from: [img1, img2]))
        let doc = try #require(PDFDocument(url: pdfURL))
        #expect(doc.pageCount == 2)
    }

    @Test func mixedSelectionHidesImageActions() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let img = try TestImages.writeJPEG(to: dir.appendingPathComponent("a.jpg"))
        let txt = dir.appendingPathComponent("note.txt")
        try Data("hello".utf8).write(to: txt)
        let item1 = ShelfItem(type: .image, fileURL: img)
        let item2 = ShelfItem(type: .file, fileURL: txt)

        let menu = ShelfContextMenu.make(
            for: item1,
            selectedItems: [item1, item2],
            shelfID: UUID(),
            manager: nil,
            conversionService: nil,
            ocrService: nil
        )
        let allActions = try #require(menu.items.first(where: { $0.title == "All Actions" })?.submenu)
        #expect(!allActions.items.map(\.title).contains("Image Actions"))
    }
}
