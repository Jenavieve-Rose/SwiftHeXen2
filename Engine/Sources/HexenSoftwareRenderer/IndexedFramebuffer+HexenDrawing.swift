// SPDX-License-Identifier: GPL-2.0-or-later
// The 2D primitives HeXen II added to Quake's, from Raven's DRAW.C: Draw_SmallCharacter, Draw_SmallString,
// Draw_PicCropped, Draw_TransPicCropped, Draw_FadeScreen and Draw_BeginDisc.
// Where C stops with Sys_Error on bad coordinates, these draw nothing.
import HexenAssets
import HexenFoundation

extension IndexedFramebuffer {
    /// `tinyfont`: 16 glyphs of 8 by 8 to a row, 128 pixels wide.
    static let smallFontWidth = 128
    /// Draw_SmallCharacter draws the top 5 of each glyph's 8 rows.
    static let smallGlyphHeight = 5

    /// Draw_SmallCharacter: the status bar's small capitals. Lower case draws as upper case; codes below 32 or
    /// past `_` draw glyph 0. Colour 0 is transparent, and the glyph is cut off at the bottom of the screen.
    public mutating func drawSmallCharacter(_ code: Int, x: Int, y: Int, font: [UInt8]) {
        let glyph =
            switch code {
            case ..<32: 0
            case Int(UInt8(ascii: "a"))...Int(UInt8(ascii: "z")): code - 64
            case (Int(UInt8(ascii: "_")) + 1)...: 0
            default: code - 32
            }
        guard y >= 0, y < canvasHeight, x >= 0, x <= canvasWidth - 8 else { return }
        let source = (glyph >> 4) * Self.smallFontWidth * 8 + (glyph & 15) * 8
        for row in 0..<min(Self.smallGlyphHeight, canvasHeight - y) {
            for column in 0..<8 {
                let texel =
                    font.indices.contains(source + row * Self.smallFontWidth + column)
                    ? font[source + row * Self.smallFontWidth + column] : 0
                if texel != 0 { setCanvasPixel(x + column, y + row, texel) }
            }
        }
    }

    /// Draw_SmallString: characters 6 pixels apart. It passes a C `char`, so a byte of 128 or more is negative
    /// and draws glyph 0.
    public mutating func drawSmallString(_ text: some Sequence<UInt8>, x: Int, y: Int, font: [UInt8]) {
        var column = x
        for character in text {
            drawSmallCharacter(Int(Int8(bitPattern: character)), x: column, y: y, font: font)
            column += 6
        }
    }

    /// Draw_PicCropped and Draw_TransPicCropped: a picture cut off at the top and bottom of the screen, nothing
    /// when it is wholly above or below. The plain form draws colour 255 too; `masked` leaves it out.
    public mutating func drawCroppedPicture(_ picture: IndexedImage, x: Int, y: Int, masked: Bool) {
        guard x >= 0, x + picture.width <= canvasWidth, y < canvasHeight, y + picture.height >= 0 else { return }
        for row in max(0, -y)..<min(picture.height, canvasHeight - y) {
            for column in 0..<picture.width {
                let texel = picture.pixels[row * picture.width + column]
                if !masked || texel != Self.transparentIndex { setCanvasPixel(x + column, y + row, texel) }
            }
        }
    }

    /// Draw_FadeScreen: every pixel goes through one of rows 164 to 169 of `table` (`mainTransTable`), chosen
    /// at random. 2,048 rows are drawn first, then each screen row starts at a random one of the first 256 and
    /// takes the next for each pixel: 2,048 plus one `rand()` per row, from the stream effects draw from.
    public mutating func fadeScreen(table: [UInt8], random: inout HexenRandomGenerator) {
        var rows = [Int](repeating: 0, count: 2048)
        for index in rows.indices { rows[index] = (164 + random.next() % 6) * 256 }
        for row in 0..<height {
            // C reads past its 2,048 entries on a screen wider than 1,792 pixels; this wraps instead.
            var entry = random.next() % 256
            for column in 0..<width {
                let index = row * width + column
                pixels[index] = table[rows[entry % rows.count] + Int(pixels[index])]
                entry += 1
            }
        }
    }

    /// D_BeginDirectRect for Draw_BeginDisc: the loading skull at the screen's top right, in screen pixels.
    public mutating func drawLoadingDisc(_ picture: IndexedImage) {
        let left = width - picture.width
        guard left >= 0, picture.height <= height else { return }
        for row in 0..<picture.height {
            for column in 0..<picture.width {
                pixels[row * width + left + column] = picture.pixels[row * picture.width + column]
            }
        }
    }

    // One canvas pixel, scaled with the 2D layer.
    private mutating func setCanvasPixel(_ x: Int, _ y: Int, _ index: UInt8) {
        if overlayScale > 1 {
            plot(x, y, index)
        } else {
            pixels[y * width + x] = index
        }
    }
}
