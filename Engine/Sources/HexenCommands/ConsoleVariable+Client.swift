// SPDX-License-Identifier: GPL-2.0-or-later
// Names and defaults follow Raven Software's HeXen II CL_MAIN.C, CL_INPUT.C and Sbar.c.

extension ConsoleVariable {
    public static let deathmatchMode = ConsoleVariable("dm_mode", defaultValue: "1", isArchived: true)
    public static let barSpeed = ConsoleVariable("barspeed", defaultValue: "5")
    public static let statusBarTemporary = ConsoleVariable("sbtemp", defaultValue: "5")
    public static let playerName = ConsoleVariable("_cl_name", defaultValue: "player", isArchived: true)
    public static let playerColor = ConsoleVariable("_cl_color", defaultValue: "0", isArchived: true)
    public static let playerClass = ConsoleVariable("_cl_playerclass", defaultValue: "5", isArchived: true)
    public static let upSpeed = ConsoleVariable("cl_upspeed", defaultValue: "200")
    public static let forwardSpeed = ConsoleVariable("cl_forwardspeed", defaultValue: "200", isArchived: true)
    public static let backSpeed = ConsoleVariable("cl_backspeed", defaultValue: "200", isArchived: true)
    public static let sideSpeed = ConsoleVariable("cl_sidespeed", defaultValue: "225")
    public static let runSpeedFactor = ConsoleVariable("cl_movespeedkey", defaultValue: "2.0")
    public static let yawSpeed = ConsoleVariable("cl_yawspeed", defaultValue: "140")
    public static let pitchSpeed = ConsoleVariable("cl_pitchspeed", defaultValue: "150")
    public static let runTurnFactor = ConsoleVariable("cl_anglespeedkey", defaultValue: "1.5")
    public static let showNetwork = ConsoleVariable("cl_shownet", defaultValue: "0")
    public static let noInterpolation = ConsoleVariable("cl_nolerp", defaultValue: "0")
    public static let lookSpring = ConsoleVariable("lookspring", defaultValue: "0", isArchived: true)
    public static let lookStrafe = ConsoleVariable("lookstrafe", defaultValue: "0", isArchived: true)
    public static let sensitivity = ConsoleVariable("sensitivity", defaultValue: "3", isArchived: true)
    public static let mousePitch = ConsoleVariable("m_pitch", defaultValue: "0.022", isArchived: true)
    public static let mouseYaw = ConsoleVariable("m_yaw", defaultValue: "0.022", isArchived: true)
    public static let mouseForward = ConsoleVariable("m_forward", defaultValue: "1", isArchived: true)
    public static let mouseSide = ConsoleVariable("m_side", defaultValue: "0.8", isArchived: true)
    public static let prettyLights = ConsoleVariable("cl_prettylights", defaultValue: "1")
}
