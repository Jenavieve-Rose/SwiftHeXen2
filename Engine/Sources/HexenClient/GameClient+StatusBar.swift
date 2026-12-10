// SPDX-License-Identifier: GPL-2.0-or-later
// The status bar's commands and the inventory selection follow Raven's Sbar.c (InvLeft_f, InvRight_f,
// InvUse_f, InvOff_f, Inv_Update, ShowInfoDown_f, ShowInfoUp_f, ShowDMDown_f, ShowDMUp_f, SB_InvChanged,
// SB_ViewSizeChanged, DrawArtifactInventory's time-out).
import HexenFoundation

extension GameClient {
    /// The impulse `invuse` sends with the next move: the game logic's "use inventory item" (IMPULSE.HC).
    public static let useInventoryImpulse: UInt8 = 23

    /// `invleft`: raises the row, or moves the selection left, with `misc/invmove.wav`.
    public mutating func selectInventoryLeft() {
        guard !isAtIntermission, state.inventory.moveLeft(time: state.time) else { return }
        localSounds.append("misc/invmove.wav")
    }

    /// `invright`: raises the row, or moves the selection right, with `misc/invmove.wav`.
    public mutating func selectInventoryRight() {
        guard !isAtIntermission, state.inventory.moveRight(time: state.time) else { return }
        localSounds.append("misc/invmove.wav")
    }

    /// `invuse`: sends the selection and lowers the row. Returns whether the caller should send impulse 23
    /// (`in_impulse = 23`): nothing happens with no artifact held or in an intermission.
    public mutating func useInventory() -> Bool {
        guard !isAtIntermission, !state.inventory.order.isEmpty else { return false }
        localSounds.append("misc/invuse.wav")
        sendInventorySelection(force: true)
        state.inventory.isShown = false
        return true
    }

    /// `invoff`: lowers the row without sending anything.
    public mutating func hideInventory() {
        state.inventory.isShown = false
    }

    /// `+showinfo`: the bar rises to show the information panel, with `misc/barmovup.wav`.
    public mutating func showInformation() {
        guard !statusBar.showsInformation, !isAtIntermission else { return }
        localSounds.append("misc/barmovup.wav")
        statusBar.targetHeight = StatusBarControls.totalHeight
        statusBar.showsInformation = true
    }

    /// `-showinfo`: the bar goes back down, with `misc/barmovdn.wav`. Unlike `+showinfo`, it always acts.
    public mutating func hideInformation(viewSize: Float) {
        statusBar.viewSizeChanged(viewSize: viewSize, isAtIntermission: isAtIntermission)
        localSounds.append("misc/barmovdn.wav")
        statusBar.showsInformation = false
    }

    /// `+showdm` and `-showdm`: the scores (or, outside deathmatch, the puzzle pieces) over the view.
    public mutating func showScores(_ isShown: Bool) {
        statusBar.showsScores = isShown
    }

    /// SB_ViewSizeChanged, which `sizeup`, `sizedown` and the options menu's screen size call. Setting
    /// `viewsize` any other way leaves the bar where it is, as in C.
    public mutating func viewSizeChanged(to viewSize: Float) {
        statusBar.viewSizeChanged(viewSize: viewSize, isAtIntermission: isAtIntermission)
    }

    /// The sounds the status bar asked for since the last call (`S_LocalSound`).
    public mutating func takeLocalSounds() -> [String] {
        defer { localSounds.removeAll() }
        return localSounds
    }

    /// Inv_Update: while the row is up, or when forced, the selection becomes `cl.v.inventory` (artifact + 1,
    /// 0 for none) and goes to the server as `clc_inv_select`. Unforced, it also lowers the row.
    mutating func sendInventorySelection(force: Bool) {
        guard state.inventory.isShown || force else { return }
        let selection = state.inventory.selectedArtifact.map { $0 + 1 } ?? 0
        state.status[.selectedInventory] = Float(selection)
        if !force { state.inventory.isShown = false }
        outgoing.write(ClientCommand.inventorySelect.rawValue)
        outgoing.write(UInt8(selection))
    }

    /// SB_InvChanged, after an `svc_update_inv` that changed an artifact count.
    mutating func inventoryCountsChanged() {
        if state.inventory.rebuild(from: state.status) { sendInventorySelection(force: true) }
    }

    /// DrawArtifactInventory's side effect, run where SB_Draw would run: once the row's time is up, or when
    /// nothing is held, the selection is sent and the row goes down.
    mutating func expireInventoryRow() {
        guard state.world != nil, !(1...12).contains(state.intermission), consoleHeight < 200 else { return }
        if Double(state.inventory.hideTime) < state.time || state.inventory.order.isEmpty {
            sendInventorySelection(force: false)
        }
    }
}
