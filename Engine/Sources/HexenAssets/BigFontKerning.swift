// SPDX-License-Identifier: GPL-2.0-or-later
// From Raven's HeXen II Menu.c (BigCharWidth, M_BuildBigCharWidth, M_DrawBigCharacter).
import Foundation
import HexenFoundation

/// `gfx/menu/fontsize.lmp`: how far the menu's big font advances between each pair of its 27 letters.
///
/// Raven built the table offline from `gfx/menu/bigfont.lmp` and shipped it as 27 × 27 signed bytes.
public struct BigFontKerning: Sendable, Equatable {
    public static let path = "gfx/menu/fontsize.lmp"
    /// `A` to `Z` and one more glyph.
    public static let glyphCount = 27

    /// Row-major: `advances[first * 27 + next]`.
    public let advances: [Int8]

    public init(data: Data, file: String = Self.path) throws {
        let reader = BinaryReader(data, file: file, section: "big font kerning")
        try reader.require(data.count == Self.glyphCount * Self.glyphCount, "expected 27 × 27 bytes")
        advances = data.map { Int8(bitPattern: $0) }
    }

    /// The advance after glyph `first` when `next` follows, or `nil` when `next` is not a glyph, where the C
    /// returns 0. The pair `C`, `P` gets three more pixels (`M_DrawBigCharacter`).
    public func advance(from first: Int, to next: Int) -> Int? {
        let glyphs = 0..<Self.glyphCount
        guard glyphs.contains(first), glyphs.contains(next) else { return nil }
        let extra = first == Self.glyph(UInt8(ascii: "C")) && next == Self.glyph(UInt8(ascii: "P")) ? 3 : 0
        return Int(advances[first * Self.glyphCount + next]) + extra
    }

    private static func glyph(_ letter: UInt8) -> Int { Int(letter - UInt8(ascii: "A")) }
}
