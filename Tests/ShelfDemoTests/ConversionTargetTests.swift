import Testing
import UniformTypeIdentifiers
@testable import ShelfDemo

@Suite("ConversionTarget Tests")
struct ConversionTargetTests {
    @Test func heicOffersJPEGAndPNG() {
        #expect(ConversionTarget.supportedImageTargets(for: UTType.heic) == [.jpeg, .png])
    }

    @Test func pngOffersJPEGOnly() {
        #expect(ConversionTarget.supportedImageTargets(for: UTType.png) == [.jpeg])
    }

    @Test func jpegOffersPNGOnly() {
        #expect(ConversionTarget.supportedImageTargets(for: UTType.jpeg) == [.png])
    }

    @Test func tiffOffersJPEGAndPNG() {
        #expect(ConversionTarget.supportedImageTargets(for: UTType.tiff) == [.jpeg, .png])
    }

    @Test func webpOffersJPEGAndPNG() {
        #expect(ConversionTarget.supportedImageTargets(for: UTType.webP) == [.jpeg, .png])
    }

    @Test func unknownUTIOffersNothing() {
        #expect(ConversionTarget.supportedImageTargets(for: UTType.plainText) == [])
    }

    @Test func videoUTIOffersMP4ViaVideoHelper() {
        #expect(ConversionTarget.isVideoSourceUTI(UTType.quickTimeMovie))
        #expect(ConversionTarget.isVideoSourceUTI(UTType.mpeg4Movie))
        #expect(!ConversionTarget.isVideoSourceUTI(UTType.png))
    }

    @Test func intersectionOfTargetsAcrossSelection() {
        let utis: [UTType] = [.heic, .heic, .heic, .png]
        #expect(ConversionTarget.commonImageTargets(forSourceUTIs: utis) == [.jpeg])
    }

    @Test func intersectionEmptyWhenNoOverlap() {
        #expect(ConversionTarget.commonImageTargets(forSourceUTIs: [.png, .jpeg]) == [])
    }

    @Test func displayName() {
        #expect(ConversionTarget.jpeg.displayName == "JPEG")
        #expect(ConversionTarget.png.displayName == "PNG")
        #expect(ConversionTarget.mp4.displayName == "MP4")
    }

    @Test func fileExtension() {
        #expect(ConversionTarget.jpeg.fileExtension == "jpg")
        #expect(ConversionTarget.png.fileExtension == "png")
        #expect(ConversionTarget.mp4.fileExtension == "mp4")
    }
}
