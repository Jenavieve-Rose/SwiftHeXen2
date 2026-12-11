// SPDX-License-Identifier: GPL-2.0-or-later
// Follows Raven's HeXen II Menu.c (bindnames, KEYS_SIZE, M_FindKeysForCommand, M_UnbindCommand, M_Keys_Key).
import HexenCommands

extension MenuSystem {
    /// `KEYS_SIZE`: the keys menu's lines in view; it scrolls through the rest.
    static let keysVisibleLines = 14

    /// `bindnames`: the 43 actions HeXen II's keys menu binds, and how it names them.
    static let originalBindableActions: [(command: String, name: String)] = [
        ("+attack", "attack"), ("impulse 10", "change weapon"), ("+jump", "jump / swim up"),
        ("+forward", "walk forward"), ("+back", "backpedal"), ("+left", "turn left"), ("+right", "turn right"),
        ("+speed", "run"), ("+moveleft", "step left"), ("+moveright", "step right"), ("+strafe", "sidestep"),
        ("+crouch", "crouch"), ("+lookup", "look up"), ("+lookdown", "look down"), ("centerview", "center view"),
        ("+mlook", "mouse look"), ("+klook", "keyboard look"), ("+moveup", "swim up"), ("+movedown", "swim down"),
        ("impulse 13", "lift object"), ("invuse", "use inv item"), ("impulse 44", "drop inv item"),
        ("+showinfo", "full inventory"), ("+showdm", "info / frags"), ("toggle_dm", "toggle frags"),
        ("+infoplaque", "objectives"), ("invleft", "inv move left"), ("invright", "inv move right"),
        ("impulse 100", "inv:torch"), ("impulse 101", "inv:qrtz flask"), ("impulse 102", "inv:mystic urn"),
        ("impulse 103", "inv:krater"), ("impulse 104", "inv:chaos devc"), ("impulse 105", "inv:tome power"),
        ("impulse 106", "inv:summon stn"), ("impulse 107", "inv:invisiblty"), ("impulse 108", "inv:glyph"),
        ("impulse 109", "inv:boots"), ("impulse 110", "inv:repulsion"), ("impulse 111", "inv:bo peep"),
        ("impulse 112", "inv:flight"), ("impulse 113", "inv:force cube"), ("impulse 114", "inv:icon defn"),
    ]

    /// SwiftHeXen2's list: HeXen II's, with its "change weapon" (impulse 10, the next weapon) named for what it
    /// does and joined by the previous weapon (impulse 12), so either can go on the mouse wheel.
    static let macBindableActions: [(command: String, name: String)] =
        originalBindableActions.flatMap { action in
            action.command == "impulse 10"
                ? [("impulse 10", "next weapon"), ("impulse 12", "previous weapon")] : [action]
        }

    /// The actions the keys menu shows: SwiftHeXen2's, or HeXen II's own for the C comparison.
    var bindableActions: [(command: String, name: String)] {
        showsMacAdditions ? Self.macBindableActions : Self.originalBindableActions
    }

    mutating func pressKeys(
        _ key: Key, context: MenuContext, interpreter: inout CommandInterpreter, effects: inout Effects
    ) {
        let bindableActions = bindableActions
        let command = bindableActions[keysCursor].command
        if isGrabbingKey {
            effects.sounds.append(MenuSound.move)
            if key != .escape, key.number != UInt8(ascii: "`") {
                effects.firstCommands = ["bind \"\(key.name)\" \"\(command)\"\n"]
            }
            isGrabbingKey = false
            return
        }
        switch key {
        case .escape: open(.options, context: context)
        case .leftArrow, .upArrow, .downArrow, .rightArrow:
            let step = key == .leftArrow || key == .upArrow ? -1 : 1
            Self.move(&keysCursor, by: step, count: bindableActions.count, effects: &effects)
        case .enter:
            effects.sounds.append(MenuSound.enter)
            if Self.keys(boundTo: command, in: interpreter.bindings).count == 2 {
                Self.unbind(command, in: &interpreter)
            }
            isGrabbingKey = true
        case .backspace, .delete:
            effects.sounds.append(MenuSound.enter)
            Self.unbind(command, in: &interpreter)
        default: break
        }
        keysTop = min(max(keysTop, keysCursor - Self.keysVisibleLines + 1), keysCursor)
    }

    /// M_FindKeysForCommand: the first two keys bound to exactly `command`.
    static func keys(boundTo command: String, in bindings: KeyBindings) -> [Key] {
        Array((0...255).map { Key(number: UInt8($0)) }.filter { bindings[$0] == command }.prefix(2))
    }

    // M_UnbindCommand compares only the command's length, so clearing `impulse 10` also clears
    // `impulse 100` to `impulse 109`, as it does in C.
    private static func unbind(_ command: String, in interpreter: inout CommandInterpreter) {
        for key in (0...255).map({ Key(number: UInt8($0)) }) where interpreter.bindings[key]?.hasPrefix(command) == true
        {
            interpreter.unbind(key)
        }
    }
}
