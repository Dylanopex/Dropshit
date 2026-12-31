import AppKit
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import ShelfDemo

@Suite("ImageConverter Tests")
final class ImageConverterTests {
    private let tempDir: URL

    init() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ImageConvTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: tempDir)
    }

    private func makeSyntheticPNG(named name: String) throws -> URL {
        let url = tempDir.appendingPathComponent("\(name).png")
        let cs = CGColorSpaceCreateDeviceRGB()
        let ctx = try #require(CGContext(
            data: nil, width: 10, height: 10,
            bitsPerComponent: 8, bytesPerRow: 0,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        ctx.setFillColor(NSColor.red.cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: 10, height: 10))
        let cg = try #require(ctx.makeImage())
        let dest = try #require(CGImageDestinationCreateWithURL(
            url as CFURL, UTType.png.identifier as CFString, 1, nil
        ))
        CGImageDestinationAddImage(dest, cg, nil)
        #expect(CGImageDestinationFinalize(dest))
        return url
    }

    @Test func pngToJPEGWritesSiblingFile() throws {
        let src = try makeSyntheticPNG(named: "input")
        let result = try ImageConverter.convert(source: src, target: .jpeg)
        #expect(result.lastPathComponent == "input.jpg")
        #expect(FileManager.default.fileExists(atPath: result.path))
        let outSrc = try #require(CGImageSourceCreateWithURL(result as CFURL, nil))
        let type = CGImageSourceGetType(outSrc) as String?
        #expect(type == UTType.jpeg.identifier)
    }

    @Test func pngToJPEGCollisionAppendsSuffix() throws {
        let src = try makeSyntheticPNG(named: "input")
        try Data().write(to: tempDir.appendingPathComponent("input.jpg"))

        let result = try ImageConverter.convert(source: src, target: .jpeg)

        #expect(result.lastPathComponent == "input (1).jpg")
        #expect(FileManager.default.fileExists(atPath: result.path))
    }

    @Test func throwsSourceMissingWhenFileAbsent() {
        let bogus = tempDir.appendingPathComponent("nope.png")
        #expect(throws: ConversionError.sourceMissing) {
            try ImageConverter.convert(source: bogus, target: .jpeg)
        }
    }

    @Test func destinationFallsBackToCacheWhenDirUnwritable() throws {
        let lockedDir = tempDir.appendingPathComponent("locked")
        try FileManager.default.createDirectory(at: lockedDir, withIntermediateDirectories: true)
        let src = lockedDir.appendingPathComponent("input.png")
        try FileManager.default.copyItem(at: makeSyntheticPNG(named: "real"), to: src)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: lockedDir.path)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: lockedDir.path)
        }

        let result = try ImageConverter.convert(source: src, target: .jpeg)
        defer { try? FileManager.default.removeItem(at: result) }
        #expect(
            result.path.contains("Caches/Dropshit/Converted"),
            "Expected fallback dir, got \(result.path)"
        )
    }
}
