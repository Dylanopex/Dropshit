import AppKit
import Foundation
import Testing
@testable import ShelfDemo

@Suite("DragSource Tests")
@MainActor
struct DragSourceTests {
    private func drop(_ source: URL, onto target: URL) -> Error? {
        let view = DragInitiatorView()
        let promise = NSFilePromiseProvider(fileType: "public.data", delegate: view)
        promise.userInfo = source
        var result: Error?
        view.filePromiseProvider(promise, writePromiseTo: target) { result = $0 }
        return result
    }

    @Test func droppingFileOnItselfKeepsIt() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("drag-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: url) }
        try Data("keep".utf8).write(to: url)
        #expect(drop(url, onto: url) == nil)
        #expect(try String(contentsOf: url, encoding: .utf8) == "keep")
    }

    @Test func droppingDeletedFileReportsError() {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("gone-\(UUID().uuidString)")
        #expect(drop(url, onto: url) != nil)
    }

    @Test func sourceOperationMaskSupportsCopyAndMove() {
        let view = DragInitiatorView()
        let session = NSDraggingSession()
        let mask = view.draggingSession(session, sourceOperationMaskFor: .outsideApplication)
        #expect(mask.contains(.copy))
        #expect(mask.contains(.move))
    }
}
