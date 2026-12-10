// SPDX-License-Identifier: GPL-2.0-or-later
// Centred messages follow Raven's HeXen II SCREEN.C (SCR_CheckDrawCenterString, SCR_DrawCenterString,
// FindTextBreaks) and MENU.C (M_Print2).
import HexenClient

extension ScreenOverlay {
    /// FindTextBreaks: the widest a centred line gets, in characters.
    static let centerLineWidth = 38
    /// `MAXLINES`: lines past this are dropped.
    static let centerLineLimit = 27

    /// SCR_CheckDrawCenterString: the message stays `scr_centertime` seconds, or through an intermission. HeXen II
    /// computes the finale's typing count but never uses it, so the whole message shows at once.
    mutating func drawCenterText(_ hud: HUDState, frameTime: Double, into framebuffer: inout IndexedFramebuffer) {
        state.centerTimeRemaining = Float(Double(state.centerTimeRemaining) - frameTime)
        guard state.centerTimeRemaining > 0 || hud.intermission != 0 else { return }
        drawCenterMessage(hud.centerText.unicodeScalars.map { UInt8(truncatingIfNeeded: $0.value) }, into: &framebuffer)
    }

    /// SCR_DrawCenterString: the message's lines, each centred, the block centred on the 320 by 200 menu area.
    func drawCenterMessage(_ text: [UInt8], into framebuffer: inout IndexedFramebuffer) {
        let lines = Self.centerLines(text)
        // M_DrawCharacter2 centres the 320 by 200 menu area on the screen.
        let left = (framebuffer.canvasWidth - 320) >> 1
        var y = ((25 - lines.count) * 8) / 2 + ((framebuffer.canvasHeight - 200) >> 1)
        for line in lines {
            var x = ((40 - line.count) * 8) / 2 + left
            // M_Print2: the second half of the glyphs, the red letters.
            for character in text[line] {
                framebuffer.drawGlyph(Int(character) + 256, x: x, y: y, sheet: pictures.characters)
                x += 8
            }
            y += 8
        }
    }

    /// FindTextBreaks: lines end at `@`, or at the last space before 38 characters (a word with no space before
    /// it is cut at 38); the end of the message ends the last line, so an empty message is one empty line.
    static func centerLines(_ message: [UInt8]) -> [Range<Int>] {
        var lines: [Range<Int>] = []
        var position = 0
        var start = 0
        var lastSpace: Int?
        while true {
            let character = position < message.count ? message[position] : 0
            let isBreak = character == UInt8(ascii: "@")
            if position - start >= centerLineWidth || isBreak || character == 0 {
                let previousSpace = lastSpace
                let end = isBreak || character == 0 ? position : (lastSpace ?? position)
                lines.append(start..<max(start, end))
                if lines.count == centerLineLimit { return lines }
                if isBreak {
                    start = position + 1
                } else {
                    start = previousSpace == nil ? end : end + 1
                }
                lastSpace = nil
            }
            if character == UInt8(ascii: " ") {
                lastSpace = position
            } else if character == 0 {
                return lines
            }
            position += 1
        }
    }
}
