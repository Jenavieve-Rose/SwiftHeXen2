// SPDX-License-Identifier: GPL-2.0-or-later
// HeXen II's status bar follows Raven's Sbar.c (SB_Draw, Sbar_DrawPic, Sbar_DrawTransPic, Sbar_DrawSmallString,
// Sbar_itoa, Sbar_DrawNum). Nothing of Quake's bar survives in it. C redraws the bar only when something changed;
// the pixels are the same as drawing it every frame.
import HexenAssets
import HexenClient
import HexenFoundation

/// Draws the bar, its information panel, the inventory row and the active rings and artifacts.
struct StatusBar {
    /// The bar's background pictures, which the translucent HUD style shows see-through.
    static let backgrounds: Set<String> = [
        "gfx/topbar1.lmp", "gfx/topbar2.lmp", "gfx/btmbar1.lmp", "gfx/btmbar2.lmp",
    ]
    /// `ClassNames` (Menu.c).
    static let classNames = ["Paladin", "Crusader", "Necromancer", "Assassin", "Demoness"]

    var pictures: PictureLibrary
    let hud: HUDState
    let motion: StatusBarMotion
    /// The screen's size in canvas pixels (`vid.width`, `vid.height`).
    let screenWidth: Int
    let screenHeight: Int
    /// Draw the background pictures; see `OverlayLayout.drawsBarBackgrounds`.
    var drawsBackgrounds = true

    /// Sbar_DrawPic's origin: the bar is centred across and stands `(int)BarHeight` rows above the bottom.
    var left: Int { (screenWidth - 320) >> 1 }
    var top: Int { screenHeight - Int(motion.barHeight) }
    var texts: ScreenTexts { pictures.texts }

    /// SB_Draw, after the bar has moved: the top bar, the panel when it shows, then the selected artifact.
    mutating func draw(into screen: inout IndexedFramebuffer) {
        if motion.barHeight < 0 { drawFullScreenInformation(into: &screen) }
        drawPicture("gfx/topbar1.lmp", x: 0, y: 0, into: &screen)
        drawPicture("gfx/topbar2.lmp", x: 160, y: 0, into: &screen)
        drawPicture("gfx/topbumpl.lmp", x: 0, y: -23, masked: true, into: &screen)
        drawPicture("gfx/topbumpm.lmp", x: 138, y: -8, masked: true, into: &screen)
        drawPicture("gfx/topbumpr.lmp", x: 269, y: -23, masked: true, into: &screen)
        drawMana(.blueMana, textX: 201, gaugeX: 190, gauge: "bmana", into: &screen)
        drawMana(.greenMana, textX: 243, gaugeX: 232, gauge: "gmana", into: &screen)
        drawNumber(max(Self.integer(hud.status[.health]), -99), x: 58, y: 14, digits: 3, into: &screen)
        let chain = Int(Int32(saturating: motion.chainPosition))
        drawPicture("gfx/hpchain.lmp", x: 45 + (chain & 7), y: 38, masked: true, into: &screen)
        drawPicture("gfx/hpgem.lmp", x: 45 + chain, y: 36, masked: true, into: &screen)
        drawPicture("gfx/chnlcov.lmp", x: 43, y: 36, into: &screen)
        drawPicture("gfx/chnrcov.lmp", x: 267, y: 36, into: &screen)
        drawNumber(hud.status.armorClass(playerClass: hud.playerClass), x: 105, y: 14, digits: 2, into: &screen)
        if motion.barHeight > StatusBarControls.topHeight { drawLowerBar(into: &screen) }
        if let artifact = hud.inventory.selectedArtifact {
            drawArtifactIcon(artifact, x: 144, y: 3, into: &screen)
        }
        drawInventoryRow(into: &screen)
        let ringCount = drawActiveRings(into: &screen)
        drawActiveArtifacts(besideRings: ringCount > 0, into: &screen)
        drawScoreOverlays(into: &screen)
    }

    // The mana count, `%03d` clamped to 0...max_mana, and its gauge, which rises with the mana.
    private mutating func drawMana(
        _ field: StatusField, textX: Int, gaugeX: Int, gauge: String, into screen: inout IndexedFramebuffer
    ) {
        let maximum = Self.integer(hud.status[.maximumMana])
        let mana = min(max(Self.integer(hud.status[field]), 0), maximum)
        drawSmallString(Self.zeroPadded(mana, width: 3), x: textX, y: 22, into: &screen)
        guard mana != 0 else { return }
        let rise = Int(Int32(saturating: Double(mana) * 18.0 / Double(maximum) + 0.5))
        drawPicture("gfx/\(gauge).lmp", x: gaugeX, y: 26 - rise, into: &screen)
        drawPicture("gfx/\(gauge)cov.lmp", x: gaugeX, y: 27, into: &screen)
    }

    /// Sbar_DrawPic and Sbar_DrawTransPic: a picture relative to the bar, cut off at the screen's top and
    /// bottom (Draw_PicCropped, Draw_TransPicCropped).
    mutating func drawPicture(
        _ path: String, x: Int, y: Int, masked: Bool = false, into screen: inout IndexedFramebuffer
    ) {
        guard drawsBackgrounds || !Self.backgrounds.contains(path), let image = pictures.picture(at: path) else {
            return
        }
        screen.drawCroppedPicture(image, x: x + left, y: y + top, masked: masked)
    }

    /// Sbar_DrawSmallString.
    func drawSmallString(_ text: String, x: Int, y: Int, into screen: inout IndexedFramebuffer) {
        screen.drawSmallString(Self.bytes(text), x: x + left, y: y + top, font: pictures.smallCharacters)
    }

    /// Sbar_DrawNum: the number's last `digits` characters, a shorter one centred by half the missing width,
    /// 13 pixels a digit, drawn see-through from `num_0`…`num_9` and `num_minus`.
    func drawNumber(_ number: Int, x: Int, y: Int, digits: Int, into screen: inout IndexedFramebuffer) {
        let text = Array(String(number).utf8)
        var column = x + (text.count < digits ? ((digits - text.count) * 13) / 2 : 0)
        for character in text.suffix(digits) {
            let name = character == UInt8(ascii: "-") ? "num_minus" : "num_\(character - UInt8(ascii: "0"))"
            if let image = pictures.wadPicture(name) {
                screen.drawCroppedPicture(image, x: column + left, y: y + top, masked: true)
            }
            column += 13
        }
    }

    /// A C float field read into an `int`.
    static func integer(_ value: Float) -> Int { Int(Int32(saturating: value)) }

    /// `sprintf ("%0*d")`.
    static func zeroPadded(_ value: Int, width: Int) -> String {
        let digits = String(abs(value))
        let padding = String(repeating: "0", count: max(width - digits.count - (value < 0 ? 1 : 0), 0))
        return (value < 0 ? "-" : "") + padding + digits
    }

    /// HeXen II's text is single bytes; the tables keep each byte as one Latin-1 character.
    static func bytes(_ text: String) -> [UInt8] {
        text.unicodeScalars.map { UInt8(truncatingIfNeeded: $0.value) }
    }
}
