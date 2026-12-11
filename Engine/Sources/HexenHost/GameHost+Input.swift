// SPDX-License-Identifier: GPL-2.0-or-later
// Input follows Raven Software's HeXen II KEYS.C (Key_Event) and IN_WIN.C (IN_Move): key presses become bound
// commands, typed text or menu keys, and mouse motion turns the view only while the keys go to the game.
import HexenClient
import HexenCommands
import HexenFoundation

extension GameHost {
    mutating func processPendingEvents(output: inout String, context: MenuContext) -> SIMD2<Double> {
        var motion = SIMD2<Double>.zero
        for event in pendingEvents {
            switch event {
            case .key(let key):
                let result = keyboard.handle(
                    key, bindings: interpreter.bindings, destination: screen.destination,
                    isConsoleForcedUp: context.isConsoleForcedUp,
                    isShowingMissionPackIntro: context.isShowingMissionPackIntro, isPlayingDemo: context.isPlayingDemo)
                output += result.output
                for command in result.commands { interpreter.enqueue(command) }
                if let command = wheelWeaponCommand(for: key, result: result) { interpreter.enqueue(command) }
                var screen = self.screen
                if result.isEscape { screen.pressEscape(context: context, interpreter: &interpreter) }
                if let typed = result.typed {
                    output += screen.type(typed, context: context, interpreter: &interpreter)
                }
                self.screen = screen
            case .pointerMotion(let delta):
                // Only the game turns with the mouse (IN_Move runs while the keys go to the game).
                if screen.destination == .game { motion += delta }
            }
        }
        pendingEvents.removeAll(keepingCapacity: true)
        return motion
    }

    /// `cl_wheelweapons`: in the game, an unbound wheel turn picks the next weapon (down) or the previous (up).
    /// A binding on the wheel always wins.
    private func wheelWeaponCommand(for event: KeyEvent, result: KeyboardState.Result) -> String? {
        guard event.isPressed, screen.destination == .game, result.commands.isEmpty, result.typed == nil,
            interpreter.bindings[event.key] == nil,
            HexenNumber.value(of: interpreter.variables.value(named: "cl_wheelweapons") ?? "0") != 0
        else { return nil }
        switch event.key {
        case .mouseWheelDown: return "impulse 10\n"
        case .mouseWheelUp: return "impulse 12\n"
        default: return nil
        }
    }
}
