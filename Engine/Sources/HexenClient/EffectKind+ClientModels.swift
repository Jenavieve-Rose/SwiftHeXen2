// SPDX-License-Identifier: GPL-2.0-or-later
// The sprites and models Raven's cl_effect.c (CL_ParseEffect) gives each effect's entity.
import HexenFoundation

extension EffectKind {
    /// The kinds that play forward, then backward (`Flash`).
    static let flashKinds: Set<EffectKind> = [.whiteFlash, .blueFlash, .smallBlueFlash, .redFlash]

    /// The model of a smoke, flash or play-once effect, or `nil` for kinds without one fixed model
    /// (`CE_ONFIRE` picks one at random). Paths keep the C's spelling: pack lookups are case-sensitive.
    var effectModelPath: String? {
        if let name = smokeModelName ?? flashModelName ?? animationModelName { return "models/\(name)" }
        return nil
    }

    private var smokeModelName: String? {
        switch self {
        case .whiteSmoke, .slowWhiteSmoke: "whtsmk1.spr"
        case .greenSmoke: "grnsmk1.spr"
        case .greySmoke: "grysmk1.spr"
        case .redSmoke: "redsmk1.spr"
        case .teleportSmoke1: "telesmk1.spr"
        case .teleportSmoke2: "telesmk2.spr"
        case .redCloud: "rcloud.spr"
        case .flameStream: "flamestr.spr"
        case .acidMuzzleFlash: "muzzle1.spr"
        case .flameWall: "firewal1.spr"
        case .flameWall2: "firewal2.spr"
        case .ghost: "ghost.spr"
        default: nil
        }
    }

    private var flashModelName: String? {
        switch self {
        case .whiteFlash: "gryspt.spr"
        case .blueFlash: "bluflash.spr"
        case .smallBlueFlash: "sm_blue.spr"
        case .redFlash: "redspt.spr"
        default: nil
        }
    }

    private var animationModelName: String? {
        switch self {
        case .blueSpark: "bspark.spr"
        case .yellowSpark, .brainBounce: "spark.spr"
        case .smallCircleExplosion: "fcircle.spr"
        case .bigCircleExplosion: "xplod29.spr"
        case .smallWhiteFlash: "sm_white.spr"
        case .yellowRedFlash: "yr_flsh.spr"
        case .smallExplosion: "sm_expld.spr"
        case .largeExplosion: "bg_expld.spr"
        case .floorExplosion: "fl_expld.spr"
        case .floorExplosion3: "biggy.spr"
        case .blueExplosion: "xpspblue.spr"
        case .redSpark: "rspark.spr"
        case .greenSpark: "gspark.spr"
        case .iceHit: "icehit.spr"
        case .medusaHit: "medhit.spr"
        case .mezzoReflect: "mezzoref.spr"
        case .floorExplosion2: "flrexpl2.spr"
        case .crossbowExplosion: "xbowexpl.spr"
        case .newExplosion: "gen_expl.spr"
        case .magicMissileExplosion: "mm_expld.spr"
        case .boneExplosion: "bonexpld.spr"
        case .bloodRainExplosion: "xplsn_1.spr"
        case .acidHit: "axplsn_2.spr"
        case .acidSplat: "axplsn_1.spr"
        case .acidExplosion: "axplsn_5.spr"
        case .fireballBoom: "fboom.spr"
        case .bomb: "pow.spr"
        case .lightningBallExplosion: "Bluexp3.spr"
        case .smallFireWall: "firewal1.spr"
        case .mediumFireWall: "firewal5.spr"
        case .largeFireWall: "firewal4.spr"
        case .lightningShock: "vorpshok.mdl"
        default: nil
        }
    }

    /// How a smoke effect's sprite is drawn, after CL_ParseEffect's chain of overrides; `absoluteLight` is
    /// the C's `float` constant stored in `entity_t`'s `int abslight`, so 0.2 and 0.5 become 0.
    var smokeLook: (drawFlags: DrawFlags, absoluteLight: Int, usesMessageFrame: Bool) {
        switch self {
        case .redCloud, .flameWall: (DrawFlags(rawValue: 0), 0, false)
        case .acidMuzzleFlash, .ghost: (ClientEffects.translucentAbsoluteLight, 0, false)
        case .flameStream: (ClientEffects.translucentAbsoluteLight, 1, true)
        case .onFire: (ClientEffects.translucent, 1, true)
        default: (ClientEffects.translucent, 0, false)
        }
    }
}
