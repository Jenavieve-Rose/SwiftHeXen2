// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import HexenAssets
import HexenFoundation
import HexenTestSupport
import Testing

/// T2.2: the colour tables, from synthetic bytes and from the retail packs.
@Suite("Colour tables")
struct TableTests {
    @Test("A tint table is read as rows of the colour drawn and columns of the colour beneath")
    func tintTable() throws {
        let bytes = Data((0..<TintTable.byteCount).map { UInt8(truncatingIfNeeded: ($0 >> 8) &* 3 &+ ($0 & 0xFF)) })
        let table = try TintTable(data: bytes, file: "tint.lmp")
        #expect(table.blend(2, over: 5) == 11)
        #expect(table.blend(255, over: 255) == UInt8(truncatingIfNeeded: 255 * 3 + 255))
        expectMalformed(file: "tint.lmp", section: "tint table") {
            try TintTable(data: bytes.dropLast(), file: "tint.lmp")
        }
    }

    /// A `player.lmp` whose byte at row `r`, column `c` is `(r * 7 + c) % 254`, so no colour row byte is 255,
    /// with masks that claim chosen columns of each class block.
    private static func classColorFile() -> Data {
        let rowCount = 42
        var bytes = (0..<rowCount * 256).map { UInt8(($0 / 256 * 7 + $0 % 256) % 254) }
        for block in 0..<3 {
            let topMask = 256 * (1 + block * 14)
            let bottomMask = topMask + 256
            for column in 0..<256 {
                bytes[topMask + column] = column < 16 ? 0 : 255
                bytes[bottomMask + column] = (8..<32).contains(column) ? 0 : 255
            }
        }
        return Data(bytes)
    }

    @Test("Class colours remap the top and bottom ranges, the bottom winning where both claim an index")
    func classColors() throws {
        let colors = try ClassColorTranslation(data: Self.classColorFile())
        func colorRowByte(block: Int, choice: Int, column: Int) -> UInt8 {
            UInt8(((1 + block * 14 + 1 + choice) * 7 + column) % 254)
        }
        let crusader = colors.remapping(for: .crusader, top: 3, bottom: 10)
        #expect(crusader[0] == colorRowByte(block: 0, choice: 3, column: 0))
        #expect(crusader[8] == colorRowByte(block: 0, choice: 10, column: 8), "The bottom colour is applied second")
        #expect(crusader[31] == colorRowByte(block: 0, choice: 10, column: 31))
        #expect(crusader[32] == 32)
        let necromancer = colors.remapping(for: .necromancer, top: 1, bottom: 0)
        #expect(necromancer[0] == colorRowByte(block: 1, choice: 1, column: 0))
        #expect(necromancer[20] == 20, "Choice 0 leaves the bottom alone")
        for sharedBlock: PlayerClass in [.paladin, .assassin, .demoness] {
            #expect(
                colors.remapping(for: sharedBlock, top: 5, bottom: 6)
                    == colors.remapping(for: .paladin, top: 5, bottom: 6))
        }
        #expect(colors.remapping(for: .paladin, top: 11, bottom: 0) == (0...255).map(UInt8.init), "Above 10 is none")
        expectMalformed(file: ClassColorTranslation.path) { try ClassColorTranslation(data: Data(count: 256 * 40)) }
    }

    @Test("The inverse palette, the console font and the big font's kerning have fixed sizes")
    func fixedSizeTables() throws {
        let inverse = try InversePalette(data: Data((0..<InversePalette.byteCount).map { UInt8($0 & 0xFF) }))
        #expect(inverse.nearestIndex(to: SIMD3(255, 255, 255)) == 0xFF)
        #expect(inverse.nearestIndex(to: SIMD3(0, 0, 4)) == 1)
        expectMalformed(file: InversePalette.path) { try InversePalette(data: Data(count: 10)) }

        let font = try ConsoleFont(data: Data(count: 256 * 128))
        #expect(font.sheet.width == 256 && font.sheet.height == 128)
        #expect(ConsoleFont.origin(ofCharacter: 33) == SIMD2(8, 8))
        #expect(ConsoleFont.origin(ofCharacter: 511) == SIMD2(248, 120))
        #expect(ConsoleFont.origin(ofCharacter: 512) == nil)
        expectMalformed(file: ConsoleFont.path) { try ConsoleFont(data: Data(count: 128 * 128)) }

        var kerning = Data((0..<729).map { UInt8($0 % 20) })
        kerning[2 * 27 + 15] = 0xFE
        let big = try BigFontKerning(data: kerning)
        #expect(big.advance(from: 2, to: 15) == 1, "C then P: -2 from the table and three more")
        #expect(big.advance(from: 0, to: 1) == 1)
        #expect(big.advance(from: 0, to: 27) == nil)
        expectMalformed(file: BigFontKerning.path) { try BigFontKerning(data: kerning.dropLast()) }
    }

    @Test("Retail colour tables decode", .tags(.retailData), .enabled(if: RetailData.isAvailable))
    func retailTables() throws {
        let assets = try GameAssets(directory: try #require(RetailData.directory))
        #expect(assets.palette[0] == SIMD3(0, 0, 0))
        #expect(assets.colormap.shade(0, lightLevel: 63) != nil)
        let particles = try assets.tintTable(at: TintTable.particlePath)
        let surfaces = try assets.tintTable(at: TintTable.surfacePath)
        #expect(particles != surfaces)
        let colors = try assets.classColorTranslation()
        for playerClass in PlayerClass.allCases {
            let remapped = colors.remapping(for: playerClass, top: 2, bottom: 7)
            #expect(remapped.count == 256)
            #expect(remapped != (0...255).map(UInt8.init), "\(playerClass)'s skin takes the chosen colours")
            #expect(colors.remapping(for: playerClass, top: 0, bottom: 0) == (0...255).map(UInt8.init))
        }
        #expect(try assets.consoleFont().sheet.pixels.contains { $0 != 0 })
        #expect(try assets.bigFontKerning().advance(from: 0, to: 0) != nil)
        _ = try assets.inversePalette()
    }
}
