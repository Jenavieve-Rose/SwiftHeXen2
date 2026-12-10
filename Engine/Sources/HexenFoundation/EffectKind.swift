// SPDX-License-Identifier: GPL-2.0-or-later
// Numbers follow Raven's CL_EFFECT.C (CE_*); lifetimes follow its SV_ParseEffect.

/// The effects the server starts and clients draw (`CE_*`), shared by the server's effect slots
/// and the client that draws them.
public enum EffectKind: UInt8, Sendable, CaseIterable {
    case rain = 1
    case fountain
    case quake
    case whiteSmoke
    case blueSpark
    case yellowSpark
    case smallCircleExplosion
    case bigCircleExplosion
    case smallWhiteFlash
    case whiteFlash
    case yellowRedFlash
    case blueFlash
    case smallBlueFlash
    case redFlash
    case smallExplosion
    case largeExplosion
    case floorExplosion
    case riderDeath
    case blueExplosion
    case greenSmoke
    case greySmoke
    case redSmoke
    case slowWhiteSmoke
    case redSpark
    case greenSpark
    case teleportSmoke1
    case teleportSmoke2
    case iceHit
    case medusaHit
    case mezzoReflect
    case floorExplosion2
    case crossbowExplosion
    case newExplosion
    case magicMissileExplosion
    case ghost
    case boneExplosion
    case redCloud
    case teleporterPuffs
    case teleporterBody
    case boneShard
    case boneShrapnel
    case flameStream
    case snow
    case gravityWell
    case bloodRainExplosion
    case acidMuzzleFlash
    case acidHit
    case smallFireWall
    case mediumFireWall
    case largeFireWall
    case lightningBallExplosion
    case acidSplat
    case acidExplosion
    case fireballBoom
    case chunk
    case bomb
    case brainBounce
    case lightningShock
    case flameWall
    case flameWall2
    case floorExplosion3
    case onFire

    /// How long the server keeps the effect's slot, as SV_ParseEffect sets `expire_time`; `nil`
    /// for the effects that last until `endeffect` (weather, fountains, quakes, the rider's death and
    /// gravity wells).
    public var lifetime: Float? {
        switch self {
        case .rain, .fountain, .quake, .riderDeath, .snow, .gravityWell: nil
        case .boneShard, .boneShrapnel: 10
        case .chunk: 3
        default: 1
        }
    }
}
