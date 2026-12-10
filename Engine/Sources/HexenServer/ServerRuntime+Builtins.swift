// SPDX-License-Identifier: GPL-2.0-or-later
// Dispatch follows Raven's Pr_cmds.c (pr_builtin[]). The spawn-time builtins live in HexenVM's
// LevelBuiltins; this adds linking, collision queries and messages to clients.
import HexenAssets
import HexenFoundation
import HexenVM

extension ServerRuntime {
    mutating func call(_ builtin: Builtin, machine: inout VirtualMachine) throws(VirtualMachineError.Fault) {
        levelBuiltins.recordCall(builtin)
        switch builtin {
        case .setOrigin, .setModel, .setSize, .setPuzzleModel:
            let entity = try machine.entities.validated(machine.globals.argument(0))
            try levelBuiltins.perform(builtin, machine: &machine)
            try link(entity, touchingTriggers: false, machine: &machine)
        case .remove:
            // PF_Remove refuses the world and the clients, and ED_Free unlinks what it frees.
            let entity = try machine.entities.validated(machine.globals.argument(0))
            try machine.performOwnBuiltin(builtin)
            if machine.entities.isFree(entity) { world.unlink(entity) }
        case .spawnTemporary:
            // ED_Alloc_Temp may take back a temporary edict still in use, through ED_Free.
            try machine.performOwnBuiltin(builtin)
            world.unlink(try machine.entities.validated(machine.globals.returnValue(as: EntityID.self)))
        case .makeStatic:
            let entity = try machine.entities.validated(machine.globals.argument(0))
            try levelBuiltins.perform(builtin, machine: &machine)
            world.unlink(entity)
        case .lightStyle: try lightStyle(machine: &machine)
        case .setConsoleVariable: try setConsoleVariable(machine: &machine)
        case .traceLine: try traceLine(machine: &machine)
        case .traceArea: try traceArea(machine: &machine)
        case .checkClient: try checkClient(machine: &machine)
        case .walkMove: try performWalkMove(machine: &machine)
        case .dropToFloor: try dropToFloor(machine: &machine)
        case .checkBottom:
            let entity = try machine.entities.validated(machine.globals.argument(0))
            machine.globals.setReturnValue(try hasGroundBelow(entity, machine: &machine) ? Float(1) : 0)
        case .pointContents:
            let contents = world.pointContents(at: machine.globals.argument(0))
            machine.globals.setReturnValue(Float(contents.rawValue))
        case .aim: try aim(machine: &machine)
        case .moveToGoal: try moveToGoal(machine: &machine)
        case .moveStep: try performMoveStep(machine: &machine)
        default: try callMessageBuiltin(builtin, machine: &machine)
        }
    }

    /// Pointer stores go to the reference trace while a level spawns with recording on.
    mutating func didStore(_ opcode: Opcode, entity: EntityID, fieldOffset: Int, machine: VirtualMachine) {
        levelBuiltins.didStore(opcode, entity: entity, fieldOffset: fieldOffset, machine: machine)
    }

    /// Builtins that write to clients or the host, then everything `LevelBuiltins` runs.
    private mutating func callMessageBuiltin(
        _ builtin: Builtin, machine: inout VirtualMachine
    ) throws(VirtualMachineError.Fault) {
        if try callHexenMessageBuiltin(builtin, machine: &machine) { return }
        switch builtin {
        case .sound: try sound(machine: &machine)
        case .broadcastPrint: try broadcastPrint(machine: machine)
        case .clientPrint: try clientPrint(command: .print, machine: &machine)
        case .centerPrint: try clientPrint(command: .centerPrint, machine: &machine)
        case .stuffCommand: try stuffCommand(machine: &machine)
        case .localCommand: hostCommands += try machine.strings.string(machine.globals.argument(0))
        case .particle: particle(machine: machine)
        case .writeByte, .writeChar, .writeShort, .writeLong, .writeCoordinate, .writeAngle, .writeString,
            .writeEntity:
            try write(builtin, machine: &machine)
        case .setSpawnParameters: try setSpawnParameters(machine: &machine)
        case .changeLevel: try changeLevel(machine: machine)
        case .findRadius: try findRadius(machine: &machine)
        case .entityPrint, .coreDump: break  // Debugging dumps print to the console only.
        default: try levelBuiltins.perform(builtin, machine: &machine)
        }
    }

    /// PF_changelevel (QUAKE2RJ): `changelevel map spot` for a new unit or episode, otherwise
    /// `changelevel2 map spot`, which keeps the levels of the hub. Only the first call a frame counts.
    private mutating func changeLevel(machine: VirtualMachine) throws(VirtualMachineError.Fault) {
        guard !isChangeLevelIssued else { return }
        isChangeLevelIssued = true
        let level = try machine.strings.string(machine.globals.argument(0))
        let spot = try machine.strings.string(machine.globals.argument(1))
        let newUnitOrEpisode: Int32 = 16 | 32  // SFL_NEW_UNIT and SFL_NEW_EPISODE (Server.h).
        let isNewUnit = machine.globals[globals.serverFlags].truncatedToInt32 & newUnitOrEpisode != 0
        hostCommands += "\(isNewUnit ? "changelevel" : "changelevel2") \(level) \(spot)\n"
    }

    /// PF_lightstyle: record the style, and once the level runs, send it to every client.
    private mutating func lightStyle(machine: inout VirtualMachine) throws(VirtualMachineError.Fault) {
        try levelBuiltins.perform(.lightStyle, machine: &machine)
        guard machine.isLevelActive else { return }
        let style = machine.globals.argument(0, as: Float.self).truncatedToInt32
        let pattern = try machine.strings.bytes(of: machine.globals.argument(1))
        for index in clients.indices where clients[index].isActive || clients[index].isSpawned {
            clients[index].message.write(ServerCommand.lightStyle.rawValue)
            clients[index].message.write(UInt8(truncatingIfNeeded: style))
            clients[index].message.writeString(bytes: pattern)
        }
    }

    /// PF_cvar_set through `Cvar_Set`: only registered variables change, and changes to the
    /// variables players care about are announced.
    private mutating func setConsoleVariable(machine: inout VirtualMachine) throws(VirtualMachineError.Fault) {
        let name = try machine.strings.string(machine.globals.argument(0))
        let value = try machine.strings.string(machine.globals.argument(1))
        guard let old = levelBuiltins.consoleVariables[name] else {
            return print("Cvar_Set: variable \(name) not found\n")
        }
        levelBuiltins.consoleVariables[name] = value
        settings = ServerSettings(levelBuiltins.consoleVariables)
        if ServerVariable(rawValue: name)?.isAnnounced == true, old != value, isActive {
            broadcastPrint("\"\(name)\" changed to \"\(value)\"\n")
        }
    }
}
