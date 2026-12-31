import Combine
import Foundation
import Testing
@testable import ShelfDemo

@Suite("ConversionService Tests")
@MainActor
struct ConversionServiceTests {
    @Test func cancelledImageConversionIsNotDelivered() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ConversionServiceTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let source = try TestImages.writeJPEG(to: dir.appendingPathComponent("a.jpg"))

        let service = ConversionService()
        var delivered: [URL] = []

        let resultError: ConversionError? = await withCheckedContinuation { continuation in
            var resumed = false
            var subs: [AnyCancellable] = []
            func finish(_ err: ConversionError?) {
                guard !resumed else { return }
                resumed = true
                subs.forEach { $0.cancel() }
                continuation.resume(returning: err)
            }
            subs.append(service.completed.sink {
                delivered.append($0.0)
                finish(nil)
            })
            subs.append(service.failed.sink { error in
                finish(error)
            })
            let id = UUID()
            service.enqueue(sourceItemID: id, shelfID: UUID(), source: source, target: .png)
            service.cancel(itemID: id)
        }

        #expect(resultError == .cancelled)
        #expect(delivered.isEmpty)
        #expect(
            !FileManager.default.fileExists(atPath: dir.appendingPathComponent("a.png").path),
            "A cancelled conversion should not leave its output behind"
        )
    }
}
