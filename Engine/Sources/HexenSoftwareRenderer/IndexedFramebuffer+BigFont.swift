// SPDX-License-Identifier: GPL-2.0-or-later
// From Raven's HeXen II Menu.c (M_DrawBigCharacter, the software renderer's form).
import HexenAssets

extension IndexedFramebuffer {
    /// The big font's cells: 20 pixels apart, eight to a row, 19 by 19 pixels drawn.
    static let bigFontCellSpacing = 20
    static let bigFontCellsPerRow = 8
    static let bigFontGlyphSize = 19

    /// M_DrawBigCharacter: one glyph of the menus' big font, colour 0 left clear. The C writes straight into
    /// `vid.buffer` without clipping; here pixels off the canvas are left out.
    public mutating func drawBigCharacter(_ glyph: Int, x: Int, y: Int, font: IndexedImage) {
        let originX = (glyph % Self.bigFontCellsPerRow) * Self.bigFontCellSpacing
        let originY = glyph / Self.bigFontCellsPerRow * Self.bigFontCellSpacing
        for row in 0..<Self.bigFontGlyphSize where (0..<canvasHeight).contains(y + row) {
            for column in 0..<Self.bigFontGlyphSize where (0..<canvasWidth).contains(x + column) {
                let sourceX = originX + column
                let sourceY = originY + row
                guard sourceX < font.width, sourceY < font.height else { continue }
                let texel = font[sourceX, sourceY]
                if texel != 0 { plot(x + column, y + row, texel) }
            }
        }
    }
}
