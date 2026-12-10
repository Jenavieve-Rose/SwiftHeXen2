// SPDX-License-Identifier: GPL-2.0-or-later
// Bits from Raven's HeXen II MODEL.H (EF_ROCKET … EF_MIP_MAP_FAR).

/// The `flags` word of an alias model: the trail it leaves, how it is drawn, and whether it spins.
///
/// WinQuake had the first eight. HeXen II adds sixteen trails and draw modes stored in the model, and one bit
/// (`usesFarMipMap`) the renderer sets per frame rather than reading from the file.
public struct ModelFlags: OptionSet, Sendable, Hashable {
    public let rawValue: Int32
    public init(rawValue: Int32) { self.rawValue = rawValue }

    /// `EF_ROCKET`: a smoke trail.
    public static let rocketTrail = ModelFlags(rawValue: 1 << 0)
    /// `EF_GRENADE`: a grey smoke trail.
    public static let grenadeTrail = ModelFlags(rawValue: 1 << 1)
    /// `EF_GIB`: a blood trail.
    public static let bloodTrail = ModelFlags(rawValue: 1 << 2)
    /// `EF_ROTATE`: spins in place, like bonus items.
    public static let rotates = ModelFlags(rawValue: 1 << 3)
    /// `EF_TRACER`: a green split trail.
    public static let greenSplitTrail = ModelFlags(rawValue: 1 << 4)
    /// `EF_ZOMGIB`: a small blood trail.
    public static let smallBloodTrail = ModelFlags(rawValue: 1 << 5)
    /// `EF_TRACER2`: an orange split trail; the model also spins.
    public static let orangeSplitTrail = ModelFlags(rawValue: 1 << 6)
    /// `EF_TRACER3`: a purple trail.
    public static let purpleTrail = ModelFlags(rawValue: 1 << 7)
    /// `EF_FIREBALL`: a yellow translucent trail in all directions.
    public static let fireballTrail = ModelFlags(rawValue: 1 << 8)
    /// `EF_ICE`: a blue-white translucent trail that falls.
    public static let iceTrail = ModelFlags(rawValue: 1 << 9)
    /// `EF_MIP_MAP`: the model has a far mip-map skin.
    public static let hasFarMipMap = ModelFlags(rawValue: 1 << 10)
    /// `EF_SPIT`: a black translucent trail that darkens.
    public static let spitTrail = ModelFlags(rawValue: 1 << 11)
    /// `EF_TRANSPARENT`: drawn transparent.
    public static let transparent = ModelFlags(rawValue: 1 << 12)
    /// `EF_SPELL`: a vertical spray of particles.
    public static let spellSpray = ModelFlags(rawValue: 1 << 13)
    /// `EF_HOLEY`: solid, but colour 0 is a hole.
    public static let holey = ModelFlags(rawValue: 1 << 14)
    /// `EF_SPECIAL_TRANS`: translucent through the particle tint table.
    public static let specialTranslucent = ModelFlags(rawValue: 1 << 15)
    /// `EF_FACE_VIEW`: always turns to face the viewer.
    public static let facesView = ModelFlags(rawValue: 1 << 16)
    /// `EF_VORP_MISSILE`: trails at the top and bottom of the model.
    public static let vorpalMissileTrail = ModelFlags(rawValue: 1 << 17)
    /// `EF_SET_STAFF`: drifts slowly up and from side to side.
    public static let setStaffTrail = ModelFlags(rawValue: 1 << 18)
    /// `EF_MAGICMISSILE`: a trickle of blue-white particles that fall.
    public static let magicMissileTrail = ModelFlags(rawValue: 1 << 19)
    /// `EF_BONESHARD`: a trickle of brown particles that fall.
    public static let boneShardTrail = ModelFlags(rawValue: 1 << 20)
    /// `EF_SCARAB`: white translucent particles that fall slowly.
    public static let scarabTrail = ModelFlags(rawValue: 1 << 21)
    /// `EF_ACIDBALL`: green dripping acid.
    public static let acidBallTrail = ModelFlags(rawValue: 1 << 22)
    /// `EF_BLOODSHOT`: a trail of blood rain.
    public static let bloodShotTrail = ModelFlags(rawValue: 1 << 23)
    /// `EF_MIP_MAP_FAR`: set per frame by the renderer when the far mip-map skin is used.
    public static let usesFarMipMap = ModelFlags(rawValue: 1 << 24)

    /// All 25 flags `MODEL.H` defines.
    public static let all: ModelFlags = ModelFlags(rawValue: (1 << 25) - 1)
}
