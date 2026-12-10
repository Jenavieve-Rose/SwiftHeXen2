// SPDX-License-Identifier: GPL-2.0-or-later
// Names follow Raven's progdefs.h (globalvars_t).
import HexenVM

/// The globals the server reads and writes, resolved by name when a level starts.
struct ServerGlobals: Sendable {
    /// `NUM_SPAWN_PARMS`. HeXen II keeps the slots but never fills them: SetNewParms and
    /// SetChangeParms are commented out, so players carry their stats in `clients.gip` instead.
    static let spawnParameterCount = 16

    let selfEntity: GlobalVariable<EntityID>, other: GlobalVariable<EntityID>
    let time: GlobalVariable<Float>, frameTime: GlobalVariable<Float>, forceRetouch: GlobalVariable<Float>
    let mapName: GlobalVariable<StringReference>, deathmatch: GlobalVariable<Float>, coop: GlobalVariable<Float>
    let serverFlags: GlobalVariable<Float>, totalSecrets: GlobalVariable<Float>
    let totalMonsters: GlobalVariable<Float>, foundSecrets: GlobalVariable<Float>
    let killedMonsters: GlobalVariable<Float>, spawnParameters: [GlobalVariable<Float>]
    let startSpot: GlobalVariable<StringReference>, randomClass: GlobalVariable<Float>
    /// `parm3`, declared a string.
    let thirdSpawnParameter: GlobalVariable<StringReference>
    let forward: GlobalVariable<SIMD3<Float>>
    let traceAllSolid: GlobalVariable<Float>, traceStartSolid: GlobalVariable<Float>
    let traceFraction: GlobalVariable<Float>, traceEnd: GlobalVariable<SIMD3<Float>>
    let traceNormal: GlobalVariable<SIMD3<Float>>, traceDistance: GlobalVariable<Float>
    let traceEntity: GlobalVariable<EntityID>, traceInOpen: GlobalVariable<Float>
    let traceInWater: GlobalVariable<Float>, messageEntity: GlobalVariable<EntityID>
    /// The functions the engine calls by name.
    let startFrame: GlobalVariable<FunctionReference>, playerPreThink: GlobalVariable<FunctionReference>
    let playerPostThink: GlobalVariable<FunctionReference>, clientKill: GlobalVariable<FunctionReference>
    let clientConnect: GlobalVariable<FunctionReference>, putClientInServer: GlobalVariable<FunctionReference>
    let clientDisconnect: GlobalVariable<FunctionReference>, clientReEnter: GlobalVariable<FunctionReference>
    let classChangeWeapon: GlobalVariable<FunctionReference>

    init(_ program: HexenProgram) throws(VirtualMachineError.Fault) {
        selfEntity = try program.global("self")
        other = try program.global("other")
        time = try program.global("time")
        frameTime = try program.global("frametime")
        forceRetouch = try program.global("force_retouch")
        mapName = try program.global("mapname")
        deathmatch = try program.global("deathmatch")
        coop = try program.global("coop")
        serverFlags = try program.global("serverflags")
        totalSecrets = try program.global("total_secrets")
        totalMonsters = try program.global("total_monsters")
        foundSecrets = try program.global("found_secrets")
        killedMonsters = try program.global("killed_monsters")
        // `parm3` is a string in HeXen II's globals; the engine still copies a float's bits into it.
        var parameters: [GlobalVariable<Float>] = []
        for number in 1...Self.spawnParameterCount where number != 3 {
            parameters.append(try program.global("parm\(number)"))
        }
        spawnParameters = parameters
        thirdSpawnParameter = try program.global("parm3")
        startSpot = try program.global("startspot")
        randomClass = try program.global("randomclass")
        forward = try program.global("v_forward")
        traceAllSolid = try program.global("trace_allsolid")
        traceStartSolid = try program.global("trace_startsolid")
        traceFraction = try program.global("trace_fraction")
        traceEnd = try program.global("trace_endpos")
        traceNormal = try program.global("trace_plane_normal")
        traceDistance = try program.global("trace_plane_dist")
        traceEntity = try program.global("trace_ent")
        traceInOpen = try program.global("trace_inopen")
        traceInWater = try program.global("trace_inwater")
        messageEntity = try program.global("msg_entity")
        startFrame = try program.global("StartFrame")
        playerPreThink = try program.global("PlayerPreThink")
        playerPostThink = try program.global("PlayerPostThink")
        clientKill = try program.global("ClientKill")
        clientConnect = try program.global("ClientConnect")
        putClientInServer = try program.global("PutClientInServer")
        clientDisconnect = try program.global("ClientDisconnect")
        clientReEnter = try program.global("ClientReEnter")
        classChangeWeapon = try program.global("ClassChangeWeapon")
    }
}
