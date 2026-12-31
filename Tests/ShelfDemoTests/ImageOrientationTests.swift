import CoreGraphics
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import ShelfDemo

enum TestImages {
    /// A 40x20 JPEG. Orientation 6 is how iPhones store portrait photos:
    /// landscape pixels plus a "rotate me" tag, so it displays as 20x40.
    @discardableResult
    static func writeJPEG(
        to url: URL, orientation: Int = 1, extra: [CFString: Any] = [:]
    ) throws -> URL {
        let ctx = try #require(CGContext(
            data: nil, width: 40, height: 20, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        ctx.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 40, height: 20))
        let dest = try #require(CGImageDestinationCreateWithURL(
            url as CFURL, UTType.jpeg.identifier as CFString, 1, nil
        ))
        var props = extra
        props[kCGImagePropertyOrientation] = orientation
        CGImageDestinationAddImage(dest, try #require(ctx.makeImage()), props as CFDictionary)
        #expect(CGImageDestinationFinalize(dest))
        return url
    }

    static func properties(of url: URL) throws -> [CFString: Any] {
        let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
        return try #require(
            CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        )
    }
}

@Suite("ImageOrientation Tests")
final class ImageOrientationTests {
    private let dir: URL
    private let portrait: URL

    init() throws {
        dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ImageOrientationTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        portrait = try TestImages.writeJPEG(
            to: dir.appendingPathComponent("portrait.jpg"),
            orientation: 6,
            extra: [kCGImagePropertyGPSDictionary: [
                kCGImagePropertyGPSLatitude: 10.0, kCGImagePropertyGPSLatitudeRef: "N",
            ]]
        )
    }

    deinit {
        try? FileManager.default.removeItem(at: dir)
    }

    private func assertUpright(_ url: URL?) throws {
        let props = try TestImages.properties(of: #require(url))
        #expect(props[kCGImagePropertyPixelWidth] as? Int == 20)
        #expect(props[kCGImagePropertyPixelHeight] as? Int == 40)
        #expect(props[kCGImagePropertyOrientation] as? Int ?? 1 == 1)
    }

    @Test func convertKeepsPhotoUpright() throws {
        try assertUpright(ImageConverter.convert(source: portrait, target: .png))
    }

    @Test func compressKeepsPhotoUpright() throws {
        try assertUpright(ImageActions.compress(url: portrait, quality: 0.5))
    }

    @Test func removeMetadataKeepsPhotoUprightAndDropsGPS() throws {
        #expect(try TestImages.properties(of: portrait)[kCGImagePropertyGPSDictionary] != nil)
        let output = ImageActions.removeMetadata(url: portrait)
        try assertUpright(output)
        #expect(try TestImages.properties(of: #require(output))[kCGImagePropertyGPSDictionary] == nil)
    }

    @Test func cardSizeUsesDisplayedOrientation() {
        #expect(ShelfItem.readImagePixelSize(url: portrait) == CGSize(width: 20, height: 40))
    }
}
