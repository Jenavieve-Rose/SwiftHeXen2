// SPDX-License-Identifier: GPL-2.0-or-later
// Chunk 8.2: Mac keys as VID_WIN.C's scantokey gives them, and the controller's starting bindings.
import HexenCommands
import Testing

@testable import SwiftHeXen2

@Suite("Input mapping")
struct InputMappingTests {
    @Test("The keypad is the cursor block, as MapKey drops the extended bit; its Enter is Enter")
    func keypad() {
        let expected: [(UInt16, Key)] = [
            (91, .upArrow), (84, .downArrow), (86, .leftArrow), (88, .rightArrow), (89, .home), (92, .pageUp),
            (83, .end), (85, .pageDown), (82, .insert), (65, .delete), (76, .enter),
            (87, Key(number: UInt8(ascii: "5"))), (69, Key(number: UInt8(ascii: "+"))),
        ]
        for (code, key) in expected {
            #expect(KeyMapping.key(keyCode: code, characters: "8") == key, "key code \(code)")
        }
    }

    @Test("Function keys, Pause on F15, letters by what they print, and the console key by place")
    func keyboard() {
        #expect(KeyMapping.key(keyCode: 122, characters: nil) == Key.function(1))
        #expect(KeyMapping.key(keyCode: 111, characters: nil) == Key.function(12))
        #expect(KeyMapping.key(keyCode: 113, characters: nil) == .pause)
        #expect(KeyMapping.key(keyCode: 12, characters: "Q") == Key(number: UInt8(ascii: "q")))
        #expect(KeyMapping.key(keyCode: 12, characters: nil) == Key(number: UInt8(ascii: "q")))
        #expect(KeyMapping.key(keyCode: 50, characters: "<") == Key(number: UInt8(ascii: "`")))
        #expect(KeyMapping.key(keyCode: 49, characters: " ") == .space, "default.cfg crouches on SPACE")
    }

    @Test("The controller's crouch, inventory and movement bindings go only to keys the player left free")
    func controllerBindings() {
        var bindings = KeyBindings()
        bindings.bind(ControllerLayout.jump, to: "impulse 13")
        let commands = ControllerLayout.bindCommands(for: bindings)
        #expect(!commands.contains("bind JOY1"))
        #expect(commands.contains("bind JOY2 \"+crouch\"\n"))
        #expect(commands.contains("bind AUX1 \"invleft\"\n"))
        #expect(commands.contains("bind AUX2 \"invright\"\n"))
        #expect(commands.contains("bind JOY3 \"invuse\"\n"))
        #expect(commands.contains("bind AUX9 \"+forward\"\n"))
    }
}
