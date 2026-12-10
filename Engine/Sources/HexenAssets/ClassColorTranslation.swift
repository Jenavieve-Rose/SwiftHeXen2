// SPDX-License-Identifier: GPL-2.0-or-later
// Layout and use from Raven's HeXen II Cl_parse.c (color_offsets, CL_NewTranslation) and Menu.c
// (M_BuildTranslationTable).
import Foundation
import HexenFoundation

/// `gfx/player.lmp`: how each class's skin takes the player's chosen top and bottom colours.
///
/// The file is rows of 256 bytes. After an unused first row, each class's block holds a top mask, a bottom
/// mask and ten colour rows; a mask entry of 255 leaves that palette index alone. The Crusader, the
/// Necromancer and the other three classes use the three blocks, 14 rows apart (`color_offsets`).
public struct ClassColorTranslation: Sendable, Equatable {
    public static let path = "gfx/player.lmp"
    /// The number of colours a player may choose, 1 to 10; 0 keeps the skin's own.
    public static let colorChoiceCount = 10
    static let rowLength = Palette.colorCount
    static let rowsPerBlock = 14
    static let usedRowsPerBlock = 2 + colorChoiceCount
    static let blockCount = 3
    /// A mask entry that leaves the palette index untranslated.
    static let untouched: UInt8 = 255

    private let bytes: [UInt8]

    public init(data: Data, file: String = Self.path) throws {
        let reader = BinaryReader(data, file: file, section: "class colours")
        let lastBlockEnd = Self.rowLength * (1 + (Self.blockCount - 1) * Self.rowsPerBlock + Self.usedRowsPerBlock)
        try reader.require(
            data.count >= lastBlockEnd && data.count.isMultiple(of: Self.rowLength), "expected rows of 256 bytes")
        bytes = Array(data)
    }

    /// The block each class reads (`color_offsets` divided by 14 rows).
    static func block(for playerClass: PlayerClass) -> Int {
        switch playerClass {
        case .crusader: 0
        case .necromancer: 1
        case .paladin, .assassin, .demoness: 2
        }
    }

    /// The 256-entry remapping `M_BuildTranslationTable` builds for a class and a pair of colour choices.
    ///
    /// A choice outside 1…10 leaves its half of the skin alone, as the C clamps it to 0. Where both masks
    /// claim an index, the bottom colour wins, because it is applied second.
    public func remapping(for playerClass: PlayerClass, top: Int, bottom: Int) -> [UInt8] {
        let blockStart = Self.rowLength * (1 + Self.block(for: playerClass) * Self.rowsPerBlock)
        let topMask = blockStart
        let bottomMask = blockStart + Self.rowLength
        func colorRow(_ choice: Int) -> Int? {
            guard (1...Self.colorChoiceCount).contains(choice) else { return nil }
            return blockStart + Self.rowLength * (1 + choice)
        }
        let topRow = colorRow(top)
        let bottomRow = colorRow(bottom)
        return (0..<Self.rowLength).map { index in
            var mapped = UInt8(index)
            if let topRow, bytes[topMask + index] != Self.untouched { mapped = bytes[topRow + index] }
            if let bottomRow, bytes[bottomMask + index] != Self.untouched { mapped = bytes[bottomRow + index] }
            return mapped
        }
    }

    /// Sbar.c's FindColor: the two colours a scoreboard row is filled with. Each is the colour (or, for a choice
    /// of 0, the skin index) at the last palette index its mask claims, as the C loop keeps overwriting it. A
    /// choice above 10 counts as 0. `nil` when a mask claims no index, where C leaves the colour unset.
    public func scoreboardColors(for playerClass: PlayerClass, top: Int, bottom: Int) -> (top: UInt8, bottom: UInt8)? {
        let blockStart = Self.rowLength * (1 + Self.block(for: playerClass) * Self.rowsPerBlock)
        func color(mask: Int, choice: Int) -> UInt8? {
            let choice = choice > Self.colorChoiceCount ? 0 : choice
            guard let index = (0..<Self.rowLength).last(where: { bytes[mask + $0] != Self.untouched }) else {
                return nil
            }
            return choice >= 1 ? bytes[blockStart + Self.rowLength * (1 + choice) + index] : bytes[mask + index]
        }
        guard let first = color(mask: blockStart, choice: top),
            let second = color(mask: blockStart + Self.rowLength, choice: bottom)
        else { return nil }
        return (first, second)
    }
}
