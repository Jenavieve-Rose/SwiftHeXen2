// SPDX-License-Identifier: GPL-2.0-or-later
// The intermission screens follow Raven's Screen.c (SB_IntermissionOverlay, I_Print, I_DrawCharacter) and
// Menu.c (M_PrintWhite).
import HexenAssets
import HexenClient
import HexenFoundation

/// Which intermission screen shows. The client's `cl.intermission` is the server's choice; the ending's text
/// moves C's copy on from 6 to 7 to 8 as it is drawn, so the overlay keeps its own.
struct IntermissionProgress: Sendable, Equatable {
    /// The client's screen and completion time this progress started from; a change starts it again.
    var origin: (screen: Int, completedTime: Double) = (0, 0)
    /// The screen shown, and when its text started (`cl.completed_time`).
    var screen = 0
    var completedTime: Double = 0
    /// `introTime`: screen 12's typing counter, a quarter of a character a frame, up to 500. C's menu sets it
    /// to 0 before showing screen 12; the port restarts it each time screen 12 starts.
    var introTime: Float = 0

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.origin == rhs.origin && lhs.screen == rhs.screen && lhs.completedTime == rhs.completedTime
            && lhs.introTime == rhs.introTime
    }
}

extension ScreenOverlay {
    /// SB_IntermissionOverlay's pictures, by screen 1 to 12.
    static let intermissionPictures = [
        "meso", "egypt", "roman", "castle", "castle", "end-1", "end-2", "end-3", "castle", "mpend", "mpmid", "end-3",
    ]

    /// SB_IntermissionOverlay: in deathmatch the scores alone; otherwise the screen's picture and its message,
    /// typed out at 20 characters a second.
    mutating func drawIntermission(_ hud: HUDState, into framebuffer: inout IndexedFramebuffer) {
        followIntermission(hud)
        if hud.gameType == StatusBar.deathmatch {
            var bar = statusBar(hud, canvas: framebuffer)
            bar.drawDeathmatchOverlay(into: &framebuffer)
            pictures = bar.pictures
            return
        }
        let screen = state.intermission.screen
        let left = (framebuffer.canvasWidth - 320) >> 1
        let top = (framebuffer.canvasHeight - 200) >> 1
        if let picture = pictures.picture(at: "gfx/\(Self.intermissionPictures[screen - 1]).lmp") {
            framebuffer.drawPicture(picture, x: left, y: top)
        }
        var shown = charactersShown(hud)
        let text = StatusBar.bytes(intermissionMessage(screen))
        let lines = Self.textLines(text, width: Self.centerLineWidth)
        var y = screen == 8 ? 16 : ((25 - lines.count) * 8) / 2
        var finished = true
        for line in lines {
            let size = min(line.count, shown)
            let part = text[line.lowerBound..<(line.lowerBound + max(size, 0))]
            let x = ((40 - part.count) * 8) / 2
            if (6...9).contains(screen) {
                for (index, character) in part.enumerated() {
                    framebuffer.drawGlyph(Int(character), x: x + left + index * 8, y: y, sheet: pictures.characters)
                }
            } else {
                print(part, x: x, y: y, centredVertically: true, into: &framebuffer)
            }
            shown -= size
            y += 8
            if shown <= 0 {
                finished = false
                break
            }
        }
        // All the ending's text shown and 300 more characters' time gone: the next screen starts.
        if finished, shown >= 300, (6...7).contains(screen) {
            state.intermission.screen += 1
            state.intermission.completedTime = Double(Int32(saturating: hud.time))
        }
    }

    // A new intermission from the client starts the overlay's copy again.
    private mutating func followIntermission(_ hud: HUDState) {
        guard state.intermission.origin != (hud.intermission, hud.completedTime) else { return }
        let wasTwelve = state.intermission.screen == 12
        state.intermission.origin = (hud.intermission, hud.completedTime)
        state.intermission.screen = hud.intermission
        state.intermission.completedTime = hud.completedTime
        if hud.intermission == 12, !wasTwelve { state.intermission.introTime = 0 }
    }

    /// `elapsed`: characters typed so far. The ending (6 to 8) waits 2.5 seconds first; screen 12 counts frames.
    private mutating func charactersShown(_ hud: HUDState) -> Int {
        let screen = state.intermission.screen
        let typed = Int(Int32(saturating: (hud.time - state.intermission.completedTime) * 20))
        switch screen {
        case 6...8: return max(typed - 50, 0)
        case 12:
            let shown = Int(Int32(saturating: state.intermission.introTime))
            if state.intermission.introTime < 500 { state.intermission.introTime += 0.25 }
            return shown
        default: return typed
        }
    }

    /// The screen's message from `strings.txt` (indices counting from 0, as in C). Screen 5 reads string 411,
    /// one past the message the mission pack's table holds at 410, so C shows a blank line there; with the
    /// original game's 409 strings it reads past the table, and the port shows nothing (design doc D-41).
    /// Screens 9 to 12 are unchecked in C too; past the table the port shows nothing.
    func intermissionMessage(_ screen: Int) -> String {
        let texts = pictures.texts
        let index: Int? =
            switch screen {
            case 1...4 where screen + 394 <= texts.stringCount: screen + 394
            case 5: StatusBar.abilitiesStringIndex + 5 * 2 + 1
            case 6...8 where screen + 386 <= texts.stringCount: screen + 386
            case 9: 391
            case 10: 538
            case 11: 545
            case 12: 561
            default: nil
            }
        return index.flatMap { texts.string(zeroBased: $0) } ?? ""
    }
}
