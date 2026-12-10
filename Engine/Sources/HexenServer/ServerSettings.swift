// SPDX-License-Identifier: GPL-2.0-or-later
// Defaults follow Raven's SV_PHYS.C, SV_USER.C, SV_MAIN.C, Pr_cmds.c, HOST.C and VIEW.C, whose
// cvars the server reads.
import HexenFoundation

/// The console variables the server reads, by name, with HeXen II's defaults.
public enum ServerVariable: String, CaseIterable, Sendable {
    case gravity = "sv_gravity"
    case friction = "sv_friction"
    case edgeFriction = "edgefriction"
    case stopSpeed = "sv_stopspeed"
    case maximumVelocity = "sv_maxvelocity"
    case noStep = "sv_nostep"
    case maximumSpeed = "sv_maxspeed"
    case acceleration = "sv_accelerate"
    case idealPitchScale = "sv_idealpitchscale"
    case aim = "sv_aim"
    case teamplay
    case deathmatch
    case coop
    case skill
    case pausable
    /// Read by the server's `V_CalcRoll`, which tilts a running player.
    case rollAngle = "cl_rollangle"
    case rollSpeed = "cl_rollspeed"
    /// How often, in sequences, players, monsters, missiles and everything else are sent (SV_MAIN.C).
    case updatePlayers = "sv_update_player"
    case updateMonsters = "sv_update_monsters"
    case updateMissiles = "sv_update_missiles"
    case updateOthers = "sv_update_misc"
    /// `sv_ce_scale`: when above 0, effects go only to clients near enough (cl_effect.c).
    case effectScale = "sv_ce_scale"
    /// `sys_quake2`: when 0, brush models are traced unturned, whatever their angles (WORLD.C).
    case quake2Features = "sys_quake2"

    public var defaultValue: String {
        switch self {
        case .gravity: "800"
        case .friction: "4"
        case .edgeFriction: "2"
        case .stopSpeed: "100"
        case .maximumVelocity: "2000"
        case .maximumSpeed: "640"
        case .acceleration: "10"
        case .idealPitchScale: "0.8"
        case .aim: "0.93"
        case .skill, .pausable, .quake2Features: "1"
        case .rollAngle: "2.0"
        case .rollSpeed: "200"
        case .updatePlayers, .updateMonsters, .updateMissiles, .updateOthers: "1"
        case .noStep, .teamplay, .deathmatch, .coop, .effectScale: "0"
        }
    }

    /// Whether the server announces changes to every player (`cvar_t.server`).
    public var isAnnounced: Bool {
        switch self {
        case .gravity, .friction, .maximumSpeed, .teamplay: true
        default: false
        }
    }
}

/// The numeric values of the server's console variables, read once whenever they change.
struct ServerSettings: Sendable {
    private var values: [ServerVariable: Float] = [:]

    init(_ variables: [String: String]) {
        for variable in ServerVariable.allCases {
            values[variable] = HexenNumber.value(of: variables[variable.rawValue] ?? variable.defaultValue)
        }
    }

    subscript(_ variable: ServerVariable) -> Float { values[variable] ?? 0 }

    /// The defaults, merged under any values already set.
    static func defaults(merging variables: [String: String]) -> [String: String] {
        var merged = Dictionary(uniqueKeysWithValues: ServerVariable.allCases.map { ($0.rawValue, $0.defaultValue) })
        merged.merge(variables) { _, set in set }
        return merged
    }
}
