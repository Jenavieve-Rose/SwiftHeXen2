// SPDX-License-Identifier: GPL-2.0-or-later
// SwiftHeXen2's More Options page and the mouse's side buttons (design doc D-45, D-46).
import HexenCommands
import HexenFoundation
import Testing

@testable import HexenHost

@Suite("More Options and mouse buttons")
struct MoreOptionsTests {
    private static func press(
        _ keys: Key..., on menu: inout MenuSystem, interpreter: inout CommandInterpreter
    ) -> [MenuSystem.Effects] {
        keys.map { menu.press($0, context: MenuContext(), interpreter: &interpreter) }
    }

    @Test("The line after Video Options opens More Options, which toggles wheel weapons and spatial sound")
    func togglesSettings() {
        var menu = MenuSystem()
        var interpreter = CommandInterpreter()
        _ = interpreter.registerVariable(.wheelPicksWeapons)
        _ = interpreter.registerVariable(.spatialSound)
        menu.open(.options, context: MenuContext())
        _ = Self.press(.upArrow, .enter, on: &menu, interpreter: &interpreter)
        #expect(menu.page == .moreOptions)
        _ = Self.press(.enter, on: &menu, interpreter: &interpreter)
        #expect(interpreter.variables.value(named: "cl_wheelweapons") == "0")
        _ = Self.press(.downArrow, .rightArrow, on: &menu, interpreter: &interpreter)
        #expect(interpreter.variables.value(named: "snd_spatial") == "1")
        _ = Self.press(.escape, on: &menu, interpreter: &interpreter)
        #expect(menu.page == .options)
    }

    @Test("With More Options hidden, the cursor skips its line as Menu.c skips Use Mouse")
    func hiddenLineIsSkipped() {
        var menu = MenuSystem()
        menu.showsMoreOptions = false
        var interpreter = CommandInterpreter()
        menu.open(.options, context: MenuContext())
        _ = Self.press(.upArrow, on: &menu, interpreter: &interpreter)
        #expect(menu.optionsCursor == MenuSystem.OptionLine.video.rawValue)
        _ = Self.press(.downArrow, on: &menu, interpreter: &interpreter)
        #expect(menu.optionsCursor == 0)
    }

    @Test("The keys menu binds a mouse button, the side buttons included")
    func bindsMouseButtons() {
        var menu = MenuSystem()
        var interpreter = CommandInterpreter()
        menu.open(.keys, context: MenuContext())
        let effects = Self.press(.enter, .mouse2, .downArrow, .enter, .mouse5, on: &menu, interpreter: &interpreter)
        let commands = effects.flatMap(\.firstCommands)
        #expect(commands.contains("bind \"MOUSE2\" \"+attack\"\n"))
        #expect(commands.contains { $0.hasPrefix("bind \"MOUSE5\"") })
        #expect(Key(name: "mouse4") == .mouse4)
        #expect(Key.mouse5.name == "MOUSE5")
    }
}
