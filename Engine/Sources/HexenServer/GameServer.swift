// SPDX-License-Identifier: GPL-2.0-or-later
// Follows Raven's SV_MAIN.C (SV_SpawnServer, SV_SendReconnect), HOST.C (Host_ServerFrame,
// SV_DropClient) and SV_USER.C (SV_RunClients).
import Foundation
import HexenAssets
import HexenFoundation
import HexenNetworking
import HexenVM

/// A running level: its HexenC machine and the server around it. The host owns one and runs a
/// frame of it each host frame; clients talk to it only through the connections of a `ServerNetwork`.
public struct GameServer: Sendable {
    /// The level's HexenC state. Read it to inspect entities; the server changes it.
    public internal(set) var machine: VirtualMachine
    var runtime: ServerRuntime

    /// `SV_SpawnServer`: loads a level, runs its spawn functions and two physics frames, makes
    /// the baselines and sends the server info to clients already connected.
    ///
    /// - Parameters:
    ///   - consoleVariables: the host's console variables; `skill`, `deathmatch`, `coop` and the
    ///     `sv_` variables are read from here, and `consoleVariables` gives back their new values.
    ///   - maximumClients: `svs.maxclients`, 1 to 16; a level change keeps the previous level's.
    ///   - missionPack: `hipnotic` or `rogue` when that pack is the game.
    ///   - previous: the level being left, whose clients stay connected and whose `serverflags`
    ///     carry over. `nil` for a new game, which clears the flags as `map` does.
    ///   - startSpot: the `info_player_start` target a level change named (`sv.startspot`).
    public init(
        level name: String, map: BSPMap, program: HexenProgram, resources: (any LevelResourceProvider)?,
        consoleVariables: [String: String], random: HexenRandomGenerator, maximumClients: Int = 1,
        previous: GameServer? = nil, startSpot: String = "", missionPack: MissionPack? = nil
    ) throws(VirtualMachineError) {
        let maxClients = previous?.runtime.maxClients ?? min(max(maximumClients, 1), ServerRuntime.maximumClientLimit)
        var variables = consoleVariables
        let skill = Self.settleSkill(in: &variables)
        var spawner = LevelSpawner(program: program, resources: resources)
        Self.configure(
            &spawner.settings, variables: variables, skill: skill, startSpot: startSpot,
            serverFlags: previous?.runtime.serverFlags ?? 0, clientSlots: maxClients)
        spawner.random = random
        let (level, host) = try spawner.spawn(
            entities: map.entities, submodelBounds: map.submodels.map(\.cullingBounds), named: name
        ) { builtins throws(VirtualMachineError) in
            try Self.makeRuntime(builtins, map: map, levelName: name, program: program, maxClients: maxClients)
        }
        machine = level.machine
        runtime = host
        runtime.serverFlags = spawner.settings.serverFlags
        runtime.missionPack = missionPack
        runtime.skill = Int(skill)
        runtime.music = level.music
        runtime.startSpot = startSpot
        carryOver(from: previous, variables: variables)
        try lift { (server: inout Self) throws(VirtualMachineError.Fault) in
            try server.start()
        }
    }

    /// Clears `deathmatch` in a coop game and clamps `skill`, returning the skill the level runs at.
    /// HeXen II rounds `skill + 0.1` and allows 0 to 4 (WinQuake: `+ 0.5`, 0 to 3).
    private static func settleSkill(in variables: inout [String: String]) -> Int32 {
        if HexenNumber.value(of: variables["coop"] ?? "0") != 0 { variables["deathmatch"] = "0.000000" }
        let requestedSkill = Double(HexenNumber.value(of: variables["skill"] ?? "1"))
        let skill = min(max((requestedSkill + 0.1).truncatedToInt32, 0), 4)
        variables["skill"] = String(format: "%f", Double(skill))
        return skill
    }

    /// The spawn settings a new level reads from the console variables.
    private static func configure(
        _ settings: inout LevelSpawner.Settings, variables: [String: String], skill: Int32, startSpot: String,
        serverFlags: Float, clientSlots: Int
    ) {
        settings.skill = Float(skill)
        settings.playerClass = HexenNumber.value(of: variables["_cl_playerclass"] ?? "0")
        settings.randomClass = HexenNumber.value(of: variables["randomclass"] ?? "0")
        settings.startSpot = startSpot
        settings.deathmatch = HexenNumber.value(of: variables["deathmatch"] ?? "0")
        settings.coop = HexenNumber.value(of: variables["coop"] ?? "0")
        settings.serverFlags = serverFlags
        settings.clientSlots = clientSlots
        settings.consoleVariables = variables
    }

    /// Keeps the previous level's clients and objectives, or sets a new deathmatch game's objectives.
    private mutating func carryOver(from previous: GameServer?, variables: [String: String]) {
        if let previous {
            runtime.clients = previous.runtime.clients
            for index in runtime.clients.indices { runtime.clients[index].enterNewLevel() }
            // `info_mask` and `info_mask2` are engine globals that only `map` clears.
            runtime.objectiveMasks = previous.runtime.objectiveMasks
        } else if HexenNumber.value(of: variables["coop"] ?? "0") == 0
            && HexenNumber.value(of: variables["deathmatch"] ?? "0") != 0
        {
            runtime.objectiveMasks = [0, 0x8000_0000]  // Host_Map_f's deathmatch objectives.
        }
    }

