// SPDX-License-Identifier: GPL-2.0-or-later
// The client half of Raven's `struct EffectT` (cl_effect.h): what one running effect remembers between frames.
// Times and vectors are `float`s in the C, so they are `Float` here.

/// One running client effect in a slot of `ClientEffects`. Entity numbers index `ClientEffects.entities`.
enum ClientEffect: Sendable {
    /// `CE_RAIN`: a box of drops, renewed every `wait` seconds.
    struct Rain: Sendable {
        var minimum: SIMD3<Float>
        var maximum: SIMD3<Float>
        var size: SIMD3<Float>
        var direction: SIMD3<Float>
        var color: Int
        var count: Int
        var wait: Float
        var sinceLastDrops: Float = 0
    }

    /// `CE_SNOW`: a box of flakes, renewed ten times a second while the camera is near.
    struct Snow: Sendable {
        var minimum: SIMD3<Float>
        var maximum: SIMD3<Float>
        var flags: Int
        var direction: SIMD3<Float>
        var count: Int
        var sinceLastFlakes: Float = 0
    }

    /// `CE_FOUNTAIN`: particles every frame, their velocities spread along the fountain's axes.
    struct Fountain: Sendable {
        var position: SIMD3<Float>
        var moveDirection: SIMD3<Float>
        var axes: AngleMath.Axes
        var color: Int
        var count: Int
    }

    /// The drifting sprites (`Smoke`): they move and animate once at their own frame rate.
    struct Smoke: Sendable {
        var entity: Int
        var velocity: SIMD3<Float>
        /// Seconds per frame; 0 means `HX_FRAME_TIME`.
        var frameLength: Float
        var elapsed: Float = 0
    }

    /// Sprites that play their animation once where they are.
    struct Animation: Sendable {
        var entity: Int
        /// `HX_FRAME_TIME`, or twice that for `CE_BG_CIRCLE_EXP`. A `double` in the C.
        var secondsPerFrame: Double
        var elapsed: Float = 0
    }

    /// Flashes play their animation forward, then backward (`Flash`).
    struct Flash: Sendable {
        var entity: Int
        var elapsed: Float = 0
        var isReversing = false
    }

    /// `CE_RIDER_DEATH`: seven seconds of growing particle rings, a white flash, then six more seconds.
    struct RiderDeath: Sendable {
        var origin: SIMD3<Float>
        var elapsed: Float = 0
        var stage = 0
    }

    /// `CE_GRAVITYWELL`: particles circling `origin` until the server time `lifetime`.
    struct GravityWell: Sendable {
        var origin: SIMD3<Float>
        var color: Int
        var lifetime: Float
        var elapsed: Float = 0
    }

    /// `CE_TELEPORTERPUFFS`: eight puffs drifting outward. A puff the entity list had no room for is `nil`.
    struct TeleporterPuffs: Sendable {
        var entities: [Int?]
        var velocities: [SIMD3<Float>]
        var elapsed: Float = 0
        /// `Teleporter.framelength`: always .05, but as a `float`.
        var frameLength = Float(0.05)
    }

    /// `CE_TELEPORTERBODY`: the teleport model spinning and shrinking.
    struct TeleporterBody: Sendable {
        var entity: Int?
        var elapsed: Float = 0
    }

    /// `CE_BONESHARD` and `CE_BONESHRAPNEL`: a model flying until the server ends the effect.
    struct Missile: Sendable {
        var entity: Int
        var velocity: SIMD3<Float>
        var angularVelocity: SIMD3<Float>
    }

    /// `CE_CHUNK`: up to 16 pieces of debris that fall for four seconds.
    struct Chunks: Sendable {
        struct Piece: Sendable {
            var entity: Int?
            var velocity = SIMD3<Float>.zero
        }

        var material: ChunkMaterial
        var pieces: [Piece]
        /// Three spins shared by the pieces in turn (`avel`).
        var angularVelocities: [SIMD3<Float>] = []
        var remaining = Float(4)
    }

    case rain(Rain)
    case snow(Snow)
    case fountain(Fountain)
    case quake(origin: SIMD3<Float>, radius: Float)
    case smoke(Smoke)
    case animation(Animation)
    /// `CE_LSHOCK`: a model that flickers between two skins and shrinks.
    case lightningShock(entity: Int)
    case flash(Flash)
    case riderDeath(RiderDeath)
    case gravityWell(GravityWell)
    case teleporterPuffs(TeleporterPuffs)
    case teleporterBody(TeleporterBody)
    case missile(Missile)
    case chunks(Chunks)

    /// The effect entities this effect owns, which `CL_FreeEffect` returns to the pool.
    var entities: [Int] {
        switch self {
        case .rain, .snow, .fountain, .quake, .riderDeath, .gravityWell: []
        case .smoke(let smoke): [smoke.entity]
        case .animation(let animation): [animation.entity]
        case .lightningShock(let entity): [entity]
        case .flash(let flash): [flash.entity]
        case .teleporterPuffs(let puffs): puffs.entities.compactMap { $0 }
        case .teleporterBody(let body): body.entity.map { [$0] } ?? []
        case .missile(let missile): [missile.entity]
        case .chunks(let chunks): chunks.pieces.compactMap(\.entity)
        }
    }
}
