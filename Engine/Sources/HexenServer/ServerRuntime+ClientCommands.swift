// SPDX-License-Identifier: GPL-2.0-or-later
// Follows Raven's SV_USER.C (SV_ReadClientMessage's command list) and Host_cmd.c (Host_God_f,
// Host_Notarget_f, Host_Noclip_f, Host_Name_f, Host_Class_f, Host_Color_f, Host_Kill_f,
// Host_Pause_f, Host_PreSpawn_f, Host_Begin_f, Host_Say_f, Host_Give_f) as run for a client.
import HexenAssets
import HexenCommands
import HexenFoundation
import HexenVM

extension ServerRuntime {
    /// The commands a client may run on the server, matched as case-insensitive prefixes in
    /// this order, as SV_USER.C does before it runs the line. `fly` passes the check, but HeXen II
    /// registers no such command, so it does nothing.
    private static let clientCommandPrefixes = [
        "status", "god", "notarget", "fly", "name", "playerclass", "noclip", "say", "say_team", "tell", "color",
        "kill", "pause", "spawn", "begin", "prespawn", "kick", "ping", "give", "ban",
    ]

    /// One `clc_stringcmd`. Lines that do not start with an allowed command are ignored.
    mutating func runClientCommand(_ line: String, from index: Int, machine: inout VirtualMachine)
        throws(VirtualMachineError.Fault)
    {
        let lowered = line.lowercased()
        guard Self.clientCommandPrefixes.contains(where: { lowered.hasPrefix($0) }) else { return }
        let words = CommandTokenizer.words(in: line)
        guard let name = words.first?.lowercased() else { return }
        currentPlayer = EntityID(index + 1)
        let arguments = Array(words.dropFirst())
        switch name {
        case "god" where allowsCheats(coop: true, machine):
            toggle(.godMode, named: "godmode", for: index, machine: &machine)
        case "notarget" where allowsCheats(coop: false, machine):
            toggle(.noTarget, named: "notarget", for: index, machine: &machine)
        case "noclip" where allowsCheats(coop: true, machine): toggleNoClip(for: index, machine: &machine)
        case "name": rename(index, to: arguments, machine: &machine)
        case "playerclass": try changeClass(index, to: arguments, machine: &machine)
        case "color": recolor(index, arguments, machine: &machine)
        case "kill": try kill(index, machine: &machine)
        case "pause": try togglePause(index, machine: machine)
        case "prespawn": preSpawn(index)
        case "spawn": try spawnPlayer(index, machine: &machine)
        case "begin": if clients[index].isActive { clients[index].isSpawned = true }
        case "say", "say_team": try say(arguments, from: index, machine: machine)
        case "give" where allowsCheats(coop: false, machine): give(arguments, to: index, machine: &machine)
        default: break  // Status, tell, kick, ping and ban are not supported yet.
        }
    }

    /// `SV_ClientPrintf`: a line on one client's console.
    mutating func clientPrint(_ text: String, to index: Int) {
        clients[index].message.write(ServerCommand.print.rawValue)
        clients[index].message.writeString(bytes: NetworkMessage.bytes(of: text) ?? Array(text.utf8))
    }

    /// Whether the cheats are open: never in deathmatch, nor above skill 2, and for `god` and
    /// `noclip` not in a cooperative game either. Raven lets a privileged client through, and no
    /// client is privileged on this server.
    private func allowsCheats(coop blocksCoop: Bool, _ machine: VirtualMachine) -> Bool {
        let isCoop = blocksCoop && machine.globals[globals.coop] != 0
        return machine.globals[globals.deathmatch] == 0 && !isCoop && skill <= 2
    }

    private mutating func toggle(
        _ flag: EntityFlags, named name: String, for index: Int, machine: inout VirtualMachine
    ) {
        let entity = EntityID(index + 1)
        var flags = machine.entities.flags(entity, fields)
        flags.formSymmetricDifference(flag)
        machine.entities.setFlags(flags, of: entity, fields)
        clientPrint("\(name) \(flags.contains(flag) ? "ON" : "OFF")\n", to: index)
    }

    private mutating func toggleNoClip(for index: Int, machine: inout VirtualMachine) {
        let entity = EntityID(index + 1)
        let isOn = machine.entities.moveType(entity, fields) != .noClip
        machine.entities[entity, fields.moveType] = Float((isOn ? MoveType.noClip : .walk).rawValue)
        clientPrint("noclip \(isOn ? "ON" : "OFF")\n", to: index)
    }

    /// Host_Class_f for a client. A client that already has a class, or a loaded game, keeps the
    /// class its entity holds; PF_setclass sets both first so its change goes through. Then
    /// `ClassChangeWeapon` and `svc_updateclass` to everyone.
    private mutating func changeClass(_ index: Int, to arguments: [String], machine: inout VirtualMachine)
        throws(VirtualMachineError.Fault)
    {
        guard !arguments.isEmpty else { return }
        let entity = EntityID(index + 1)
        var newClass = Float(HexenNumber.value(of: arguments.joined(separator: " ")))
        if isLoadedGame || clients[index].playerClass != 0 {
            let entityClass = machine.entities[entity, fields.playerClass]
            if entityClass != 0 {
                newClass = entityClass
            } else if clients[index].playerClass != 0 {
                newClass = clients[index].playerClass
            }
        }
        clients[index].playerClass = newClass
        machine.entities[entity, fields.playerClass] = newClass
        machine.globals[globals.selfEntity] = entity
        try run(machine.globals[globals.classChangeWeapon], machine: &machine)
        reliableDatagram.write(ServerCommand.updateClass.rawValue)
        reliableDatagram.write(UInt8(index))
        reliableDatagram.write(UInt8(truncatingIfNeeded: newClass.truncatedToInt32))
    }

