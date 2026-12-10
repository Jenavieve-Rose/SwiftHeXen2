// SPDX-License-Identifier: GPL-2.0-or-later
// The status bar's console commands, which Raven's Sbar.c registers in SB_Init (InvLeft_f, InvRight_f,
// InvUse_f, InvOff_f, ShowInfoDown_f, ShowInfoUp_f, ShowDMDown_f, ShowDMUp_f, ToggleDM_f), and Screen.c's
// SCR_SizeUp_f and SCR_SizeDown_f, which also call SB_ViewSizeChanged.
import Foundation
import HexenClient
import HexenCommands
import HexenFoundation

extension LocalGame {
    /// Runs a status bar command. Returns false for any other command.
    mutating func runStatusBarCommand(_ name: String, variables: inout ConsoleVariables) -> Bool {
        switch name {
        case "invleft": client.selectInventoryLeft()
        case "invright": client.selectInventoryRight()
        case "invuse": if client.useInventory() { impulse = GameClient.useInventoryImpulse }
        case "invoff": client.hideInventory()
        case "+showinfo": client.showInformation()
        case "-showinfo": client.hideInformation(viewSize: Self.viewSize(variables))
        case "+showdm": client.showScores(true)
        case "-showdm": client.showScores(false)
        case "toggle_dm": Self.toggleDeathmatchMode(&variables)
        case "sizeup", "sizedown": changeViewSize(by: name == "sizeup" ? 10 : -10, variables: &variables)
        default: return false
        }
        return true
    }

    /// SCR_SizeUp_f and SCR_SizeDown_f: `viewsize` steps by 10 (SCR_CalcRefdef keeps it to 30...120 and
    /// draws at most 110), then the bar follows.
    private mutating func changeViewSize(by step: Float, variables: inout ConsoleVariables) {
        let size = HexenNumber.value(of: variables.value(named: "viewsize") ?? "100")
        _ = variables.set("viewsize", to: String(format: "%g", Double(min(max(size + step, 30), 110))))
        client.viewSizeChanged(to: Self.viewSize(variables))
    }

    /// ToggleDM_f: `dm_mode` cycles 0, 1, 2. C changes the value without `Cvar_Set`; the port sets it.
    private static func toggleDeathmatchMode(_ variables: inout ConsoleVariables) {
        var mode = HexenNumber.value(of: variables.value(named: "dm_mode") ?? "1") + 1
        if mode > 2 { mode = 0 }
        _ = variables.set("dm_mode", to: String(format: "%g", Double(mode)))
    }

    static func viewSize(_ variables: ConsoleVariables) -> Float {
        HexenNumber.value(of: variables.value(named: "viewsize") ?? "100")
    }
}
