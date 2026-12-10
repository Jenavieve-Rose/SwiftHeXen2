// SPDX-License-Identifier: GPL-2.0-or-later
// Follows Raven's CL_EFFECT.C (SV_ParseEffect) and PR_CMDS.C (PF_starteffect, PF_endeffect).
import HexenFoundation

/// One of the server's continuous or short-lived effects (`sv.Effects`): rain, fountains,
/// explosions and the like, which clients draw themselves.
///
/// The slot and its lifetime are what HexenC can see: `starteffect` returns the slot's index, and a
/// slot whose time is up is reused. Sending the effect's parameters to clients is the server's.
public struct EffectSlot: Sendable, Equatable {
    public let kind: EffectKind
    /// When the slot may be reused; `nil` for effects that last until `endeffect`.
    public let expiryTime: Float?
}

extension LevelBuiltins {
    /// `MAX_EFFECTS`.
    public static let maximumEffects = 256

    /// PF_starteffect: takes the first slot that is empty or whose time is up, and returns its
    /// index. The kind is the first argument converted to a byte, as C stores it.
    mutating func startEffect(in machine: inout VirtualMachine) throws(VirtualMachineError.Fault) {
        let number = UInt8(truncatingIfNeeded: machine.globals.argument(0, as: Float.self).truncatedToInt32)
        let time = machine.globals[try require(machine.systemGlobals.time, "time")]
        guard
            let index = effects.indices.first(where: { index in
                guard let slot = effects[index] else { return true }
                return slot.expiryTime.map { $0 <= time } ?? false
            })
        else { throw .programError("MAX_EFFECTS reached") }
        guard let kind = EffectKind(rawValue: number) else { throw .programError("SV_SendEffect: bad type") }
        effects[index] = EffectSlot(kind: kind, expiryTime: kind.lifetime.map { time + $0 })
        machine.globals.setReturnValue(Float(index))
    }

    /// PF_endeffect: frees the slot its second argument names. (Raven reads the first argument,
    /// then overwrites it with the second.)
    mutating func endEffect(in machine: inout VirtualMachine) throws(VirtualMachineError.Fault) {
        let index = Int(machine.globals.argument(1, as: Float.self).truncatedToInt32)
        guard effects.indices.contains(index) else { throw .programError("bad effect \(index)") }
        effects[index] = nil
    }
}
