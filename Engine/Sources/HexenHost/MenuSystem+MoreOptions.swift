// SPDX-License-Identifier: GPL-2.0-or-later
// SwiftHeXen2's own page, drawn like Menu.c's options (M_Options_Draw): the Mac settings HeXen II never had.
import HexenClient
import HexenCommands
import HexenFoundation

extension MenuSystem {
    /// The More Options page's lines.
    enum MoreOptionLine: Int, CaseIterable {
        /// `cl_wheelweapons`: an unbound wheel turn picks a weapon, up the previous and down the next.
        case wheelWeapons
        /// `snd_spatial`: the game's sound goes through macOS spatial audio.
        case spatialSound
    }

    mutating func pressMoreOptions(
        _ key: Key, context: MenuContext, interpreter: inout CommandInterpreter, effects: inout Effects
    ) {
        switch key {
        case .escape: open(.options, context: context)
        case .upArrow, .downArrow:
            Self.move(
                &moreOptionsCursor, by: key == .downArrow ? 1 : -1, count: MoreOptionLine.allCases.count,
                effects: &effects)
        case .leftArrow, .rightArrow, .enter:
            effects.sounds.append(MenuSound.slider)
            let name =
                switch MoreOptionLine(rawValue: moreOptionsCursor) {
                case .wheelWeapons: "cl_wheelweapons"
                case .spatialSound, nil: "snd_spatial"
                }
            let isOn = HexenNumber.value(of: interpreter.variables.value(named: name) ?? "0") != 0
            interpreter.setVariable(named: name, to: isOn ? "0" : "1")
        default: break
        }
    }

    func drawMoreOptions(_ frame: MenuFrame, into steps: inout [MenuDrawing]) {
        drawTitle(.moreOptions, into: &steps)
        let lines: [(MoreOptionLine, String, String)] = [
            (.wheelWeapons, "   Mouse wheel weapons", "cl_wheelweapons"),
            (.spatialSound, "         Spatial sound", "snd_spatial"),
        ]
        for (line, label, variable) in lines {
            let y = 60 + line.rawValue * 8
            Self.print(label, x: 16, y: y, into: &steps)
            Self.print(frame.number(variable) != 0 ? "on" : "off", x: 220, y: y, into: &steps)
        }
        Self.print("Wheel up: previous weapon", x: 16 + 6 * 8, y: 60 + 3 * 8, into: &steps)
        Self.print("Wheel down: next weapon", x: 16 + 7 * 8, y: 60 + 4 * 8, into: &steps)
        Self.print("(when the wheel is unbound)", x: 16 + 5 * 8, y: 60 + 5 * 8, into: &steps)
        Self.print("Spatial sound suits headphones", x: 16 + 3 * 8, y: 60 + 7 * 8, into: &steps)
        steps.append(.character(frame.blinkingCursor, x: 200, y: 60 + moreOptionsCursor * 8))
    }
}
