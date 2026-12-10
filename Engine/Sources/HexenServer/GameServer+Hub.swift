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

    /// `pr_global_struct->time` as `%f` text read back into a float, as the `.gip` files carry it.
    private static func roundedThroughText(_ value: Double) -> Float {
        Float(String(format: "%f", value)) ?? 0
    }

    /// SaveGamestate(false): the level, its globals and every edict after the world.
    public func savedLevel() throws(VirtualMachineError) -> HubState.Level {
        do {
            var styles: [[UInt8]] = []
            for style in 0..<LevelBuiltins.maximumLightStyles {
                if let pattern = runtime.levelBuiltins.lightStyles[style] {
                    styles.append(Array(try machine.strings.bytes(of: pattern)))
                } else {
                    styles.append(Array("m".utf8))
                }
            }
            return HubState.Level(
                skill: Self.roundedThroughText(Double(runtime.skill)), levelName: levelName,
                time: Self.roundedThroughText(runtime.time), lightStyles: styles,
                effects: runtime.levelBuiltins.effects,
                globalsText: try machine.savedGlobalsText(), entities: try savedEntities(1..<machine.entities.count))
        } catch {
            throw VirtualMachineError(error)
        }
    }

    /// SaveGamestate(true): the edict of each active player.
    public func savedClients() throws(VirtualMachineError) -> [HubState.SavedEntity] {
        let numbers = runtime.clients.indices.filter { runtime.clients[$0].isActive }.map { $0 + 1 }
        do {
            return try savedEntities(numbers)
        } catch {
            throw VirtualMachineError(error)
        }
    }

    private func savedEntities(_ numbers: some Sequence<Int>) throws(VirtualMachineError.Fault) -> [HubState
        .SavedEntity]
    {
        var saved: [HubState.SavedEntity] = []
        for number in numbers {
            let entity = EntityID(number)
            if machine.entities[entity, runtime.fields.flags].truncatedToInt32 & Self.archiveOverride != 0 { continue }
            saved.append(HubState.SavedEntity(number: number, text: try machine.savedText(of: entity)))
        }
        return saved
    }

    /// How LoadGamestate is reading: a returned-to level (mode 0), the players (1), or the level a
    /// dead player restarts (3).
    public enum HubLoad: Sendable {
        case changeLevel, clients, restart
    }

    /// LoadGamestate after SV_SpawnServer: the saved light styles, effects, globals and edicts
    /// replace the fresh level's, then the time and server flags. A returned-to level is paused
    /// until its player spawns.
    public mutating func restore(_ saved: HubState.Level, as load: HubLoad) throws {
        for (style, pattern) in saved.lightStyles.enumerated() {
            runtime.levelBuiltins.setLightStyle(style, to: machine.strings.allocate(bytes: pattern))
        }
        runtime.levelBuiltins.effects = saved.effects
        let file = saved.levelName + ".gip"
        if let globals = try BSPMap.Entity.blocks(in: saved.globalsText, file: file).first {
            runtime.consoleOutput += try lift(machine.loadGlobals(globals))
            machine.globals[runtime.globals.startSpot] = machine.strings.allocate(runtime.startSpot)
        }
        try loadEntities(saved.entities, as: load)
        runtime.time = Double(saved.time)
        if load == .changeLevel { runtime.isPaused = true }
        machine.globals[runtime.globals.serverFlags] = runtime.serverFlags
    }

    /// RestoreClients after `clients.gip` is read: each active player's carried edict, then
    /// `ClientReEnter(time_diff)` with its name, colour and class set again.
    public mutating func reEnterClients(_ saved: [HubState.SavedEntity], timeDifference: Double) throws {
        try loadEntities(saved, as: .clients)
        try lift { (server: inout Self) throws(VirtualMachineError.Fault) in
            try server.runtime.reEnterClients(timeDifference: timeDifference, machine: &server.machine)
        }
    }

    /// The edict loop of LoadGamestate. Each edict is cleared and parsed; every mode but a
    /// returned-to level marks it `stats_restored`; one in use is linked and its model index
    /// looked up again. Raven parses into edicts past `sv.num_edicts` without counting them and
    /// leaves a freed edict linked; here the count grows to cover them and a freed edict is unlinked.
    private mutating func loadEntities(_ saved: [HubState.SavedEntity], as load: HubLoad) throws {
        let fields = runtime.fields
        for entry in saved {
            let entity = EntityID(entry.number)
            if entry.number >= machine.entities.count { try lift(machine.setEntityCount(entry.number + 1)) }
            guard let block = try BSPMap.Entity.blocks(in: entry.text, file: "clients.gip").first else { continue }
            try lift(machine.loadEntity(block, into: entity))
            if load != .changeLevel { machine.entities[entity, fields.statsRestored] = 1 }
            guard !machine.entities.isFree(entity) else {
                runtime.world.unlink(entity)
                continue
            }
            try lift(runtime.link(entity, touchingTriggers: false, machine: &machine))
            let model = try lift(machine.strings.string(machine.entities[entity, fields.model]))
            if machine.entities[entity, fields.modelIndex] != 0 && !model.isEmpty {
                machine.entities[entity, fields.modelIndex] = Float(runtime.modelIndex(of: model))
            }
        }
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
