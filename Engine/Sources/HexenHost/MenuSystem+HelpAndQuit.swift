// SPDX-License-Identifier: GPL-2.0-or-later
// Follows Raven's HeXen II Menu.c: M_Help_Key and M_Quit_Key.
import HexenCommands

extension MenuSystem {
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
