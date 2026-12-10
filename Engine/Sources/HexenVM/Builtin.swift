// SPDX-License-Identifier: GPL-2.0-or-later
// Slot numbering follows Raven's PR_CMDS.C (pr_builtin[]); HexenC names are the programs' own.

/// The engine functions HexenC can call, by slot number. A HexenC function whose first
/// statement is `-n` calls slot `n`.
///
/// `pr_builtin[]` has 114 slots. Slots Raven fills with `PF_Fixme` are `unassigned`, and calling
/// one is a fault; a number past the table is a different fault (`Bad builtin call number`).
public enum Builtin: Int, CaseIterable, Sendable {
    case unassigned0 = 0
    case makeVectors, setOrigin, setModel, setSize, lightStyleStatic
    case breakpoint, random, sound, normalize, error, objectError, vectorLength, vectorToYaw
    case spawn, remove, traceLine, checkClient, find, precacheSound, precacheModel
    case stuffCommand, findRadius, broadcastPrint, clientPrint, developerPrint
    case floatToString, vectorToString, coreDump, traceOn, traceOff, entityPrint, walkMove, traceArea
    case dropToFloor, lightStyle, roundToInteger, floor, ceiling
    case unassigned39
    case checkBottom, pointContents, particle2, absoluteValue, aim, consoleVariable, localCommand, nextEntity
    case particle, changeYaw, horizontalLength, vectorToAngles
    case writeByte, writeChar, writeShort, writeLong, writeCoordinate, writeAngle, writeString, writeEntity
    case developerPrintNumber, cosine, sine, advanceFrame, developerPrintVector, rewindFrame, setClass
    case moveToGoal, precacheFile, makeStatic, changeLevel, lightStyleValue
    case setConsoleVariable, centerPrint, ambientSound, precacheModel2, precacheSound2, precacheFile2
    case setSpawnParameters, drawPlaque, startRain, particleExplosion, moveStep, advanceWeaponFrame, squareRoot
    case particle3, particle4, setPuzzleModel, startEffect, endEffect, precachePuzzleModel
    case clampVector, localizedString, spawnTemporary, vectorFactor, vectorFactorRange
    case precacheSound3, precacheModel3, precacheFile3, matchAngleToSlope, updateInfoPlaque
    case precacheSound4, precacheModel4, precacheFile4, whiteFlash, updateSoundPosition, stopSound
    // QUAKE2-only builtins in the source; the released engine fills these with PF_Fixme.
    case unassigned107, unassigned108, unassigned109, unassigned110, unassigned111, unassigned112, unassigned113

    /// Who implements a builtin.
    public enum Provider: Sendable {
        /// `VirtualMachine` itself: math, strings and entity bookkeeping.
        case virtualMachine
        /// The level: precaching, models and sizes, light styles, console variables, the sign-on.
        case level
        /// The server's collision world (Phase 6): traces, moves and what fills a point.
        case world
        /// The server's messages to clients and the host (Phase 6).
        case server
        /// No function; calling the slot is a fault.
        case none
    }

    public var provider: Provider {
        switch self {
        case .unassigned0, .unassigned39, .unassigned107, .unassigned108, .unassigned109, .unassigned110,
            .unassigned111, .unassigned112, .unassigned113:
            .none
        case .makeVectors, .breakpoint, .random, .normalize, .error, .vectorLength, .vectorToYaw, .spawn,
            .remove, .find, .floatToString, .vectorToString, .traceOn, .traceOff, .roundToInteger,
            .floor, .ceiling, .absoluteValue, .nextEntity, .changeYaw, .horizontalLength, .vectorToAngles, .cosine,
            .sine, .advanceFrame, .rewindFrame, .advanceWeaponFrame, .squareRoot, .clampVector, .localizedString,
            .spawnTemporary, .vectorFactor, .vectorFactorRange, .coreDump, .entityPrint, .matchAngleToSlope:
            .virtualMachine
        case .setOrigin, .setModel, .setSize, .lightStyleStatic, .lightStyle, .startEffect, .endEffect, .precacheSound,
            .precacheModel, .precacheFile, .precacheModel2, .precacheSound2, .precacheFile2, .precacheSound3,
            .precacheModel3, .precacheFile3, .precacheSound4, .precacheModel4, .precacheFile4,
            .precachePuzzleModel, .setPuzzleModel, .makeStatic, .ambientSound, .consoleVariable,
            .setConsoleVariable, .developerPrint, .developerPrintNumber, .developerPrintVector, .objectError,
            .sound:
            .level
        case .traceLine, .traceArea, .checkClient, .walkMove, .dropToFloor, .checkBottom, .pointContents, .aim,
            .moveToGoal, .moveStep, .findRadius:
            .world
        default:
            .server
        }
    }

    /// The name the HexenC programs give the builtin.
    public var hexenCName: String {
        provider == .none ? "#\(rawValue)" : Self.names[rawValue]
    }

    private static let names = [
        "", "makevectors", "setorigin", "setmodel", "setsize", "lightstylestatic", "debugbreak", "random", "sound",
        "normalize", "error", "objerror", "vlen", "vectoyaw", "spawn", "remove", "traceline", "checkclient", "find",
        "precache_sound", "precache_model", "stuffcmd", "findradius", "bprint", "sprint", "dprint", "ftos", "vtos",
        "coredump", "traceon", "traceoff", "eprint", "walkmove", "tracearea", "droptofloor", "lightstyle", "rint",
        "floor", "ceil", "", "checkbottom", "pointcontents", "particle2", "fabs", "aim", "cvar", "localcmd",
        "nextent", "particle", "ChangeYaw", "vhlen", "vectoangles", "WriteByte", "WriteChar", "WriteShort",
        "WriteLong", "WriteCoord", "WriteAngle", "WriteString", "WriteEntity", "dprintf", "cos", "sin",
        "AdvanceFrame", "dprintv", "RewindFrame", "setclass", "movetogoal", "precache_file", "makestatic",
        "changelevel", "lightstylevalue", "cvar_set", "centerprint", "ambientsound", "precache_model2",
        "precache_sound2", "precache_file2", "setspawnparms", "plaque_draw", "rain_go", "particleexplosion",
        "movestep", "advanceweaponframe", "sqrt", "particle3", "particle4", "setpuzzlemodel", "starteffect",
        "endeffect", "precache_puzzle_model", "concatv", "getstring", "spawn_temp", "v_factor", "v_factorrange",
        "precache_sound3", "precache_model3", "precache_file3", "matchAngleToSlope", "updateInfoPlaque",
        "precache_sound4", "precache_model4", "precache_file4", "doWhiteFlash", "updateSoundPos", "stopSound",
    ]
}
