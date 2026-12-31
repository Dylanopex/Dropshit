import CoreGraphics
import Foundation
import Testing
@testable import ShelfDemo

@Suite("PDFOCR Tests")
struct PDFOCRTests {
    @Test func extractTextReportsNoTextForBlankPDF() async throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("blank-\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        var box = CGRect(x: 0, y: 0, width: 200, height: 200)
        let ctx = try #require(CGContext(url as CFURL, mediaBox: &box, nil))
        ctx.beginPDFPage(nil)
        ctx.endPDFPage()
        ctx.closePDF()

        await #expect(throws: OCRError.noTextFound) {
            try await PDFOCR.extractText(source: url, progress: { _ in })
        }
    }
}
