// SPDX-License-Identifier: GPL-2.0-or-later
// Stands in for the scan-code table of Raven's HeXen II VID_WIN.C (scantokey, MapKey): Mac virtual key codes
// become HeXen II key numbers (KEYS.H). MapKey drops the extended-key bit, so the keypad gives the same keys as
// the arrow block (8 is UPARROW, 0 is INS) and its Enter is Enter.
import AppKit
import HexenCommands

/// Translates Mac keyboard and mouse events into HeXen II keys.
enum KeyMapping {
    /// Keys found by their place on the keyboard, whatever the layout prints on them.
    static let special: [UInt16: Key] = editingKeys.merging(functionKeys) { first, _ in first }
        .merging(keypadKeys) { first, _ in first }

    private static let editingKeys: [UInt16: Key] = [
        36: .enter, 48: .tab, 49: .space, 51: .backspace, 53: .escape, 117: .delete,
        114: .insert, 115: .home, 119: .end, 116: .pageUp, 121: .pageDown,
        123: .leftArrow, 124: .rightArrow, 125: .downArrow, 126: .upArrow,
        // The key left of 1 is the console key on every layout, as HeXen II's backquote.
        50: Key(number: UInt8(ascii: "`")), 10: Key(number: UInt8(ascii: "`")),
    ]

    /// F1 to F12, and F15, which PC keyboards on a Mac send for Pause (K_PAUSE runs `pause` in default.cfg).
    private static let functionKeys: [UInt16: Key] = {
        let codes: [UInt16] = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111]
        var table: [UInt16: Key] = [113: .pause]
        for (index, code) in codes.enumerated() { table[code] = Key.function(index + 1) }
        return table
    }()

    /// The keypad as scantokey reads it: the cursor block's keys, and the digit 5 and the signs as characters.
    private static let keypadKeys: [UInt16: Key] = [
        91: .upArrow, 84: .downArrow, 86: .leftArrow, 88: .rightArrow, 89: .home, 92: .pageUp, 83: .end,
        85: .pageDown, 82: .insert, 65: .delete, 76: .enter, 87: Key(number: UInt8(ascii: "5")),
        78: Key(number: UInt8(ascii: "-")), 69: Key(number: UInt8(ascii: "+")), 67: Key(number: UInt8(ascii: "*")),
        75: Key(number: UInt8(ascii: "/")), 81: Key(number: UInt8(ascii: "=")),
    ]

    /// The HeXen II key for a key-down or key-up event, unshifted, as the scan-code table gives it.
    static func key(for event: NSEvent) -> Key? {
        key(keyCode: event.keyCode, characters: event.charactersIgnoringModifiers)
    }

    /// The key for a virtual key code and the characters it typed without modifiers.
    static func key(keyCode: UInt16, characters: String?) -> Key? {
        if let key = special[keyCode] { return key }
        let printed = characters?.lowercased().unicodeScalars.first
        guard let scalar = printed ?? positional[keyCode].flatMap({ Unicode.Scalar($0) }),
            scalar.isASCII, (33...126).contains(scalar.value)
        else { return nil }
        return Key(number: UInt8(scalar.value))
    }

    /// What a US keyboard prints on each key, for events that carry no characters (some synthesized
    /// input does), as scantokey maps scan codes.
    private static let positional: [UInt16: String] = {
        let keys = "asdfhgzxcv?bqweryt123465=97-80]ou[ip?lj'k;\\,/nm."
        var table: [UInt16: String] = [:]
        for (code, character) in keys.enumerated() where character != "?" { table[UInt16(code)] = String(character) }
        return table
    }()

    /// The modifier keys HeXen II binds: shift, control and option (as alt). Command stays with the Mac.
    static let modifiers: [(flag: NSEvent.ModifierFlags, key: Key)] = [
        (.shift, .shift), (.control, .control), (.option, .alt),
    ]

    /// `K_MOUSE1` to `K_MOUSE3`, and SwiftHeXen2's `MOUSE4` and `MOUSE5` for the side buttons (design doc
    /// D-46). Further buttons have no key.
    static func mouseKey(button: Int) -> Key? {
        switch button {
        case 0: .mouse1
        case 1: .mouse2
        case 2: .mouse3
        case 3: .mouse4
        case 4: .mouse5
        default: nil
        }
    }
}
