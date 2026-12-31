import Testing
import UniformTypeIdentifiers
@testable import ShelfDemo

@Suite("OCRMenu Tests")
@MainActor
struct OCRMenuTests {
    @Test func makeSearchableOfferedForPDFsOnly() {
        #expect(OCRMenu.shouldOfferMakeSearchable(forSourceUTIs: [UTType.pdf]))
        #expect(OCRMenu.shouldOfferMakeSearchable(forSourceUTIs: [.pdf, .pdf]))
    }

    @Test func makeSearchableNotOfferedForImages() {
        #expect(!OCRMenu.shouldOfferMakeSearchable(forSourceUTIs: [.png]))
        #expect(!OCRMenu.shouldOfferMakeSearchable(forSourceUTIs: [.heic]))
    }

    @Test func makeSearchableNotOfferedForMixed() {
        #expect(!OCRMenu.shouldOfferMakeSearchable(forSourceUTIs: [.pdf, .png]))
    }

    @Test func makeSearchableNotOfferedForEmpty() {
        #expect(!OCRMenu.shouldOfferMakeSearchable(forSourceUTIs: []))
    }

    @Test func extractTextOfferedForPDFs() {
        #expect(OCRMenu.shouldOfferExtractText(forSourceUTIs: [.pdf]))
    }

    @Test func extractTextOfferedForImages() {
        #expect(OCRMenu.shouldOfferExtractText(forSourceUTIs: [.png]))
        #expect(OCRMenu.shouldOfferExtractText(forSourceUTIs: [.heic, .jpeg]))
    }

    @Test func extractTextOfferedForMixedPDFImage() {
        #expect(OCRMenu.shouldOfferExtractText(forSourceUTIs: [.pdf, .png, .heic]))
    }

    @Test func extractTextNotOfferedForUnsupportedUTI() {
        #expect(!OCRMenu.shouldOfferExtractText(forSourceUTIs: [.plainText]))
    }

    @Test func extractTextNotOfferedForMixedWithUnsupported() {
        #expect(!OCRMenu.shouldOfferExtractText(forSourceUTIs: [.pdf, .plainText]))
    }

    @Test func extractTextNotOfferedForEmpty() {
        #expect(!OCRMenu.shouldOfferExtractText(forSourceUTIs: []))
    }
}
