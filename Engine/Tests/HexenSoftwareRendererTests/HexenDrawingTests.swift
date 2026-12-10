// SPDX-License-Identifier: GPL-2.0-or-later
// The 2D primitives HeXen II added to Quake's (Raven's DRAW.C) and SCR_DrawCenterString's line breaks
// (SCREEN.C, FindTextBreaks).
import HexenAssets
import HexenFoundation
import Testing

@testable import HexenSoftwareRenderer

@Suite("HeXen II 2D layer")
struct HexenDrawingTests {
    /// A 128 by 32 small font whose glyph g is filled with the value g + 1.
    private static let smallFont: [UInt8] = (0..<(128 * 32)).map { (offset: Int) -> UInt8 in
        let glyphRow: Int = offset / (128 * 8)
        let glyphColumn: Int = (offset % 128) / 8
        return UInt8(glyphRow * 16 + glyphColumn + 1)
    }

    @Test("Draw_SmallCharacter: lower case draws the capitals, codes outside 32 to '_' draw glyph 0, 5 rows")
    func smallCharacters() {
        for (code, glyph) in [(65, 33), (97, 33), (122, 58), (31, 0), (96, 0), (95, 63), (32, 0)] {
            var screen = IndexedFramebuffer(width: 320, height: 200)
            screen.drawSmallCharacter(code, x: 10, y: 20, font: Self.smallFont)
            #expect(screen.pixels[20 * 320 + 10] == UInt8(glyph + 1), "code \(code)")
            #expect(screen.pixels[24 * 320 + 17] == UInt8(glyph + 1))
            #expect(screen.pixels[25 * 320 + 10] == 0, "only 5 rows are drawn")
        }
        // Cut off at the bottom of the screen.
        var screen = IndexedFramebuffer(width: 320, height: 200)
        screen.drawSmallCharacter(65, x: 0, y: 198, font: Self.smallFont)
        #expect(screen.pixels[199 * 320] == 34)
    }

    @Test("Draw_SmallString: 6 pixels apart, and a byte of 128 or more is negative, so glyph 0")
    func smallString() {
        var screen = IndexedFramebuffer(width: 320, height: 200)
        screen.drawSmallString([65, 200, 66], x: 0, y: 0, font: Self.smallFont)
        #expect(screen.pixels[0] == 34)
        #expect(screen.pixels[6] == 1)
        #expect(screen.pixels[12] == 35)
    }

    @Test("Draw_PicCropped and Draw_TransPicCropped clip at the top and bottom; only the masked form skips 255")
    func croppedPictures() {
        let picture = IndexedImage(width: 2, height: 3, pixels: [1, 255, 2, 3, 4, 5])
        var screen = IndexedFramebuffer(width: 320, height: 200)
        screen.drawCroppedPicture(picture, x: 5, y: -1, masked: false)
        #expect(Array(screen.pixels[5..<7]) == [2, 3])
        #expect(Array(screen.pixels[325..<327]) == [4, 5])
        screen.drawCroppedPicture(picture, x: 5, y: 198, masked: true)
        #expect(Array(screen.pixels[(198 * 320 + 5)..<(198 * 320 + 7)]) == [1, 0])
        #expect(Array(screen.pixels[(199 * 320 + 5)..<(199 * 320 + 7)]) == [2, 3])
        var untouched = IndexedFramebuffer(width: 320, height: 200)
        untouched.drawCroppedPicture(picture, x: 5, y: -4, masked: false)
        untouched.drawCroppedPicture(picture, x: 319, y: 0, masked: false)
        #expect(untouched.pixels.allSatisfy { $0 == 0 })
    }

    @Test("Draw_FadeScreen: rows 164 to 169 of the table, 2,048 plus one rand() a row")
    func fadeScreen() {
        // A table whose row r maps every colour to r.
        let table = (0..<65536).map { UInt8($0 >> 8) }
        var screen = IndexedFramebuffer(width: 320, height: 200)
        var random = HexenRandomGenerator(seed: 7)
        screen.fadeScreen(table: table, random: &random)
        #expect(random.drawCount == 2048 + 200)
        #expect(screen.pixels.allSatisfy { (164...169).contains($0) })
        // The same seed fades the same way: every row starts from the stream, not from the machine.
        var again = IndexedFramebuffer(width: 320, height: 200)
        var replay = HexenRandomGenerator(seed: 7)
        again.fadeScreen(table: table, random: &replay)
        #expect(again.pixels == screen.pixels)
    }

    @Test("FindTextBreaks: '@' breaks, 38 characters break at the last space, a long word is cut")
    func centerLineBreaks() {
        func lines(_ text: String) -> [String] {
            let bytes = Array(text.utf8)
            return ScreenOverlay.centerLines(bytes).map { String(decoding: bytes[$0], as: UTF8.self) }
        }
        #expect(lines("A magical barrier blocks your way") == ["A magical barrier blocks your way"])
        #expect(lines("one@two") == ["one", "two"])
        #expect(lines("") == [""])
        let long = String(repeating: "word ", count: 10)
        #expect(lines(long) == ["word word word word word word word", "word word word "])
        let unbroken = String(repeating: "x", count: 45)
        #expect(lines(unbroken) == [String(repeating: "x", count: 38), String(repeating: "x", count: 7)])
    }
}
