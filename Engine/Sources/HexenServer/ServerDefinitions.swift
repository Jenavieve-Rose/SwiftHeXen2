// SPDX-License-Identifier: GPL-2.0-or-later
// Values follow Raven's SERVER.H, which keeps WinQuake's server.h (MOVETYPE_*, SOLID_*, DAMAGE_*, FL_*, EF_*) and
// world.h (MOVE_*).

/// How an entity moves each frame (`movetype`).
public enum MoveType: Int32, Sendable {
    case none = 0
    case angleNoClip = 1
    case angleClip = 2
    case walk = 3
    case step = 4
    case fly = 5
    case toss = 6
    case push = 7
    case noClip = 8
    case flyMissile = 9
    case bounce = 10
    /// Bounces off walls at twice the speed, without gravity (SERVER.H).
    case bounceMissile = 11
    /// Declared but unused: HeXen II compiles its physics out, so it stops the level like an unknown type.
    case follow = 12
    /// A heavy object players push: monster physics (SERVER.H).
    case pushPull = 13
    /// Moves only through water, without gravity.
    case swim = 14
}

/// How other entities collide with an entity (`solid`).
public enum SolidKind: Int32, Sendable {
    /// Never collides.
    case notSolid = 0
    /// Touches, but never blocks.
    case trigger = 1
    case boundingBox = 2
    /// A box that slides along walls, as players and monsters do.
    case slidingBox = 3
    /// A brush model; needs `MoveType.push`.
    case bsp = 4
    /// Passes through monsters without slowing (SERVER.H).
    case phase = 5
}

/// Whether an entity can be hurt (`takedamage`). Raven renamed WinQuake's `DAMAGE_AIM` to
/// `DAMAGE_YES`, which `aim` looks for, and the old `DAMAGE_YES` to `DAMAGE_NO_GRENADE`.
enum DamageKind: Float {
    case no = 0
    case yes = 1
    case noGrenade = 2
}

/// Entity flags (`flags`).
public struct EntityFlags: OptionSet, Sendable, Hashable {
    public let rawValue: Int32
    public init(rawValue: Int32) { self.rawValue = rawValue }

    public static let fly = EntityFlags(rawValue: 1)
    public static let swim = EntityFlags(rawValue: 2)
    public static let conveyor = EntityFlags(rawValue: 4)
    public static let client = EntityFlags(rawValue: 8)
    public static let inWater = EntityFlags(rawValue: 16)
    public static let monster = EntityFlags(rawValue: 32)
    public static let godMode = EntityFlags(rawValue: 64)
    public static let noTarget = EntityFlags(rawValue: 128)
    public static let item = EntityFlags(rawValue: 256)
    public static let onGround = EntityFlags(rawValue: 512)
    public static let partialGround = EntityFlags(rawValue: 1024)
    public static let waterJump = EntityFlags(rawValue: 2048)
    public static let jumpReleased = EntityFlags(rawValue: 4096)
    /// Moves along with a push-pull object's chain, turning with it (`FL_MOVECHAIN_ANGLE`, SERVER.H).
    public static let moveChainAngle = EntityFlags(rawValue: 32768)
    /// A flier that aims for its enemy's face, which makes `SV_movestep` walk it (`FL_HUNTFACE`).
    public static let huntFace = EntityFlags(rawValue: 65536)
    /// A flier or swimmer that keeps its height, which makes `SV_movestep` walk it (`FL_NOZ`).
    public static let noZ = EntityFlags(rawValue: 131072)
    /// `SV_StepDirection` leaves every trace in the `trace_*` globals (`FL_SET_TRACE`).
    public static let setTrace = EntityFlags(rawValue: 262144)
}

/// What a trace collides with (`MOVE_NORMAL`, `MOVE_NOMONSTERS`, `MOVE_MISSILE`).
public enum MoveKind: Int32, Sendable {
    case normal = 0
    /// Only brush models block.
    case noMonsters = 1
    /// Monsters are 15 units larger on every side, so missiles hit them more easily.
    case missile = 2
    /// A move that must end in water, or it does not happen (WORLD.H).
    case water = 3
    /// Only brush models block, and monsters are larger as for missiles.
    case phase = 4
}
