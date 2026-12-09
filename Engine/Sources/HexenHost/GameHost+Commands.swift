// SPDX-License-Identifier: GPL-2.0-or-later
// The commands the host runs itself: Raven Software's HeXen II CL_INPUT.C (the `+button` and `-button`
// commands, KeyDown, KeyUp) and HOST.C (Host_SaveConfig_f).
import HexenCommands
import HexenFoundation

extension GameHost {
    /// Registers the screen's commands and `+button` and `-button` for every action, once per interpreter.
    /// HeXen II's catalogue already holds them all; an interpreter made with another list may not.
    static func registerButtonCommands(on interpreter: inout CommandInterpreter) {
        guard let last = ButtonAction.allCases.last, !interpreter.isCommandRegistered("-" + last.commandName)
        else { return }
        for name in HostScreen.commands { interpreter.registerCommand(name) }
        for action in ButtonAction.allCases {
            interpreter.registerCommand("+" + action.commandName)
            interpreter.registerCommand("-" + action.commandName)
        }
    }

    /// `Host_SaveConfig_f`: one file name, with no `..` in it. Commands from a remote client never reach
    /// the host, so the C check for `src_command` always passes here.
    static func saveConfiguration(_ command: ConsoleCommand, to requests: inout [String]) -> String {
        guard command.arguments.count == 1 else { return "saveConfig <savename> : save a config file\n" }
        let name = command.arguments[0]
        guard !name.contains(".."), GameProfile.isSafeRelativePath(name) else {
            return "Relative pathnames are not allowed.\n"
        }
        requests.append(name)
        return ""
    }

    /// Runs `+button` or `-button` and returns its console text, or `nil` for any other command.
    /// The first argument is the key number; without one the console itself is the key.
    static func runButtonCommand(
        _ command: ConsoleCommand, on buttons: inout ButtonStates, keyDestination: KeyDestination
    ) -> String? {
        guard let prefix = command.name.first, prefix == "+" || prefix == "-",
            let action = ButtonAction(commandName: String(command.name.dropFirst()))
        else { return nil }
        if action.actsOnlyInGame && keyDestination != .game { return "" }
        let argument = command.arguments.first ?? ""
        let key = argument.isEmpty ? nil : HexenNumber.leadingInteger(of: argument)
        if prefix == "+" {
            return buttons[action].press(byKey: key ?? KeyboardState.consoleKey)
        }
        buttons[action].release(byKey: key)
        return ""
    }
}
