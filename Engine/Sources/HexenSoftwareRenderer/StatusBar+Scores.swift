// SPDX-License-Identifier: GPL-2.0-or-later
// The overlays `+showdm` and `dm_mode` bring up follow Raven's Sbar.c (Sbar_SortFrags, FindColor,
// Sbar_DeathmatchOverlay, Sbar_NormalOverlay, Sbar_SmallDeathmatchOverlay, FindName) and Menu.c's helpers.
import Foundation
import HexenAssets
import HexenClient
import HexenFoundation

extension StatusBar {
    /// `GAME_DEATHMATCH`.
    static let deathmatch = 1
    /// Glyphs: the king of the hill's crown and the arrow at your own row.
    private static let crownGlyph = 130
    private static let ownRowGlyph = 12

    /// SB_Draw's last step: with `+showdm` the scores in deathmatch, otherwise the puzzle pieces; without it, the
    /// small scores in deathmatch when `dm_mode` is set.
    mutating func drawScoreOverlays(into screen: inout IndexedFramebuffer) {
        if hud.statusBar.showsScores {
            if hud.gameType == Self.deathmatch {
                drawDeathmatchOverlay(into: &screen)
            } else {
                drawPuzzleOverlay(into: &screen)
            }
        } else if hud.gameType == Self.deathmatch, hud.deathmatchMode != 0 {
            drawSmallDeathmatchOverlay(into: &screen)
        }
    }

    /// Sbar_SortFrags: the named players, most frags first, by a bubble sort that keeps ties in slot order.
    var sortedPlayers: [Int] {
        var order = hud.scores.indices.filter { !hud.scores[$0].name.isEmpty }
        for pass in 0..<order.count {
            for index in 0..<max(order.count - 1 - pass, 0)
            where hud.scores[order[index]].frags < hud.scores[order[index + 1]].frags {
                order.swapAt(index, index + 1)
            }
        }
        return order
    }

    /// FindColor: a player's top and bottom colours through their class's translation; 0 and 0 before the
    /// class is known, and 0 where C would leave the colour unset.
    func scoreColors(_ slot: Int) -> (top: UInt8, bottom: UInt8) {
        let score = hud.scores[slot]
        guard let playerClass = PlayerClass(rawValue: score.playerClass),
            let colors = texts.playerColors?.scoreboardColors(
                for: playerClass, top: (score.colors & 0xF0) >> 4, bottom: score.colors & 15)
        else { return (0, 0) }
        return colors
    }

    /// Sbar_DeathmatchOverlay (also the deathmatch intermission): `title8`, then a row per player from y 62.
    mutating func drawDeathmatchOverlay(into screen: inout IndexedFramebuffer) {
        if let title = pictures.picture(at: "gfx/menu/title8.lmp") {
            screen.drawMaskedPicture(title, x: (320 - title.width) / 2 + left, y: 0)
        }
        let x = 80 + left
        var y = 62
        for slot in sortedPlayers {
            guard y + 10 < screenHeight else { break }
            let (topColor, bottomColor) = scoreColors(slot)
            screen.fill(x: x, y: y, width: 40, height: 4, color: topColor)
            screen.fill(x: x, y: y + 4, width: 40, height: 4, color: bottomColor)
            if slot == hud.kingOfHill { drawGlyph(Self.crownGlyph, x: x - 12, y: y - 1, into: &screen) }
            for (index, character) in Self.frags(hud.scores[slot].frags).enumerated() {
                drawGlyph(Int(character), x: x + 8 + index * 8, y: y - 1, into: &screen)
            }
            if slot == hud.viewEntity - 1 { drawGlyph(Self.ownRowGlyph, x: x - 8, y: y - 1, into: &screen) }
            screen.drawString(Self.bytes(hud.scores[slot].name), x: x + 64, y: y, sheet: pictures.characters)
            y += 10
        }
    }

    /// Sbar_SmallDeathmatchOverlay: `dm_mode` 1 lists eight players down the left from y 46; 2 lists four along
    /// the bar's top, only while the bar is at its top height. Your own row is in the second glyph set.
    mutating func drawSmallDeathmatchOverlay(into screen: inout IndexedFramebuffer) {
        let isAlongBar = hud.deathmatchMode == 2
        if isAlongBar, motion.barHeight != StatusBarControls.topHeight { return }
        // C leaves `y` unset for any other mode; the port starts it as mode 1 does.
        var y = isAlongBar ? screenHeight - Int(StatusBarControls.topHeight) : 46
        for slot in sortedPlayers.prefix(isAlongBar ? 4 : 8) {
            let (topColor, bottomColor) = scoreColors(slot)
            screen.fill(x: 10, y: y, width: 28, height: 4, color: topColor)
            screen.fill(x: 10, y: y + 4, width: 28, height: 4, color: bottomColor)
            let offset = slot == hud.viewEntity - 1 ? 256 : 0
            for (index, character) in Self.frags(hud.scores[slot].frags).enumerated() {
                drawGlyph(Int(character) + offset, x: 12 + index * 8, y: y - 1, into: &screen)
            }
            if slot == hud.kingOfHill { drawGlyph(Self.crownGlyph, x: 40, y: y - 1, into: &screen) }
            y += 10
        }
    }

    /// Sbar_NormalOverlay: the puzzle pieces held, four down the left with their names beside them and the rest
    /// down the right with their names under them, 32 rows apart from y 40.
    mutating func drawPuzzleOverlay(into screen: inout IndexedFramebuffer) {
        var y = 40
        for (index, piece) in hud.status.puzzlePieces.filter({ !$0.isEmpty }).enumerated() {
            if index == 4 { y = 40 }
            let name = Self.bytes(texts.puzzleNames?.displayName(of: piece) ?? PuzzleNames.unknownName)
            let image = pictures.picture(at: "gfx/puzzle/\(piece).lmp")
            if index < 4 {
                if let image { screen.drawPicture(image, x: 10 + left, y: y) }
                printWhite(name, x: 45 + left, y: y, into: &screen)
            } else {
                if let image { screen.drawPicture(image, x: 278 + left, y: y) }
                printWhite(name, x: 278 - 3 - name.count * 8 + left, y: 18 + y, into: &screen)
            }
            y += 32
        }
    }

    /// `sprintf ("%3i")` of a frag count, as bytes.
    private static func frags(_ count: Int) -> [UInt8] {
        Array(String(format: "%3i", Int32(truncatingIfNeeded: count)).utf8.prefix(3))
    }

    /// M_PrintWhite: each byte as its own glyph, unsigned.
    private func printWhite(_ text: [UInt8], x: Int, y: Int, into screen: inout IndexedFramebuffer) {
        for (index, character) in text.enumerated() { drawGlyph(Int(character), x: x + index * 8, y: y, into: &screen) }
    }

    private func drawGlyph(_ glyph: Int, x: Int, y: Int, into screen: inout IndexedFramebuffer) {
        screen.drawGlyph(glyph, x: x, y: y, sheet: pictures.characters)
    }
}
