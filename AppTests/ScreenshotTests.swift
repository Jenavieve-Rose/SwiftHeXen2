// SPDX-License-Identifier: GPL-2.0-or-later
// Chunk 8.9: `screenshot` writes Screen.c's PCX to `shots/hexen00.pcx`, then the next free number.
import CryptoKit
import Foundation
import HexenAssets
import HexenTestSupport
import Testing

@testable import SwiftHeXen2

@Suite("Screenshots")
struct ScreenshotTests {
    @Test("WritePCXfile's layout: header, pixels with 0xC0 and up escaped, then 0x0C and the palette")
    func pcxLayout() {
        let palette = (0..<768).map { UInt8($0 % 256) }
        let image = PCXImage(width: 3, height: 2, pixels: [1, 0xC0, 0xBF, 0xFF, 0, 2], palette: palette)
        let bytes = [UInt8](image.data)
        #expect(bytes.count == 128 + 8 + 1 + 768)
        #expect(Array(bytes[0..<4]) == [0x0A, 5, 1, 8])
        #expect(Array(bytes[8..<16]) == [2, 0, 1, 0, 3, 0, 2, 0], "xmax, ymax, hres, vres")
        #expect(bytes[65] == 1 && Array(bytes[66..<70]) == [3, 0, 2, 0])
        #expect(Array(bytes[128..<136]) == [1, 0xC1, 0xC0, 0xBF, 0xC1, 0xFF, 0, 2])
        #expect(bytes[136] == 0x0C)
        #expect(Array(bytes[137...]) == palette)
    }

    @Test("Names run hexen00 to hexen99, skipping those taken")
    func names() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "SwiftHeXen2Shots-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let shots = ScreenshotFolder(directory: folder)
        #expect(shots.nextName() == "shots/hexen00.pcx")
        let image = PCXImage(width: 1, height: 1, pixels: [7], palette: [])
        #expect(shots.save(image) == "Wrote shots/hexen00.pcx\n")
        #expect(shots.save(image) == "Wrote shots/hexen01.pcx\n")
        #expect(FileManager.default.fileExists(atPath: folder.appending(path: "shots/hexen01.pcx").path))
    }

    @Test(
        "The C engine's screenshot of a known screen, byte for byte (Reference/verify_screenshot.py)",
        .tags(.retailData), .enabled(if: RetailData.isAvailable))
    func matchesC() throws {
        let files = try GameFileSystem(directory: try #require(RetailData.directory))
        let palette = [UInt8](try files.file("gfx/palette.lmp").contents.prefix(768))
        let pixels = (0..<200).flatMap { y in (0..<320).map { x in UInt8((x * 3 + y * 5) & 255) } }
        let image = PCXImage(width: 320, height: 200, pixels: pixels, palette: palette)
        let digest = SHA256.hash(data: image.data).map { String(format: "%02x", $0) }.joined()
        let fixture = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "Fixtures/screenshot.sha256")
        #expect(digest + "\n" == (try String(contentsOf: fixture, encoding: .utf8)))
    }
}
