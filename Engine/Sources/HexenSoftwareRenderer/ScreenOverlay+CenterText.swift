// SPDX-License-Identifier: GPL-2.0-or-later
// Centred messages follow Raven's HeXen II Screen.c (SCR_CheckDrawCenterString2, SCR_CheckDrawCenterString,
// SCR_DrawCenterString, FindTextBreaks) and Menu.c (M_Print2).
import HexenClient

extension ScreenOverlay {
    /// FindTextBreaks' width for centred text and intermission messages, in characters.
    static let centerLineWidth = 38
    /// `MAXLINES`: lines past this are dropped.
    static let centerLineLimit = 27

    /// SCR_CheckDrawCenterString2's countdown: `scr_centertime_off` loses the frame time. Returns whether the
    /// message still shows: its time is not up (or an intermission number is set) and keys go to the game.
    @discardableResult
    mutating func countDownCenterText(_ hud: HUDState) -> Bool {
        state.centerTimeRemaining = Float(Double(state.centerTimeRemaining) - hud.frameDuration)
        if state.centerTimeRemaining <= 0, hud.intermission == 0 { return false }
        return hud.keysGoToGame
    }

    /// SCR_CheckDrawCenterString: outside intermissions only. While the intro plays the message goes to the
    /// bottom plaque instead.
    mutating func drawCenterText(_ hud: HUDState, into framebuffer: inout IndexedFramebuffer) {
        guard countDownCenterText(hud) else { return }
        let text = hud.centerText.unicodeScalars.map { UInt8(truncatingIfNeeded: $0.value) }
        if hud.isIntroPlaying {
            drawBottomPlaque(text, into: &framebuffer)
        } else {
            drawCenterMessage(text, into: &framebuffer)
        }
    }

    /// SCR_DrawCenterString: the message's lines, each centred, the block centred on the 320 by 200 menu area.
    func drawCenterMessage(_ text: [UInt8], into framebuffer: inout IndexedFramebuffer) {
        let lines = Self.textLines(text, width: Self.centerLineWidth)
        printCentred(text, lines: lines, top: ((25 - lines.count) * 8) / 2, into: &framebuffer)
    }

    /// M_Print2 for each line, centred across 40 columns, from row `top` of the vertically centred menu area.
    func printCentred(_ text: [UInt8], lines: [Range<Int>], top: Int, into framebuffer: inout IndexedFramebuffer) {
        var y = top
        for line in lines {
            print(text[line], x: ((40 - line.count) * 8) / 2, y: y, centredVertically: true, into: &framebuffer)
            y += 8
        }
    }

    /// M_Print (M_Print2 when centred vertically): the second half of the glyphs, the red letters, on the
    /// 320 by 200 area centred across the screen.
    func print(
        _ text: some Collection<UInt8>, x: Int, y: Int, centredVertically: Bool,
        into framebuffer: inout IndexedFramebuffer
    ) {
        let left = (framebuffer.canvasWidth - 320) >> 1
        let top = centredVertically ? (framebuffer.canvasHeight - 200) >> 1 : 0
        for (index, character) in text.enumerated() {
            framebuffer.drawGlyph(Int(character) + 256, x: x + left + index * 8, y: y + top, sheet: pictures.characters)
        }
    }

    /// The width-38 breaks of centred text.
    static func centerLines(_ message: [UInt8]) -> [Range<Int>] {
        textLines(message, width: centerLineWidth)
    }

    /// FindTextBreaks: lines end at `@`, or at the last space before `width` characters (a word with no space
    /// before it is cut at `width`); the end of the message ends the last line, so an empty message is one
    /// empty line. At most 27 lines.
    static func textLines(_ message: [UInt8], width: Int) -> [Range<Int>] {
        var lines: [Range<Int>] = []
        var position = 0
        var start = 0
        var lastSpace: Int?
        while true {
            let character = position < message.count ? message[position] : 0
            let isBreak = character == UInt8(ascii: "@")
            if position - start >= width || isBreak || character == 0 {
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
