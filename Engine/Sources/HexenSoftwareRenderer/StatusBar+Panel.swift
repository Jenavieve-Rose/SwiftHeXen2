// SPDX-License-Identifier: GPL-2.0-or-later
// The information panel and the full-screen readout follow Raven's Sbar.c (DrawLowerBar, DrawFullScreenInfo).
import HexenClient
import HexenFoundation

extension StatusBar {
    /// `ABILITIES_STR_INDEX`: each class's two ability names start here in `strings.txt`, counting from 0.
    static let abilitiesStringIndex = 400
    /// `FL_SPECIAL_ABILITY1` and `FL_SPECIAL_ABILITY2` in the player's flags.
    static let firstAbilityFlag = 1 << 22
    static let secondAbilityFlag = 1 << 23

    /// The ring fields, their pictures, their x and their health bars' right edge and cover.
    private static let rings: [(field: StatusField, picture: String, x: Int, base: Int, cover: String)] = [
        (.ringOfFlight, "ring_f", 6, 35, "rhlthcvr"), (.ringOfWaterBreathing, "ring_w", 44, 73, "rhlthcvr"),
        (.ringOfTurning, "ring_t", 81, 110, "rhlthcvr"), (.ringOfRegeneration, "ring_r", 119, 148, "rhlthcv2"),
    ]
    /// The armour fields, their pictures and where each picture and its `+n` go.
    private static let armor: [(field: StatusField, picture: String, x: Int, textX: Int)] = [
        (.helmet, "armor1", 164, 168), (.amulet, "armor2", 205, 208), (.breastplate, "armor3", 246, 249),
        (.bracer, "armor4", 285, 288),
    ]

    /// DrawLowerBar's class: `_cl_playerclass`, and 4 for one outside 1...5. The C comment says "default to
    /// demoness", but 4 is the Assassin; the port shows what C shows.
    var panelClass: Int {
        let number = Self.integer(hud.playerClass)
        return (1...5).contains(number) ? number : 4
    }

    /// DrawLowerBar: the panel's backdrop, statistics, abilities, portrait, armour, rings and puzzle pieces.
    mutating func drawLowerBar(into screen: inout IndexedFramebuffer) {
        drawPicture("gfx/btmbar1.lmp", x: 0, y: 46, into: &screen)
        drawPicture("gfx/btmbar2.lmp", x: 160, y: 46, into: &screen)
        drawSmallString(Self.classNames[panelClass - 1], x: 11, y: 48, into: &screen)
        let statistics: [(String, StatusField, Int, Int, Int)] = [
            ("int", .intelligence, 11, 33, 58), ("wis", .wisdom, 11, 33, 64), ("dex", .dexterity, 11, 33, 70),
            ("str", .strength, 58, 80, 58), ("lvl", .level, 58, 80, 64),
        ]
        for (label, field, labelX, valueX, y) in statistics {
            drawSmallString(label, x: labelX, y: y, into: &screen)
            drawSmallString(Self.zeroPadded(Self.integer(hud.status[field]), width: 2), x: valueX, y: y, into: &screen)
        }
        drawSmallString("exp", x: 58, y: 70, into: &screen)
        drawSmallString(Self.zeroPadded(Self.integer(hud.status[.experience]), width: 6), x: 80, y: 70, into: &screen)
        drawAbilities(into: &screen)
        drawPicture("gfx/cport\(panelClass).lmp", x: 134, y: 50, into: &screen)
        for piece in Self.armor where hud.status[piece.field] > 0 {
            drawPicture("gfx/\(piece.picture).lmp", x: piece.x, y: 115, into: &screen)
            drawSmallString("+\(Self.integer(hud.status[piece.field]))", x: piece.textX, y: 136, into: &screen)
        }
        drawRings(into: &screen)
        for (index, piece) in hud.status.puzzlePieces.filter({ !$0.isEmpty }).enumerated() {
            drawPicture("gfx/puzzle/\(piece).lmp", x: 194 + (index % 4) * 31, y: index < 4 ? 51 : 82, into: &screen)
        }
    }

    // The class's two abilities, each shown once its flag is set, when the string table reaches them.
    private mutating func drawAbilities(into screen: inout IndexedFramebuffer) {
        drawSmallString("abilities", x: 11, y: 79, into: &screen)
        let first = Self.abilitiesStringIndex + (panelClass - 1) * 2
        guard first + 1 < texts.stringCount else { return }
        let flags = Self.integer(hud.status[.flags])
        if flags & Self.firstAbilityFlag != 0, let text = texts.string(zeroBased: first) {
            drawSmallString(text, x: 8, y: 89, into: &screen)
        }
        if flags & Self.secondAbilityFlag != 0, let text = texts.string(zeroBased: first + 1) {
            drawSmallString(text, x: 8, y: 96, into: &screen)
        }
    }

    // Each ring worn, with a bar of its remaining strength, at most 100, sliding out from under its cover.
    private mutating func drawRings(into screen: inout IndexedFramebuffer) {
        for ring in Self.rings where hud.status[ring.field] > 0 {
            drawPicture("gfx/\(ring.picture).lmp", x: ring.x, y: 119, masked: true, into: &screen)
            let strength = min(Self.integer(hud.status[ring.field]), 100)
            let shown = Int(Int32(saturating: 26 * (Float(strength) / 100)))
            drawPicture("gfx/ringhlth.lmp", x: ring.base - shown, y: 142, into: &screen)
            drawPicture("gfx/\(ring.cover).lmp", x: ring.base, y: 142, into: &screen)
        }
    }

    /// DrawFullScreenInfo: with the bar hidden, the two manas, the health and the selected artifact float at
    /// the bottom left and right, 37 rows above the bar's top.
    mutating func drawFullScreenInformation(into screen: inout IndexedFramebuffer) {
        let y = Int(Int32(saturating: motion.barHeight - 37))
        drawPicture("gfx/bmmana.lmp", x: 3, y: y, into: &screen)
        drawPicture("gfx/gmmana.lmp", x: 3, y: y + 18, into: &screen)
        let maximum = Self.integer(hud.status[.maximumMana])
        for (field, row) in [(StatusField.blueMana, 6), (.greenMana, 24)] {
            let mana = min(max(Self.integer(hud.status[field]), 0), maximum)
            drawSmallString(Self.zeroPadded(mana, width: 3), x: 10, y: y + row, into: &screen)
        }
        drawNumber(Self.integer(hud.status[.health]), x: 38, y: y + 18, digits: 3, into: &screen)
        if let artifact = hud.inventory.selectedArtifact { drawArtifactIcon(artifact, x: 288, y: y + 7, into: &screen) }
    }
}
