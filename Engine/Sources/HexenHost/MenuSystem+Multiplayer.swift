// SPDX-License-Identifier: GPL-2.0-or-later
// Follows Raven's HeXen II Menu.c: M_MultiPlayer_Key, M_Menu_MSave_f, M_Help_Key and M_Quit_Key.
import HexenCommands

extension MenuSystem {
    static let multiplayerItemCount = 5
    /// M_Menu_MSave_f's message, shown for five seconds.
    static let multiplayerSaveMessage = ["Only a network server", "can save a multiplayer game"]
    static let multiplayerMessageSeconds = 5.0

    /// JOIN A GAME and NEW GAME need a network driver, SETUP, LOAD and SAVE their own pages; all of them are
    /// Phase 9's. Until then the menu answers as HeXen II does with no driver: the first two do nothing, and
    /// SAVE explains that only a network server can save, which is always true of a single-player game.
    mutating func pressMultiplayer(_ key: Key, context: MenuContext, effects: inout Effects) {
        switch key {
        case .escape: open(.main, context: context)
        case .downArrow, .upArrow:
            let step = key == .downArrow ? 1 : -1
            Self.move(&multiplayerCursor, by: step, count: Self.multiplayerItemCount, effects: &effects)
        case .enter:
            playsEnterSound = true
            if multiplayerCursor == 4 { multiplayerMessageTime = context.hostTime }
        default: break
        }
    }

    mutating func pressHelp(_ key: Key, context: MenuContext) {
        switch key {
        case .escape: open(.main, context: context)
        case .upArrow, .rightArrow:
            playsEnterSound = true
            helpPage = (helpPage + 1) % Self.helpPageCount
        case .downArrow, .leftArrow:
            playsEnterSound = true
            helpPage = (helpPage + Self.helpPageCount - 1) % Self.helpPageCount
        default: break
        }
    }

    mutating func pressQuit(_ key: Key, effects: inout Effects) {
        switch key.number {
        case Key.escape.number, UInt8(ascii: "n"), UInt8(ascii: "N"):
            if let pageBeforeQuit {
                page = pageBeforeQuit
                playsEnterSound = true
            } else {
                effects.closesMenu = true
            }
        case UInt8(ascii: "y"), UInt8(ascii: "Y"):
            effects.commands = ["quit\n"]
        default: break
        }
    }
}
