// SPDX-License-Identifier: GPL-2.0-or-later
// Payload layouts from Raven's cl_effect.c (SV_SendEffect, CL_ParseEffect), shared by the server that
// writes them and the client that reads them.

/// `svc_start_effect`: the server starts a client effect in one of 256 slots.
public struct EffectStart: Sendable, Equatable {
    /// What the effect's message carries after its slot and kind.
    public enum Payload: Sendable, Equatable {
        /// `CE_RAIN`: drops in a box, regenerated every `wait` seconds.
        case rain(
            minimum: SIMD3<Float>, maximum: SIMD3<Float>, size: SIMD3<Float>, direction: SIMD3<Float>, color: Int,
            count: Int, wait: Float)
        /// `CE_SNOW`: flakes in a box; `flags` are the `SFL_*` bits.
        case snow(minimum: SIMD3<Float>, maximum: SIMD3<Float>, flags: Int, direction: SIMD3<Float>, count: Int)
        /// `CE_FOUNTAIN`.
        case fountain(
            position: SIMD3<Float>, angles: SIMD3<Float>, moveDirection: SIMD3<Float>, color: Int, count: Int)
        /// `CE_QUAKE`: the view shakes within `radius` of `origin`.
        case quake(origin: SIMD3<Float>, radius: Float)
        /// The drifting sprite effects: smoke, clouds, flames and the ghost.
        case smoke(origin: SIMD3<Float>, velocity: SIMD3<Float>, frameLength: Float, frame: Float)
        /// The effects that need only a place: flashes, sparks, explosions, the rider's death and the
        /// teleporter puffs.
        case burst(origin: SIMD3<Float>)
        /// `CE_GRAVITYWELL`.
        case gravityWell(origin: SIMD3<Float>, color: Int, lifetime: Float)
        /// `CE_TELEPORTERBODY`: the player's model flying out of a teleporter.
        case teleporterBody(origin: SIMD3<Float>, velocity: SIMD3<Float>, skin: Float)
        /// `CE_BONESHARD` and `CE_BONESHRAPNEL`.
        case missile(
            origin: SIMD3<Float>, velocity: SIMD3<Float>, angles: SIMD3<Float>, angularVelocity: SIMD3<Float>)
        /// `CE_CHUNK`: debris of a material (`THINGTYPE_*`); at most 16 pieces are made.
        case chunk(origin: SIMD3<Float>, material: Int, sourceVelocity: SIMD3<Float>, count: Int)
    }

    /// The most effects a client tracks (`MAX_EFFECTS`).
    public static let slotCount = 256

    public var slot: Int
    public var kind: EffectKind
    public var payload: Payload

    public init(slot: Int, kind: EffectKind, payload: Payload) {
        self.slot = slot
        self.kind = kind
        self.payload = payload
    }
}

extension EffectKind {
    /// The kinds whose payload is `smoke`.
    public static let smokeKinds: Set<EffectKind> = [
        .whiteSmoke, .greenSmoke, .greySmoke, .redSmoke, .slowWhiteSmoke, .teleportSmoke1, .teleportSmoke2, .ghost,
        .redCloud, .acidMuzzleFlash, .flameStream, .flameWall, .flameWall2, .onFire,
    ]
}

extension EffectStart {
    /// `svc_start_effect`: the slot, the kind and the payload, as SV_SendEffect writes them.
    public func write(to message: inout NetworkMessageWriter) {
        message.write(ServerCommand.startEffect.rawValue)
        message.write(UInt8(truncatingIfNeeded: slot))
        message.write(kind.rawValue)
        func coordinates(_ vector: SIMD3<Float>) {
            for axis in 0..<3 { message.writeCoordinate(converting: vector[axis]) }
        }
        func floats(_ vector: SIMD3<Float>) {
            for axis in 0..<3 { message.writeFloat(vector[axis]) }
        }
        switch payload {
        case .rain(let minimum, let maximum, let size, let direction, let color, let count, let wait):
            for vector in [minimum, maximum, size, direction] { coordinates(vector) }
            message.write(Int16(truncatingIfNeeded: color))
            message.write(Int16(truncatingIfNeeded: count))
            message.writeFloat(wait)
        case .snow(let minimum, let maximum, let flags, let direction, let count):
            coordinates(minimum)
            coordinates(maximum)
            message.write(UInt8(truncatingIfNeeded: flags))
            coordinates(direction)
            message.write(UInt8(truncatingIfNeeded: count))
        case .fountain(let position, let angles, let moveDirection, let color, let count):
            coordinates(position)
            for axis in 0..<3 { message.writeAngle(converting: angles[axis]) }
            coordinates(moveDirection)
            message.write(Int16(truncatingIfNeeded: color))
            message.write(UInt8(truncatingIfNeeded: count))
        case .quake(let origin, let radius):
            coordinates(origin)
            message.writeFloat(radius)
        case .smoke(let origin, let velocity, let frameLength, let frame):
            coordinates(origin)
            floats(velocity)
            message.writeFloat(frameLength)
            message.writeFloat(frame)
        case .burst(let origin):
            coordinates(origin)
        case .gravityWell(let origin, let color, let lifetime):
            coordinates(origin)
            message.write(Int16(truncatingIfNeeded: color))
            message.writeFloat(lifetime)
        case .teleporterBody(let origin, let velocity, let skin):
            coordinates(origin)
            floats(velocity)
            message.writeFloat(skin)
        case .missile(let origin, let velocity, let angles, let angularVelocity):
            coordinates(origin)
            floats(velocity)
            floats(angles)
            floats(angularVelocity)
        case .chunk(let origin, let material, let sourceVelocity, let count):
            coordinates(origin)
            message.write(UInt8(truncatingIfNeeded: material))
            coordinates(sourceVelocity)
            message.write(UInt8(truncatingIfNeeded: count))
        }
    }

    /// Where `sv_ce_scale` measures the effect from and how far, before scaling, it reaches;
    /// `nil` for the effects every client gets (SV_SendEffect).
    public var reach: (origin: SIMD3<Float>, distance: Float)? {
        switch payload {
        case .rain, .snow, .fountain, .gravityWell: nil
        case .quake(let origin, _): (origin, 700)
        case .smoke(let origin, _, _, _): (origin, 250)
        case .burst(let origin):
            switch kind {
            case .riderDeath: nil
            case .teleporterPuffs: (origin, 350)
            default: (origin, 250)
            }
        case .teleporterBody(let origin, _, _): (origin, 350)
        case .missile(let origin, _, _, _), .chunk(let origin, _, _, _): (origin, 600)
        }
    }
}
