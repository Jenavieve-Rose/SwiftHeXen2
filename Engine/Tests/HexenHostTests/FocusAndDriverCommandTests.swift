// SPDX-License-Identifier: GPL-2.0-or-later
// T8.5 at the host: keys release after refocus, even when the menu had the keys as focus went. And the
// commands the app runs itself (midi.c's `midi_*`, Screen.c's `screenshot`) reach it instead of the game.
import HexenCommands
import Testing

@testable import HexenHost

@Suite("Focus and driver commands")
struct FocusAndDriverCommandTests {
    @Test("T8.5: crouch held into a menu is released when focus goes; a typed +mlook stays held")
    func crouchHeldIntoMenu() throws {
        var host = GameHost()
        let crouchKey = try #require(Key(name: "c"))
        host.interpreter.enqueue("bind c +crouch\n+mlook\n")
        _ = try host.requireFrame(after: 0.02)
        host.enqueue(.key(.press(crouchKey)))
        _ = try host.requireFrame(after: 0.02)
        #expect(host.buttons[.crouch].isHeld)
        host.openMainMenu()
        #expect(host.keyDestination == .menu)
        // IN_CrouchUp ignores a release while a menu has the keys; focus loss must not leave it stuck.
        host.loseFocus()
        let frame = try host.requireFrame(after: 0.02)
        #expect(!frame.buttons[.crouch].isHeld)
        #expect(frame.buttons[.mouseLook].isHeld)
    }

    @Test("A registered driver command reaches the app with its arguments, once, and prints nothing")
    func driverCommands() throws {
        var host = GameHost()
        host.registerDriverCommands(["midi_play", "midi_loop"])
        host.interpreter.enqueue("midi_play casa1\nMIDI_LOOP off\n")
        let frame = try host.requireFrame(after: 0.02)
        #expect(!frame.consoleOutput.contains("Unknown command"))
        let commands = host.takeDriverCommands()
        #expect(commands.map(\.name) == ["midi_play", "MIDI_LOOP"])
        #expect(commands.map(\.arguments) == [["casa1"], ["off"]])
        #expect(host.takeDriverCommands().isEmpty)
        #expect(!frame.forwardedCommands.contains { $0.name.lowercased().hasPrefix("midi") })
    }
}
