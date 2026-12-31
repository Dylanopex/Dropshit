import Foundation
import Testing
@testable import ShelfDemo

@Suite("BatchRenamePlan Tests")
final class BatchRenamePlanTests {
    private let dir: URL

    init() throws {
        dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("BatchRenamePlanTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: dir)
    }

    private func files(_ names: String...) throws -> [(id: UUID, url: URL)] {
        try names.map { name in
            let url = dir.appendingPathComponent(name)
            try Data(name.utf8).write(to: url)
            return (UUID(), url)
        }
    }

    private func names(
        _ files: [(id: UUID, url: URL)], _ pattern: String, caseSensitive: Bool = false
    ) -> [String] {
        BatchRenamePlan.make(for: files, pattern: pattern, isCaseSensitive: { _ in caseSensitive })
            .map(\.target.lastPathComponent)
    }

    @Test func namesThatDifferOnlyInCaseCollideOnCaseInsensitiveVolume() throws {
        #expect(names(try files("x.jpg", "y.JPG"), "Photo") == ["Photo.jpg", "Photo 2.JPG"])
    }

    @Test func namesThatDifferOnlyInCaseAreKeptOnCaseSensitiveVolume() throws {
        #expect(
            names(try files("x.jpg", "y.JPG"), "Photo", caseSensitive: true)
            == ["Photo.jpg", "Photo.JPG"]
        )
    }

    @Test func fileGivesUpNameAnEarlierFileTook() throws {
        #expect(names(try files("x.jpg", "Photo.jpg"), "Photo") == ["Photo.jpg", "Photo 2.jpg"])
    }

    @Test func fileKeepsOwnNameAndCanChangeCase() throws {
        #expect(names(try files("Photo.jpg"), "Photo") == [])
        #expect(names(try files("photo.png"), "Photo") == ["Photo.png"])
    }

    @Test func fileOutsideBatchKeepsItsName() throws {
        _ = try files("Photo.jpg")
        #expect(names(try files("x.jpg"), "Photo") == ["Photo 2.jpg"])
    }

    @Test func numbersFollowOrderOfFiles() throws {
        #expect(names(try files("2.jpg", "1.jpg"), "#") == ["1.jpg", "2.jpg"])
    }

    @Test @MainActor func everyFileIsRenamed() throws {
        let store = dir.appendingPathExtension("json")
        defer { try? FileManager.default.removeItem(at: store) }
        let manager = ShelfManager(store: ShelfStore(storeURL: store))
        let shelfID = manager.shelves[0].id
        for file in try files("x.jpg", "y.JPG", "Photo.JPG") {
            manager.addFile(url: file.url, to: shelfID)
        }
        let batch = manager.items(of: shelfID).map { (id: $0.id, url: $0.fileURL!) }

        let result = manager.renameItems(
            BatchRenamePlan.make(for: batch, pattern: "Photo"), in: shelfID
        )

        #expect(result.failures.count == 0)
        let contents = try FileManager.default.contentsOfDirectory(atPath: dir.path)
            .map { try String(contentsOf: dir.appendingPathComponent($0), encoding: .utf8) }
        #expect(Set(contents) == ["x.jpg", "y.JPG", "Photo.JPG"])
    }
}
