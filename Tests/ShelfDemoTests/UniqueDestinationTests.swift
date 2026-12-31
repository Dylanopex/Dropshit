import Foundation
import Testing
@testable import ShelfDemo

@Suite("UniqueDestination Tests")
final class UniqueDestinationTests {
    private let tempDir: URL

    init() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("UniqueDestTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: tempDir)
    }

    @Test func returnsInputWhenNoCollision() {
        let candidate = tempDir.appendingPathComponent("foo.jpg")
        #expect(UniqueDestination.url(preferred: candidate) == candidate)
    }

    @Test func appends1WhenFirstTaken() throws {
        let taken = tempDir.appendingPathComponent("foo.jpg")
        try Data().write(to: taken)
        #expect(
            UniqueDestination.url(preferred: taken) == tempDir.appendingPathComponent("foo (1).jpg")
        )
    }

    @Test func incrementsUntilFree() throws {
        for suffix in ["foo.jpg", "foo (1).jpg", "foo (2).jpg"] {
            try Data().write(to: tempDir.appendingPathComponent(suffix))
        }
        let preferred = tempDir.appendingPathComponent("foo.jpg")
        #expect(
            UniqueDestination.url(preferred: preferred) == tempDir.appendingPathComponent("foo (3).jpg")
        )
    }

    @Test func handlesFilesWithNoExtension() throws {
        let taken = tempDir.appendingPathComponent("README")
        try Data().write(to: taken)
        #expect(
            UniqueDestination.url(preferred: taken) == tempDir.appendingPathComponent("README (1)")
        )
    }

    @Test func brokenSymlinkCountsAsTaken() throws {
        let taken = tempDir.appendingPathComponent("foo.jpg")
        try FileManager.default.createSymbolicLink(
            atPath: taken.path, withDestinationPath: "missing.jpg"
        )
        #expect(
            UniqueDestination.url(preferred: taken) == tempDir.appendingPathComponent("foo (1).jpg")
        )
    }
}
