// SPDX-License-Identifier: GPL-2.0-or-later
// Follows Raven's Host_cmd.c (SaveGamestate, LoadGamestate, RestoreClients): the server's half of
// hub travel. The host decides when each runs, as Host_Changelevel2_f and Host_Restart_f do.
import Foundation
import HexenAssets
import HexenFoundation
import HexenVM

extension GameServer {
    /// `FL_ARCHIVE_OVERRIDE` (Server.h): an edict SaveGamestate leaves out.
    private static let archiveOverride: Int32 = 1_048_576

    /// Whether PF_changelevel ran this frame (`svs.changelevel_issued`). SV_SpawnServer saves the
    /// players first when it did.
    public var isChangeLevelIssued: Bool { runtime.isChangeLevelIssued }

    /// SaveGamestate(false): the level, its effects, its globals and every edict after the world, with
    /// the comment Host_SavegameComment made and `skill.value` as the console holds it.
    public func savedLevel(comment: [UInt8], skill: Float) throws(VirtualMachineError) -> SavedLevel {
        do {
            var styles: [[UInt8]] = []
            for style in 0..<SavedLevel.lightStyleCount {
                if let pattern = runtime.levelBuiltins.lightStyles[style] {
                    styles.append(Array(try machine.strings.bytes(of: pattern)))
                } else {
                    styles.append(Array("m".utf8))
                }
            }
            let globals = SavedBlock.globals(text: try machine.savedGlobalsText())
            return SavedLevel(
                comment: comment, skill: skill, levelName: levelName, time: runtime.time, lightStyles: styles,
                effects: runtime.levelBuiltins.effects,
                blocks: [globals] + (try savedEntities(1..<machine.entities.count)))
        } catch {
            throw VirtualMachineError(error)
        }
    }

    /// SaveGamestate(true): the edict of each active player.
    public func savedClients() throws(VirtualMachineError) -> SavedClients {
        let numbers = runtime.clients.indices.filter { runtime.clients[$0].isActive }.map { $0 + 1 }
        do {
            return SavedClients(blocks: try savedEntities(numbers))
        } catch {
            throw VirtualMachineError(error)
        }
    }

    private func savedEntities(_ numbers: some Sequence<Int>) throws(VirtualMachineError.Fault) -> [SavedBlock] {
        var saved: [SavedBlock] = []
        for number in numbers {
            let entity = EntityID(number)
            if machine.entities[entity, runtime.fields.flags].truncatedToInt32 & Self.archiveOverride != 0 { continue }
            saved.append(.entity(number: number, text: try machine.savedText(of: entity)))
        }
        return saved
    }

    /// How LoadGamestate is reading: a returned-to level (mode 0), the players (1), a saved game
    /// (2), or the level a dead player restarts (3).
    public enum HubLoad: Sendable {
        case changeLevel, clients, loadGame, restart
    }

    /// LoadGamestate after SV_SpawnServer: the saved light styles, effects, globals and edicts
    /// replace the fresh level's, then the time. A returned-to level is paused until its player
    /// spawns; it and a restarted level take the server flags.
    public mutating func restore(_ saved: SavedLevel, as load: HubLoad) throws {
        for (style, pattern) in saved.lightStyles.enumerated() {
            runtime.levelBuiltins.setLightStyle(style, to: machine.strings.allocate(bytes: pattern))
        }
        runtime.levelBuiltins.effects = saved.effects
        runtime.consoleOutput += try loadBlocks(saved.blocks, as: load, file: SavedLevel.fileName(of: saved.levelName))
        runtime.time = saved.time
        if load == .changeLevel { runtime.isPaused = true }
        if load == .changeLevel || load == .restart {
            machine.globals[runtime.globals.serverFlags] = runtime.serverFlags
        }
    }

    /// RestoreClients after `clients.gip` is read: each active player's carried edict, then
    /// `ClientReEnter(time_diff)` with its name, colour and class set again.
    public mutating func reEnterClients(_ saved: SavedClients, timeDifference: Double) throws {
        runtime.consoleOutput += try loadBlocks(saved.blocks, as: .clients, file: SavedClients.fileName)
        try lift { (server: inout Self) throws(VirtualMachineError.Fault) in
            try server.runtime.reEnterClients(timeDifference: timeDifference, machine: &server.machine)
        }
    }

    /// The block loop of LoadGamestate. The globals are parsed and `startspot` kept. Each edict is
    /// cleared and parsed; every mode but a returned-to level marks it `stats_restored`; one in use
    /// is linked and its model index looked up again. As in Raven's, an edict past `sv.num_edicts` is
    /// parsed and linked without being counted, so it neither runs nor is saved again until
    /// allocation reaches and clears it. Raven leaves a freed edict linked; here it is unlinked.
    private mutating func loadBlocks(_ blocks: [SavedBlock], as load: HubLoad, file: String) throws -> String {
        let fields = runtime.fields
        var messages = ""
        for block in blocks {
            guard let parsed = try BSPMap.Entity.blocks(in: block.text, file: file).first else { continue }
            guard case .entity(let number, _) = block else {
                messages += try lift(machine.loadGlobals(parsed))
                machine.globals[runtime.globals.startSpot] = machine.strings.allocate(runtime.startSpot)
                continue
            }
            let entity = EntityID(number)
            try lift(machine.reserveEntity(entity))
            try lift(machine.loadEntity(parsed, into: entity))
            if load != .changeLevel { machine.entities[entity, fields.statsRestored] = 1 }
            guard !machine.entities.isMarkedFree(entity) else {
                runtime.world.unlink(entity)
                continue
            }
            try lift(runtime.link(entity, touchingTriggers: false, machine: &machine))
            let model = try lift(machine.strings.string(machine.entities[entity, fields.model]))
            if machine.entities[entity, fields.modelIndex] != 0 && !model.isEmpty {
                machine.entities[entity, fields.modelIndex] = Float(runtime.modelIndex(of: model))
            }
        }
        return messages
    }

    private func lift<Result>(_ body: @autoclosure () throws(VirtualMachineError.Fault) -> Result)
        throws(VirtualMachineError) -> Result
    {
        do {
            return try body()
        } catch {
            throw VirtualMachineError(error)
        }
    }
}

extension ServerRuntime {
    /// The ClientReEnter loop of RestoreClients.
    mutating func reEnterClients(timeDifference: Double, machine: inout VirtualMachine)
        throws(VirtualMachineError.Fault)
    {
        for index in clients.indices where clients[index].isActive {
            let entity = EntityID(index + 1)
            machine.entities[entity, fields.team] = Float((clients[index].colors & 15) + 1)
            machine.entities[entity, fields.netName] = machine.strings.allocate(clients[index].name)
            machine.entities[entity, fields.playerClass] = clients[index].playerClass
            setSpawnParameterGlobals(of: index, machine: &machine)
            setTime(&machine)
            machine.globals[globals.selfEntity] = entity
            machine.globals.setArgument(0, to: Float(timeDifference))
            try run(machine.globals[globals.clientReEnter], machine: &machine)
        }
    }
}
