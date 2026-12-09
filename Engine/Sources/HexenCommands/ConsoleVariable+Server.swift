// SPDX-License-Identifier: GPL-2.0-or-later
// Names and defaults follow Raven Software's HeXen II SV_MAIN.C, SV_PHYS.C, SV_USER.C and Pr_cmds.c.

extension ConsoleVariable {
    public static let maximumVelocity = ConsoleVariable("sv_maxvelocity", defaultValue: "2000")
    public static let gravity = ConsoleVariable("sv_gravity", defaultValue: "800", announcesChanges: true)
    public static let friction = ConsoleVariable("sv_friction", defaultValue: "4", announcesChanges: true)
    public static let edgeFriction = ConsoleVariable("edgefriction", defaultValue: "2")
    public static let stopSpeed = ConsoleVariable("sv_stopspeed", defaultValue: "100")
    public static let maximumSpeed = ConsoleVariable("sv_maxspeed", defaultValue: "640", announcesChanges: true)
    public static let acceleration = ConsoleVariable("sv_accelerate", defaultValue: "10")
    public static let idealPitchScale = ConsoleVariable("sv_idealpitchscale", defaultValue: "0.8")
    public static let idealRollScale = ConsoleVariable("sv_idealrollscale", defaultValue: "0.8")
    public static let aim = ConsoleVariable("sv_aim", defaultValue: "0.93")
    public static let noStep = ConsoleVariable("sv_nostep", defaultValue: "0")
    public static let walkPitch = ConsoleVariable("sv_walkpitch", defaultValue: "0")
    public static let flyPitch = ConsoleVariable("sv_flypitch", defaultValue: "20")
    public static let soundDistance = ConsoleVariable("sv_sound_distance", defaultValue: "800", isArchived: true)
    public static let updatePlayers = ConsoleVariable("sv_update_player", defaultValue: "1", isArchived: true)
    public static let updateMonsters = ConsoleVariable("sv_update_monsters", defaultValue: "1", isArchived: true)
    public static let updateMissiles = ConsoleVariable("sv_update_missiles", defaultValue: "1", isArchived: true)
    public static let updateOthers = ConsoleVariable("sv_update_misc", defaultValue: "1", isArchived: true)
    public static let effectScale = ConsoleVariable("sv_ce_scale", defaultValue: "0", isArchived: true)
    public static let effectMaximumSize = ConsoleVariable("sv_ce_max_size", defaultValue: "0", isArchived: true)
}
