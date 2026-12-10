// SPDX-License-Identifier: GPL-2.0-or-later
// Follows id Software's WinQuake menu.c (M_Draw, M_DrawPic, M_DrawTransPic, M_DrawCharacter) and draw.c
// (Draw_ConsoleBackground), and Raven's HeXen II DRAW.C (Draw_FadeScreen, Draw_TransPicCropped) and Menu.c
// (ScrollTitle, M_DrawBigCharacter).
import HexenAssets
import HexenClient

extension ScreenOverlay {
    /// The menus' big font: 27 glyphs in cells 20 pixels apart, eight to a row (`M_DrawBigCharacter`).
    static let bigFont = "gfx/menu/bigfont.lmp"

    /// M_Draw: the menu goes over everything else, last.
    /// Menus are laid out on 320 by 200 and centred across a wider screen (`(vid.width - 320) >> 1`).
    mutating func drawMenu(_ menu: [MenuDrawing], into framebuffer: inout IndexedFramebuffer) {
        let dx = (framebuffer.canvasWidth - 320) >> 1
        let dy = layout.centresMenusVertically ? (framebuffer.canvasHeight - 200) >> 1 : 0
        for step in menu {
            switch step {
            case .fadeScreen:
                framebuffer.fadeScreen(table: blendTable, random: &state.fadeRandom)
            case .consoleBackground:
                if let background = pictures.loadedPicture(at: PictureLibrary.consoleBackground) {
                    framebuffer.drawConsoleBackground(background, lines: framebuffer.canvasHeight)
                }
            case .picture(let path, let x, let y):
                if let picture = pictures.picture(at: path) { framebuffer.drawPicture(picture, x: x + dx, y: y + dy) }
            case .maskedPicture(let path, let x, let y):
                if let picture = pictures.picture(at: path) {
                    framebuffer.drawMaskedPicture(picture, x: x + dx, y: y + dy)
                }
            case .slidingPicture(let path, let x, let shown):
                if let picture = pictures.picture(at: path) {
                    // ScrollTitle: `finaly = ((float)p->height * TitlePercent) - p->height`, kept as an int.
                    let height = Float(picture.height)
                    let y = Int(height * shown - height)
                    let left = x ?? (320 - picture.width) / 2
                    framebuffer.drawCroppedPicture(picture, x: left + dx, y: y + dy, masked: true)
                }
            case .character(let glyph, let x, let y):
                framebuffer.drawGlyph(glyph, x: x + dx, y: y + dy, sheet: pictures.characters)
            case .bigCharacter(let glyph, let x, let y):
                if let font = pictures.picture(at: Self.bigFont) {
                    framebuffer.drawBigCharacter(glyph, x: x + dx, y: y + dy, font: font)
                }
            }
        }
    }
}
