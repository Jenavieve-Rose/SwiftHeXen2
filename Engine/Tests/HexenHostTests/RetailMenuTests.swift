// SPDX-License-Identifier: GPL-2.0-or-later
// HeXen II's menus with the retail pictures: hexen.rc's `menu_main` opens a main menu the player can see (closing
// design doc D-31), drawn in the big font with `gfx/menu/fontsize.lmp`'s kerning (Menu.c, M_BuildBigCharWidth).
// The finished screens are compared with the C engine's by Reference/verify_menus.py.
import Foundation
import HexenAssets
import HexenClient
import HexenFoundation
import HexenTestSupport
import Testing

@testable import HexenHost

@Suite("Retail menus", .tags(.retailData), .enabled(if: RetailData.isAvailable))
struct RetailMenuTests {
    @Test("hexen.rc opens the real main menu: its title, plaque and kerned big-font items")
    func startupMenu() throws {
        let assets = try GameAssets(directory: try #require(RetailData.directory))
        var session = try GameSession(assets: assets)
        session.start(scripts: PackedScripts(files: assets.files))
        for _ in 0..<10 { session.advance(by: 0.05) }
        let menu = session.displayHUD.screen.menu
        #expect(
            menu.contains {
                if case .slidingPicture("gfx/menu/title0.lmp", nil, _) = $0 { true } else { false }
            })
        let glyphs = menu.compactMap { step -> (Int, Int)? in
            if case .bigCharacter(let glyph, let x, 60) = step { (glyph, x) } else { nil }
        }
        // "SINGLE PLAYER": twelve letters, kerned closer than the font's 20-pixel cells.
        #expect(glyphs.map(\.0) == "SINGLEPLAYER".utf8.map { Int($0) - 65 })
        #expect(glyphs.first?.1 == 72)
        #expect(try #require(glyphs.last?.1) < 72 + 12 * 20)
    }
}
