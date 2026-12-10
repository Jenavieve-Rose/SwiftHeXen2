// SPDX-License-Identifier: GPL-2.0-or-later
// The commands HeXen II's platform files register for themselves: midi.c (MIDI_Init's `midi_play`, `midi_stop`,
// `midi_pause`, `midi_loop`, `midi_volume`) and Screen.c (`screenshot`). Here the app carries them out.
import HexenCommands

extension GameHost {
    /// Registers `names` on the console and hands each one the console reaches to the platform layer instead of
    /// the game, through `takeDriverCommands`.
    public mutating func registerDriverCommands(_ names: [String]) {
        for name in names {
            interpreter.registerCommand(name)
            driverCommandNames.insert(name.lowercased())
        }
    }

    /// The driver commands the console ran since the last call, oldest first.
    public mutating func takeDriverCommands() -> [ConsoleCommand] {
        defer { driverCommandRequests = [] }
        return driverCommandRequests
    }
}

extension ButtonStates {
    /// Lets go of every button a real key holds, whatever the key destination; a button typed at the console
    /// (key -1, such as `+mlook` from `config.cfg`) stays held.
    mutating func releaseKeyHeldButtons() {
        for action in ButtonAction.allCases {
            let keys = self[action].keys
            for slot in keys.indices {
                if let key = keys[slot], key >= 0 { self[action].release(byKey: key) }
            }
        }
    }
}
