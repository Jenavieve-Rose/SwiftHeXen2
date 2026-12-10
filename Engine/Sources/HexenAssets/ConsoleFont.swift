// SPDX-License-Identifier: GPL-2.0-or-later
// From Raven's HeXen II DRAW.C (Draw_Init, Draw_Character).
import Foundation
import HexenFoundation

/// `gfx/menu/conchars.lmp`: the console font, a raw 256 × 128 sheet of 512 characters of 8 × 8 pixels.
///
/// WinQuake's font was a 128 × 128 WAD lump of 256 characters; HeXen II's doubles the count so that
/// characters 256–511 can be drawn in a second colour. The file has no size header. Index 0 is transparent.
public struct ConsoleFont: Sendable, Equatable {
    public static let path = "gfx/menu/conchars.lmp"
    public static let characterSize = 8
    public static let columns = 32
    public static let characterCount = 512
    public static let sheetWidth = columns * characterSize
    public static let sheetHeight = characterCount / columns * characterSize

    public let sheet: IndexedImage

    public init(data: Data, file: String = Self.path) throws {
        let reader = BinaryReader(data, file: file, section: "console font")
        try reader.require(data.count == Self.sheetWidth * Self.sheetHeight, "expected a raw 256 × 128 sheet")
        sheet = IndexedImage(width: Self.sheetWidth, height: Self.sheetHeight, pixels: Array(data))
    }

    /// The top-left pixel of a character in the sheet, or `nil` beyond the 512 characters.
    /// `Draw_Character` keeps only the low nine bits of the character number before this lookup.
    public static func origin(ofCharacter character: Int) -> SIMD2<Int>? {
        guard (0..<characterCount).contains(character) else { return nil }
        return SIMD2(character % columns, character / columns) &* characterSize
    }
}
