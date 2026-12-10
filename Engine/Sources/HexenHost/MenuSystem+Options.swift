// SPDX-License-Identifier: GPL-2.0-or-later
// Follows Raven's HeXen II Menu.c (the OPT_* lines, M_Options_Key, M_AdjustSliders).
import Foundation
import HexenCommands
import HexenFoundation

extension MenuSystem {
    /// The options menu's lines, in Menu.c's order (`OPT_*`).
    enum OptionLine: Int, CaseIterable {
        case customizeControls, console, defaults, screenSize, brightness, mouseSpeed, musicType, musicVolume
        case soundVolume, alwaysRun, invertMouse, lookspring, lookstrafe, crosshair, mouseLook, video
        /// SwiftHeXen2's own line, in the row of `OPT_USEMOUSE` (which HeXen II shows only in a Windows window):
        /// it opens the More Options page. The C comparison hides it (`showsMoreOptions`), as the original
        /// shows no line there (design doc D-45).
        case moreOptions
    }

    static let optionsCount = OptionLine.allCases.count
    static let moreOptionsLine = OptionLine.moreOptions.rawValue
    /// `bgmtype`'s values in the order right steps through them.
    static let musicTypes = ["midi", "cd", "none"]

    mutating func pressOptions(
        _ key: Key, context: MenuContext, interpreter: inout CommandInterpreter, effects: inout Effects
    ) {
        switch key {
        case .escape: open(.main, context: context)
        case .enter:
            playsEnterSound = true
            switch OptionLine(rawValue: optionsCursor) {
            case .customizeControls: open(.keys, context: context)
            case .console: effects.togglesConsole = true
            case .defaults: effects.commands = ["exec default.cfg\n"]
            case .video: open(.video, context: context)
            case .moreOptions: open(.moreOptions, context: context)
            default: adjustSetting(by: 1, context: context, interpreter: &interpreter, effects: &effects)
            }
            return
        case .upArrow, .downArrow:
            Self.move(&optionsCursor, by: key == .downArrow ? 1 : -1, count: Self.optionsCount, effects: &effects)
        case .leftArrow: adjustSetting(by: -1, context: context, interpreter: &interpreter, effects: &effects)
        case .rightArrow: adjustSetting(by: 1, context: context, interpreter: &interpreter, effects: &effects)
        default: break
        }
        if optionsCursor == Self.moreOptionsLine, !showsMoreOptions {
            optionsCursor = key == .upArrow ? OptionLine.video.rawValue : 0
        }
    }

    /// M_AdjustSliders. Each value steps in the C's `float` state with `double` steps, and `Cvar_SetValue`
    /// writes it with `%f`.
    private func adjustSetting(
        by direction: Int, context: MenuContext, interpreter: inout CommandInterpreter, effects: inout Effects
    ) {
        effects.sounds.append(MenuSound.slider)
        let variables = interpreter.variables
        func number(_ name: String) -> Float { HexenNumber.value(of: variables.value(named: name) ?? "0") }
        func set(_ name: String, _ value: Float) {
            interpreter.setVariable(named: name, to: String(format: "%f", Double(value)))
        }
        func stepped(_ name: String, by step: Double, within range: ClosedRange<Float>) {
            let value = Float(Double(number(name)) + Double(direction) * step)
            set(name, min(max(value, range.lowerBound), range.upperBound))
        }
        switch OptionLine(rawValue: optionsCursor) {
        // SCR_CalcRefdef stops the view at 110; the slider still goes to 120, as in C.
        case .screenSize:
            stepped("viewsize", by: 10, within: 30...120)
            effects.changesViewSize = true
        case .brightness: stepped("gamma", by: -0.05, within: 0.5...1)
        case .mouseSpeed: stepped("sensitivity", by: 0.5, within: 1...11)
        case .musicType:
            let current = Self.musicTypes.firstIndex(of: (variables.value(named: "bgmtype") ?? "").lowercased()) ?? 2
            interpreter.setVariable(named: "bgmtype", to: Self.musicTypes[(current + 3 + direction) % 3])
        case .musicVolume: stepped("bgmvolume", by: 0.1, within: 0...1)
        case .soundVolume: stepped("volume", by: 0.1, within: 0...1)
        case .alwaysRun:
            let speed: Float = number("cl_forwardspeed") > 200 ? 200 : 400
            set("cl_forwardspeed", speed)
            set("cl_backspeed", speed)
        case .invertMouse: set("m_pitch", -number("m_pitch"))
        case .lookspring: set("lookspring", number("lookspring") == 0 ? 1 : 0)
        case .lookstrafe: set("lookstrafe", number("lookstrafe") == 0 ? 1 : 0)
        case .crosshair: set("crosshair", number("crosshair") == 0 ? 1 : 0)
        // The C queues the button command without a newline; the newline keeps it from running into the next.
        case .mouseLook: effects.commands.append(context.isMouseLooking ? "-mlook\n" : "+mlook\n")
        default: break
        }
    }
}