    /// SV_SpawnServer up to the end of ED_LoadFromFile: the level as its spawn functions leave it, run with
    /// the level builtins and HeXen II's collision so spawn functions may trace lines and drop to the floor.
    /// For the reference spawn trace.
    public static func spawnLevel(
        named name: String, map: BSPMap, program: HexenProgram, resources: (any LevelResourceProvider)?,
        settings: LevelSpawner.Settings = LevelSpawner.Settings(), recordsTrace: Bool
    ) throws(VirtualMachineError) -> SpawnedLevel {
        var spawner = LevelSpawner(program: program, resources: resources, settings: settings)
        spawner.recordsTrace = recordsTrace
        return try spawner.spawn(
            entities: map.entities, submodelBounds: map.submodels.map(\.cullingBounds), named: name
        ) { builtins throws(VirtualMachineError) in
            do throws(VirtualMachineError.Fault) {
                return try SpawnHost(levelBuiltins: builtins, map: map, program: program)
            } catch {
                throw VirtualMachineError(error)
            }
        }.level
    }

    private static func makeRuntime(
        _ builtins: LevelBuiltins, map: BSPMap, levelName: String, program: HexenProgram, maxClients: Int
    ) throws(VirtualMachineError) -> ServerRuntime {
        do {
            return try ServerRuntime(
                levelBuiltins: builtins, map: map, levelName: levelName, program: program, maxClients: maxClients)
        } catch {
            throw VirtualMachineError(error)
        }
    }

    /// The end of `SV_SpawnServer`, once the entities exist.
    private mutating func start() throws(VirtualMachineError.Fault) {
        runtime.isActive = true
        runtime.frameTime = 0.1
        try runtime.runPhysics(machine: &machine)
        try runtime.runPhysics(machine: &machine)
        try runtime.createBaselines(machine: machine)
        for index in runtime.clients.indices where runtime.clients[index].isActive {
            try runtime.sendServerInfo(to: index, machine: machine)
        }
    }

    /// `SV_SendReconnect`: the message sent to every client before a level is replaced.
    public static var reconnectMessage: [UInt8] {
        var message = NetworkMessageWriter()
        message.write(ServerCommand.stuffText.rawValue)
        message.writeString(bytes: Array("reconnect\n".utf8))
        return message.bytes
    }

    // MARK: Frames

    /// `Host_ServerFrame`: accepts new connections, runs the clients' commands, moves the world
    /// (unless paused or `runsWorld` is false, as when the menu or console is up in single
    /// player) and sends each client its messages.
    public mutating func runFrame(
        frameTime: Double, network: inout ServerNetwork, runsWorld: Bool
    ) throws(VirtualMachineError) {
        try lift { (server: inout Self) throws(VirtualMachineError.Fault) in
            try server.frame(frameTime: frameTime, network: &network, runsWorld: runsWorld)
        }
    }

    private mutating func frame(
        frameTime: Double, network: inout ServerNetwork, runsWorld: Bool
    ) throws(VirtualMachineError.Fault) {
        runtime.frameTime = frameTime
        machine.globals[runtime.globals.frameTime] = Float(frameTime)
        runtime.datagram.clear()
        try checkForNewClients(network: &network)
        try runClients(network: &network, runsWorld: runsWorld)
        if !runtime.isPaused && runsWorld { try runtime.runPhysics(machine: &machine) }
        try runtime.sendClientMessages(network: &network, machine: &machine)
    }

    /// `SV_RunClients`.
    private mutating func runClients(network: inout ServerNetwork, runsWorld: Bool) throws(VirtualMachineError.Fault) {
        for index in runtime.clients.indices where runtime.clients[index].isActive {
            runtime.currentPlayer = EntityID(index + 1)
            guard try runtime.readMessages(from: index, network: &network, machine: &machine) else {
                try dropClient(index, network: &network)
                continue
            }
            guard runtime.clients[index].isSpawned else {
                runtime.clients[index].command = MoveCommand()
                continue
            }
            if !runtime.isPaused && runsWorld { try runtime.think(client: index, machine: &machine) }
        }
    }

    /// `SV_SaveSpawnparms`, run by `changelevel` before the next level spawns.
    public mutating func saveSpawnParameters() throws(VirtualMachineError) {
        try lift { (server: inout Self) throws(VirtualMachineError.Fault) in
            try server.runtime.saveSpawnParameters(machine: &server.machine)
        }
    }

    mutating func lift(
        _ body: (inout Self) throws(VirtualMachineError.Fault) -> Void
    ) throws(VirtualMachineError) {
        do {
            try body(&self)
        } catch {
            throw VirtualMachineError(error)
        }
    }
}
