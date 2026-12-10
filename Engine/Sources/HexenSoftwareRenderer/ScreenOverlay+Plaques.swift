// SPDX-License-Identifier: GPL-2.0-or-later
// Plaques follow Raven's Screen.c (Plaque_Draw, Info_Plaque_Draw, Bottom_Plaque_Draw, UpdateInfoMessage),
// Cl_parse.c (CL_Plaque) and Menu.c (M_DrawTextBox2, M_DrawTransPic, M_DrawTransPic2).
import HexenAssets
import HexenClient

extension ScreenOverlay {
    /// `PLAQUE_WIDTH`: the plaque's text width in characters.
    static let plaqueWidth = 26

    /// CL_Plaque: string `index - 1` of `strings.txt` (counting from 0), when the index is in range and the
    /// string is not empty.
    func plaqueText(_ hud: HUDState) -> [UInt8]? {
        guard hud.plaque > 0, hud.plaque <= pictures.texts.stringCount,
            let text = pictures.texts.string(zeroBased: hud.plaque - 1), !text.isEmpty
        else { return nil }
        return StatusBar.bytes(text)
    }

    /// Plaque_Draw (`svc_plaque`): a text box centred on the screen around the lines, 26 characters wide.
    mutating func drawPlaque(_ text: [UInt8], hud: HUDState, into framebuffer: inout IndexedFramebuffer) {
        guard consoleLines(hud, screenHeight: framebuffer.canvasHeight) != framebuffer.canvasHeight else { return }
        state.hasDrawnPlaque = true
        let lines = Self.textLines(text, width: Self.plaqueWidth)
        let top = ((25 - lines.count) * 8) / 2
        drawTextBox(x: 32, y: top - 16, width: Self.plaqueWidth + 4, lines: lines.count + 2, into: &framebuffer)
        printCentred(text, lines: lines, top: top, into: &framebuffer)
    }

    /// Info_Plaque_Draw (`+infoplaque`): the objectives, 30 characters wide, at most 26 lines.
    mutating func drawObjectivesPlaque(_ hud: HUDState, into framebuffer: inout IndexedFramebuffer) {
        guard consoleLines(hud, screenHeight: framebuffer.canvasHeight) != framebuffer.canvasHeight else { return }
        let text = StatusBar.bytes(objectivesMessage(masks: hud.status.objectiveMasks))
        state.hasDrawnPlaque = true
        let lines = Array(Self.textLines(text, width: Self.plaqueWidth + 4).prefix(Self.centerLineLimit - 1))
        let top = ((25 - lines.count) * 8) / 2
        drawTextBox(x: 15, y: top - 16, width: Self.plaqueWidth + 8, lines: lines.count + 2, into: &framebuffer)
        printCentred(text, lines: lines, top: top, into: &framebuffer)
    }

    /// UpdateInfoMessage: "Objectives:" and, after `@@`, each objective whose bit is set, the first mask's 32
    /// then the second's. C's buffer holds 1,024 characters; the port keeps every line. An objective past the
    /// end of `infolist.txt` is left out, where C reads past its index.
    func objectivesMessage(masks: [UInt32]) -> String {
        var message = "Objectives:"
        guard let objectives = pictures.texts.objectives else { return message }
        for (word, mask) in masks.enumerated() {
            for bit in 0..<32 where mask & (1 << UInt32(bit)) != 0 {
                if let line = objectives.objective(word * 32 + bit) { message += "@@" + line }
            }
        }
        return message
    }

    /// Bottom_Plaque_Draw: the intro's subtitles, in a box at the bottom of the screen, in M_Print's letters.
    mutating func drawBottomPlaque(_ text: [UInt8], into framebuffer: inout IndexedFramebuffer) {
        guard !text.isEmpty else { return }
        state.hasDrawnPlaque = true
        let lines = Self.textLines(text, width: Self.plaqueWidth)
        var y = ((framebuffer.canvasHeight / 8) - lines.count - 2) * 8
        drawTextBox(
            x: 32, y: y - 16, width: 30, lines: lines.count + 2, centredVertically: false, into: &framebuffer)
        for line in lines {
            print(text[line], x: ((40 - line.count) * 8) / 2, y: y, centredVertically: false, into: &framebuffer)
            y += 8
        }
    }

    /// M_DrawTextBox2: the `box_*` pictures around `width` by `lines` characters, see-through, centred across
    /// the screen and, unless it is the bottom plaque, down it.
    mutating func drawTextBox(
        x: Int, y: Int, width: Int, lines: Int, centredVertically: Bool = true,
        into framebuffer: inout IndexedFramebuffer
    ) {
        let left = (framebuffer.canvasWidth - 320) >> 1
        let top = centredVertically ? (framebuffer.canvasHeight - 200) >> 1 : 0
        func draw(_ name: String, _ x: Int, _ y: Int) {
            if let picture = pictures.picture(at: "gfx/\(name).lmp") {
                framebuffer.drawMaskedPicture(picture, x: x + left, y: y + top)
            }
        }
        func column(_ x: Int, top: String, middle: (Int) -> String, bottom: String) {
            draw(top, x, y)
            for line in 0..<lines { draw(middle(line), x, y + 8 * (line + 1)) }
            draw(bottom, x, y + 8 * (lines + 1))
        }
        column(x, top: "box_tl", middle: { _ in "box_ml" }, bottom: "box_bl")
        var columnX = x + 8
        var remaining = width
        while remaining > 0 {
            column(columnX, top: "box_tm", middle: { $0 >= 1 ? "box_mm2" : "box_mm" }, bottom: "box_bm")
            remaining -= 2
            columnX += 16
        }
        column(columnX, top: "box_tr", middle: { _ in "box_mr" }, bottom: "box_br")
    }
}
