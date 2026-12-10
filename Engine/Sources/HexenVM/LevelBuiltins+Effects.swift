// SPDX-License-Identifier: GPL-2.0-or-later
// Follows Raven's cl_effect.c (SV_ParseEffect) and Pr_cmds.c (PF_starteffect, PF_endeffect).
import HexenFoundation

/// One of the server's continuous or short-lived effects (`sv.Effects`): rain, fountains,
/// explosions and the like, which clients draw themselves.
public struct EffectSlot: Sendable, Equatable {
    /// The slot, kind and payload, as `svc_start_effect` sends them.
    public let start: EffectStart
    /// `expire_time`: when the slot may be reused; `nil` for effects that last until `endeffect`.
    public let expiryTime: Float?

    public var kind: EffectKind { start.kind }

    public init(start: EffectStart, expiryTime: Float?) {
        self.start = start
        self.expiryTime = expiryTime
    }
}

extension LevelBuiltins {
    /// `MAX_EFFECTS`.
    public static let maximumEffects = 256

    /// PF_starteffect, up to SV_SendEffect: takes the first slot that is empty or whose time is up
    /// at `serverTime` (`sv.time`), stores the effect's parameters there, and returns the slot. The
    /// server sends the stored effect.
    @discardableResult
    public mutating func startEffect(in machine: inout VirtualMachine, at serverTime: Double)
        throws(VirtualMachineError.Fault) -> Int
    {
        let number = UInt8(truncatingIfNeeded: machine.globals.argument(0, as: Float.self).truncatedToInt32)
        guard
            let index = effects.indices.first(where: { index in
                guard let slot = effects[index] else { return true }
                return slot.expiryTime.map { Double($0) <= serverTime } ?? false
            })
        else { throw .programError("MAX_EFFECTS reached") }
        machine.globals.setReturnValue(Float(index))
        guard let kind = EffectKind(rawValue: number) else { throw .programError("SV_SendEffect: bad type") }
        let payload = Self.effectPayload(kind, arguments: machine.globals)
        effects[index] = EffectSlot(
            start: EffectStart(slot: index, kind: kind, payload: payload),
            expiryTime: kind.lifetime.map { Float(serverTime + Double($0)) })
        return index
    }

    /// PF_endeffect: frees the slot its second argument names, returning it when the slot held an
    /// effect (the server then sends `svc_end_effect`). Raven reads the first argument, then
    /// overwrites it with the second, and checks no range.
    public mutating func endEffect(in machine: inout VirtualMachine) throws(VirtualMachineError.Fault) -> Int? {
        let index = Int(machine.globals.argument(1, as: Float.self).truncatedToInt32)
        guard effects.indices.contains(index) else { throw .programError("bad effect \(index)") }
        guard effects[index] != nil else { return nil }
        effects[index] = nil
        return index
    }

    /// The parameters SV_ParseEffect copies out of `OFS_PARM1` onwards for each kind. Integer
    /// fields are `int` (or `unsigned char` for chunks) in `struct EffectT`, so floats truncate.
    static func effectPayload(_ kind: EffectKind, arguments globals: GlobalMemory) -> EffectStart.Payload {
        func vector(_ index: Int) -> SIMD3<Float> { globals.argument(index, as: SIMD3<Float>.self) }
        func number(_ index: Int) -> Float { globals.argument(index, as: Float.self) }
        func integer(_ index: Int) -> Int { Int(number(index).truncatedToInt32) }
        switch kind {
        case .rain:
            return .rain(
                minimum: vector(1), maximum: vector(2), size: vector(3), direction: vector(4), color: integer(5),
                count: integer(6), wait: number(7))
        case .snow:
            return .snow(
                minimum: vector(1), maximum: vector(2), flags: integer(3), direction: vector(4), count: integer(5))
        case .fountain:
            return .fountain(
                position: vector(1), angles: vector(2), moveDirection: vector(3), color: integer(4), count: integer(5))
        case .quake: return .quake(origin: vector(1), radius: number(2))
        case .acidMuzzleFlash, .flameStream, .flameWall, .flameWall2, .onFire:
            return .smoke(origin: vector(1), velocity: vector(2), frameLength: 0.05, frame: number(3))
        case _ where EffectKind.smokeKinds.contains(kind):
            return .smoke(origin: vector(1), velocity: vector(2), frameLength: number(3), frame: 0)
        case .gravityWell: return .gravityWell(origin: vector(1), color: integer(2), lifetime: number(3))
        case .teleporterBody: return .teleporterBody(origin: vector(1), velocity: vector(2), skin: number(3))
        case .boneShard, .boneShrapnel:
            // C copies the velocity into the angular velocity too.
            return .missile(origin: vector(1), velocity: vector(2), angles: vector(3), angularVelocity: vector(2))
        case .chunk:
            let material = Int(UInt8(truncatingIfNeeded: number(2).truncatedToInt32))
            let count = Int(UInt8(truncatingIfNeeded: number(4).truncatedToInt32))
            return .chunk(origin: vector(1), material: material, sourceVelocity: vector(3), count: count)
        default: return .burst(origin: vector(1))
        }
    }
}
