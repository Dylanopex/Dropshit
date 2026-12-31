import AppKit
import Combine
import Foundation
import Testing
@testable import ShelfDemo

@Suite("ShelfManager Tests")
@MainActor
struct ShelfManagerTests {
    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ShelfManagerTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func makeManager(in dir: URL) -> (ShelfManager, UUID) {
        let manager = ShelfManager(
            store: ShelfStore(storeURL: dir.appendingPathComponent("store.json"))
        )
        return (manager, manager.shelves[0].id)
    }

    private func makeFile(_ name: String, content: String? = nil, in dir: URL) throws -> URL {
        let url = dir.appendingPathComponent(name)
        try Data((content ?? name).utf8).write(to: url)
        return url
    }

    @Test func pruneMissingFilesDoesNotPublishWhenNothingIsMissing() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let (manager, shelfID) = makeManager(in: dir)
        manager.addFile(url: try makeFile("a.txt", in: dir), to: shelfID)

        var changes = 0
        let sub = manager.$shelves.dropFirst().sink { _ in changes += 1 }
        #expect(manager.pruneMissingFiles() == 0)
        sub.cancel()

        #expect(changes == 0, "An idle sweep must not redraw or re-save")
    }

    @Test func pruneMissingFilesRemovesMissingFile() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let (manager, shelfID) = makeManager(in: dir)
        let file = try makeFile("a.txt", in: dir)
        manager.addFile(url: file, to: shelfID)
        try FileManager.default.removeItem(at: file)

        #expect(manager.pruneMissingFiles() == 1)
        #expect(manager.items(of: shelfID).isEmpty)
    }

    @Test func textSnippetSurvivesTempFileCleanup() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let (manager, shelfID) = makeManager(in: dir)
        let text = "snippet \(UUID().uuidString)"
        let item = try #require(manager.addText(text, to: shelfID))
        let backing = try #require(item.fileURL)
        defer { try? FileManager.default.removeItem(at: backing) }
        try FileManager.default.removeItem(at: backing)

        manager.pruneMissingFiles()

        #expect(manager.items(of: shelfID).first?.textContent == text)
        #expect(try String(contentsOf: backing, encoding: .utf8) == text)
    }

    @Test func renameCanChangeOnlyLetterCase() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let (manager, shelfID) = makeManager(in: dir)
        let item = try #require(manager.addFile(url: try makeFile("photo.txt", in: dir), to: shelfID))
        try manager.renameItem(id: item.id, to: dir.appendingPathComponent("Photo.txt"), in: shelfID)
        let names = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        #expect(names.contains("Photo.txt"))
    }

    @Test func renameRefusesToReplaceAnotherFile() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let (manager, shelfID) = makeManager(in: dir)
        let item = try #require(manager.addFile(url: try makeFile("a.txt", in: dir), to: shelfID))
        let other = try makeFile("b.txt", in: dir)
        #expect(throws: (any Error).self) {
            try manager.renameItem(id: item.id, to: other, in: shelfID)
        }
        #expect(try String(contentsOf: other, encoding: .utf8) == "b.txt")
    }

    @Test func batchRenameCanReuseNamesWithinBatch() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let (manager, shelfID) = makeManager(in: dir)
        let plan = try ["File 2", "File 3", "File 1"].enumerated().map { i, name in
            let item = try #require(manager.addFile(url: try makeFile(name, in: dir), to: shelfID))
            return (id: item.id, target: dir.appendingPathComponent("File \(i + 1)"))
        }

        let result = manager.renameItems(plan, in: shelfID)

        #expect(result.renamed == 3)
        #expect(result.failures.isEmpty)
        let contents = try (1...3).map {
            try String(contentsOf: dir.appendingPathComponent("File \($0)"), encoding: .utf8)
        }
        #expect(contents == ["File 2", "File 3", "File 1"])
    }

    @Test func batchRenameReportsCollisionWithOutsideFile() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let (manager, shelfID) = makeManager(in: dir)
        let item = try #require(manager.addFile(url: try makeFile("a", in: dir), to: shelfID))
        let other = try makeFile("b", in: dir)
        let result = manager.renameItems([(item.id, other)], in: shelfID)
        #expect(result.renamed == 0)
        #expect(result.failures.map(\.name) == ["a"])
        #expect(try String(contentsOf: other, encoding: .utf8) == "b")
    }

    @Test func shelfIsRestoredFromDisk() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let (manager, shelfID) = makeManager(in: dir)
        manager.addFile(url: try makeFile("a.txt", in: dir), to: shelfID)
        manager.saveNow()
        let (reloaded, sameID) = makeManager(in: dir)
        #expect(sameID == shelfID)
        #expect(reloaded.items(of: shelfID).map(\.displayName) == ["a.txt"])
    }

    @Test func copyingSnippetCopiesItsText() {
        let item = ShelfItem(
            type: .text, fileURL: URL(fileURLWithPath: "/tmp/x.txt"), textContent: "hello"
        )
        #expect(item.pasteboardWriter as? NSString == "hello")
    }

    @Test func renamedSnippetGetsFileBackUnderNewName() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let (manager, shelfID) = makeManager(in: dir)
        let text = "snippet \(UUID().uuidString)"
        let item = try #require(manager.addText(text, to: shelfID))
        let renamed = dir.appendingPathComponent("notes.txt")
        try manager.renameItem(id: item.id, to: renamed, in: shelfID)
        try FileManager.default.removeItem(at: renamed)

        manager.pruneMissingFiles()

        #expect(manager.items(of: shelfID).first?.fileURL == renamed)
        #expect(try String(contentsOf: renamed, encoding: .utf8) == text)
    }

    @Test func undoRestoresSnippetFileImmediately() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let (manager, shelfID) = makeManager(in: dir)
        let text = "snippet \(UUID().uuidString)"
        let item = try #require(manager.addText(text, to: shelfID))
        let backing = try #require(item.fileURL)
        defer { try? FileManager.default.removeItem(at: backing) }
        manager.captureTrashUndo(items: [item], trashedURLs: [:], in: shelfID)
        manager.removeItem(id: item.id, from: shelfID)
        try FileManager.default.removeItem(at: backing)

        manager.performUndo(for: shelfID)

        #expect(manager.items(of: shelfID).map(\.id) == [item.id])
        #expect(try String(contentsOf: backing, encoding: .utf8) == text)
    }

    @Test func cachedFileBytesPopulatedOnAddFile() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let (manager, shelfID) = makeManager(in: dir)
        let file = try makeFile("sized.txt", content: "1234567890", in: dir)
        let item = try #require(manager.addFile(url: file, to: shelfID))
        #expect(item.cachedFileBytes == 10)
        #expect(item.byteSize == 10)
    }

    @Test func undoIsIsolatedPerShelfAndClearedOnRemove() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let (manager, shelfA) = makeManager(in: dir)
        let shelfB = manager.createShelf()
        manager.addFile(url: try makeFile("a.txt", in: dir), to: shelfA)
        manager.addFile(url: try makeFile("b.txt", in: dir), to: shelfB)

        manager.clear(shelfID: shelfA)
        #expect(manager.canUndo(shelfID: shelfA))
        #expect(!manager.canUndo(shelfID: shelfB))

        manager.performUndo(for: shelfB)
        #expect(manager.canUndo(shelfID: shelfA))
        #expect(manager.items(of: shelfA).isEmpty)

        manager.performUndo(for: shelfA)
        #expect(manager.items(of: shelfA).count == 1)

        manager.clear(shelfID: shelfA)
        manager.removeShelf(id: shelfA)
        #expect(!manager.canUndo(shelfID: shelfA))
    }

    @Test func pruneMissingFilesInBackgroundRemovesDeletedFile() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let (manager, shelfID) = makeManager(in: dir)
        let file = try makeFile("bg.txt", in: dir)
        manager.addFile(url: file, to: shelfID)
        try FileManager.default.removeItem(at: file)

        manager.pruneMissingFilesInBackground()
        for _ in 0..<40 {
            if manager.items(of: shelfID).isEmpty { break }
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        #expect(manager.items(of: shelfID).isEmpty)
    }
}
