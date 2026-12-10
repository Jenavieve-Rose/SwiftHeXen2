// SPDX-License-Identifier: GPL-2.0-or-later
// Payload layouts from Raven's cl_effect.c (CL_ParseEffect).
import HexenFoundation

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
    static let smokeKinds: Set<EffectKind> = [
        .whiteSmoke, .greenSmoke, .greySmoke, .redSmoke, .slowWhiteSmoke, .teleportSmoke1, .teleportSmoke2, .ghost,
        .redCloud, .acidMuzzleFlash, .flameStream, .flameWall, .flameWall2, .onFire,
    ]
}
