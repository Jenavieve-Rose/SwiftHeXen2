// SPDX-License-Identifier: GPL-2.0-or-later
// The keys a game controller's controls act as, in the numbering of Raven's HeXen II KEYS.H (K_JOY1 to K_JOY4 from
// 203, K_AUX1 to K_AUX32 from 207), and the HeXen II actions they start bound to.
import HexenCommands

/// The controller's controls as HeXen II keys, and their starting bindings.
enum ControllerLayout {
    /// The face buttons: A, B, X and Y.
    static func joystickButton(_ index: Int) -> Key { Key(number: UInt8(202 + index)) }
    /// The shoulders, triggers, stick clicks and the left stick's four directions.
    static func auxiliary(_ index: Int) -> Key { Key(number: UInt8(206 + index)) }

    static let jump = joystickButton(1)
    static let crouch = joystickButton(2)
    static let useItem = joystickButton(3)
    static let nextWeapon = joystickButton(4)
    static let inventoryLeft = auxiliary(1)
    static let inventoryRight = auxiliary(2)
    static let information = auxiliary(3)
    static let attack = auxiliary(4)
    static let options = auxiliary(6)
    static let leftStickClick = auxiliary(7)
    static let rightStickClick = auxiliary(8)
    static let stickForward = auxiliary(9)
    static let stickRight = auxiliary(10)
    static let stickBack = auxiliary(11)
    static let stickLeft = auxiliary(12)

    /// What each control does until the player binds it otherwise: movement on the left stick, the inventory
    /// on the shoulders (default.cfg's `[`, `]` and Enter), crouch and jump on the face buttons. Written only to
    /// keys with no binding, so a player's own choices always stand; `config.cfg` then keeps them.
    static let startingBindings: [(key: Key, command: String)] = [
        (jump, "+jump"), (crouch, "+crouch"), (useItem, "invuse"), (nextWeapon, "impulse 10"),
        (inventoryLeft, "invleft"), (inventoryRight, "invright"), (information, "+showinfo"), (attack, "+attack"),
        (options, "+showdm"), (leftStickClick, "+speed"), (rightStickClick, "centerview"),
        (stickForward, "+forward"), (stickRight, "+moveright"), (stickBack, "+back"), (stickLeft, "+moveleft"),
    ]

    /// The `bind` commands for the starting bindings whose keys `bindings` leaves free.
    static func bindCommands(for bindings: KeyBindings) -> String {
        startingBindings.filter { bindings[$0.key] == nil }.map { "bind \($0.key.name) \"\($0.command)\"\n" }
            .joined()
    }
}
