// SPDX-License-Identifier: GPL-2.0-or-later
// SwiftHeXen2's additions to HeXen II's menus: the Spatial Headphones line, the next and previous weapon actions,
// and the mouse's side buttons (design doc D-45, D-46).
import HexenCommands
import HexenFoundation
import Testing

@testable import HexenHost

@Suite("Mac menu additions")
struct MacMenuAdditionsTests {
    private static func press(
        _ keys: Key..., on menu: inout MenuSystem, interpreter: inout CommandInterpreter
    ) -> [MenuSystem.Effects] {
        keys.map { menu.press($0, context: MenuContext(), interpreter: &interpreter) }
    }

    @Test("The line after Video Options turns spatial headphones on and off")
    func togglesSpatialHeadphones() {
        var menu = MenuSystem()
        var interpreter = CommandInterpreter()
        _ = interpreter.registerVariable(.spatialSound)
        menu.open(.options, context: MenuContext())
        _ = Self.press(.upArrow, on: &menu, interpreter: &interpreter)
        #expect(menu.optionsCursor == MenuSystem.spatialHeadphonesLine)
        _ = Self.press(.enter, on: &menu, interpreter: &interpreter)
        #expect(HexenNumber.value(of: interpreter.variables.value(named: "snd_spatial") ?? "") == 1)
        _ = Self.press(.leftArrow, on: &menu, interpreter: &interpreter)
        #expect(HexenNumber.value(of: interpreter.variables.value(named: "snd_spatial") ?? "") == 0)
        #expect(menu.page == .options)
    }

    @Test("With the additions hidden, the cursor skips the line as Menu.c skips Use Mouse")
    func hiddenLineIsSkipped() {
        var menu = MenuSystem()
        menu.showsMacAdditions = false
        var interpreter = CommandInterpreter()
        menu.open(.options, context: MenuContext())
        _ = Self.press(.upArrow, on: &menu, interpreter: &interpreter)
        #expect(menu.optionsCursor == MenuSystem.OptionLine.video.rawValue)
        _ = Self.press(.downArrow, on: &menu, interpreter: &interpreter)
        #expect(menu.optionsCursor == 0)
    }

    @Test("Customize Controls binds the next and previous weapon; hidden, it is HeXen II's list")
    func weaponActions() {
        var menu = MenuSystem()
        var interpreter = CommandInterpreter()
        #expect(menu.bindableActions[1] == ("impulse 10", "next weapon"))
        #expect(menu.bindableActions[2] == ("impulse 12", "previous weapon"))
        #expect(menu.bindableActions.count == MenuSystem.originalBindableActions.count + 1)
        menu.open(.keys, context: MenuContext())
        let effects = Self.press(
            .downArrow, .enter, .mouseWheelDown, .downArrow, .enter, .mouseWheelUp, on: &menu,
            interpreter: &interpreter)
        let commands = effects.flatMap(\.firstCommands)
        #expect(commands == ["bind \"MWHEELDOWN\" \"impulse 10\"\n", "bind \"MWHEELUP\" \"impulse 12\"\n"])
        menu.showsMacAdditions = false
        #expect(menu.bindableActions[1] == ("impulse 10", "change weapon"))
        #expect(menu.bindableActions.count == 43)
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