    /// Host_Name_f for a client: names are cut to 15 characters and announced to everyone.
    private mutating func rename(_ index: Int, to arguments: [String], machine: inout VirtualMachine) {
        guard !arguments.isEmpty else { return }
        let requested = arguments.count == 1 ? arguments[0] : arguments.joined(separator: " ")
        let cut = Array((NetworkMessage.bytes(of: requested) ?? []).prefix(15))
        // Host_Name_f zaps everything from a `{`, which the console reads as a colour code.
        let newName = String(decoding: cut.prefix { $0 != UInt8(ascii: "{") }, as: UTF8.self)
        if cut.contains(UInt8(ascii: "{")) { print("Illegal char in name removed!\n") }
        let oldName = clients[index].name
        if !oldName.isEmpty && oldName != "unconnected" && oldName != newName {
            print("\(oldName) renamed to \(newName)\n")
        }
        clients[index].name = newName
        machine.entities[EntityID(index + 1), fields.netName] = machine.strings.allocate(newName)
        reliableDatagram.write(ServerCommand.updateName.rawValue)
        reliableDatagram.write(UInt8(index))
        reliableDatagram.writeString(bytes: NetworkMessage.bytes(of: newName) ?? [])
    }

    /// Host_Color_f for a client: shirt and pants colors, each 0–13; the pants pick the team.
    private mutating func recolor(_ index: Int, _ arguments: [String], machine: inout VirtualMachine) {
        guard let first = arguments.first else { return }
        var top = HexenNumber.leadingInteger(of: first)
        var bottom = arguments.count == 1 ? top : HexenNumber.leadingInteger(of: arguments[1])
        top = min(top & 15, 13)
        bottom = min(bottom & 15, 13)
        clients[index].colors = top * 16 + bottom
        machine.entities[EntityID(index + 1), fields.team] = Float(bottom + 1)
        reliableDatagram.write(ServerCommand.updateColors.rawValue)
        reliableDatagram.write(UInt8(index))
        reliableDatagram.write(UInt8(truncatingIfNeeded: clients[index].colors))
    }

    /// Host_Kill_f for a client: `ClientKill`, unless already dead.
    private mutating func kill(_ index: Int, machine: inout VirtualMachine) throws(VirtualMachineError.Fault) {
        let entity = EntityID(index + 1)
        guard machine.entities[entity, fields.health] > 0 else {
            return clientPrint("Can't suicide -- allready dead!\n", to: index)
        }
        setTime(&machine)
        machine.globals[globals.selfEntity] = entity
        try run(machine.globals[globals.clientKill], machine: &machine)
    }

    private mutating func togglePause(_ index: Int, machine: VirtualMachine) throws(VirtualMachineError.Fault) {
        guard settings[.pausable] != 0 else { return clientPrint("Pause not allowed.\n", to: index) }
        isPaused.toggle()
        let name = try machine.strings.string(machine.entities[EntityID(index + 1), fields.netName])
        broadcastPrint("\(name) \(isPaused ? "paused" : "unpaused") the game\n")
        reliableDatagram.write(ServerCommand.setPause.rawValue)
        reliableDatagram.write(UInt8(isPaused ? 1 : 0))
    }

    /// Host_PreSpawn_f: the static entities and baselines, then sign-on stage 2.
    private mutating func preSpawn(_ index: Int) {
        guard !clients[index].isSpawned else { return print("prespawn not valid -- allready spawned\n") }
        clients[index].message.writeBytes(levelBuiltins.signon.bytes)
        clients[index].message.write(ServerCommand.signOnNumber.rawValue)
        clients[index].message.write(UInt8(2))
        clients[index].sendsSignon = true
    }

    /// Host_Say_f: `name: text` to every spawned client.
    private mutating func say(_ arguments: [String], from index: Int, machine: VirtualMachine)
        throws(VirtualMachineError.Fault)
    {
        guard !arguments.isEmpty else { return }
        broadcastPrint("\u{1}\(clients[index].name): \(arguments.joined(separator: " "))\n")
    }

    /// Host_Give_f: Raven commented out every ammunition letter, so only weapon digits
    /// (`IT_SHOTGUN << (digit - 2)` into `items`) and `h` for health remain.
    private func give(_ arguments: [String], to index: Int, machine: inout VirtualMachine) {
        guard let first = arguments.first?.utf8.first else { return }
        let amount = Float(HexenNumber.leadingInteger(of: arguments.count > 1 ? arguments[1] : ""))
        let player = EntityID(index + 1)
        if (UInt8(ascii: "2")...UInt8(ascii: "9")).contains(first) {
            let items = fields.items
            let bits: Int32 = 1 << (Int32(first) - Int32(UInt8(ascii: "2")))
            machine.entities[player, items] = Float(machine.entities[player, items].truncatedToInt32 | bits)
        } else if first == UInt8(ascii: "h") {
            machine.entities[player, fields.health] = amount
        }
    }
}
