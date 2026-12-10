// SPDX-License-Identifier: GPL-2.0-or-later
// Follows Raven's SV_MAIN.C (SV_ConnectClient, SV_SendServerinfo, SV_SaveSpawnparms) and
// SV_USER.C (SV_ReadClientMessage, SV_ReadClientMove).
import HexenCommands
import HexenFoundation
import HexenNetworking
import HexenVM

extension ServerRuntime {
    /// `SV_ConnectClient`: fills a slot for a new connection and sends the server info. HeXen II
    /// runs no SetNewParms, so the spawn parameters stay zero unless a saved game set them.
    mutating func connectClient(_ index: Int, machine: inout VirtualMachine) throws(VirtualMachineError.Fault) {
        let loadedParameters = clients[index].spawnParameters
        clients[index] = ClientSlot()
        clients[index].name = "unconnected"
        clients[index].isActive = true
        if isLoadedGame { clients[index].spawnParameters = loadedParameters }
        try sendServerInfo(to: index, machine: machine)
    }

    /// `SV_SendServerinfo`: the version banner, protocol, game type, level title, precache
    /// lists, CD track, MIDI name and view entity, then sign-on stage 1.
    mutating func sendServerInfo(to index: Int, machine: VirtualMachine) throws(VirtualMachineError.Fault) {
        var message = NetworkMessageWriter()
        message.write(ServerCommand.print.rawValue)
        message.writeString(bytes: [2] + Array("\nVERSION 1.12 SERVER (\(programCRC) CRC)".utf8))
        message.write(ServerCommand.serverInfo.rawValue)
        message.write(HexenProtocol.version)
        message.write(UInt8(maxClients))
        if settings[.coop] == 0 && settings[.deathmatch] != 0 {
            message.write(HexenProtocol.deathmatchGame)
            message.write(Int16(kingOfTheHill))
        } else {
            message.write(HexenProtocol.cooperativeGame)
        }
        message.writeString(bytes: try levelTitle(machine: machine))
        for model in levelBuiltins.modelPrecache.dropFirst() { message.writeString(bytes: Array(model.utf8)) }
        message.write(UInt8(0))
        for sound in levelBuiltins.soundPrecache.dropFirst() { message.writeString(bytes: Array(sound.utf8)) }
        message.write(UInt8(0))
        message.write(ServerCommand.cdTrack.rawValue)
        message.write(music.cdTrack)
        message.write(music.cdTrack)
        message.write(ServerCommand.midiName.rawValue)
        message.writeString(bytes: Array(music.midiName.utf8))
        message.write(ServerCommand.setView.rawValue)
        message.write(Int16(index + 1))
        message.write(ServerCommand.signOnNumber.rawValue)
        message.write(UInt8(1))
        clients[index].message.writeBytes(message.bytes)
        clients[index].sendsSignon = true
        clients[index].isSpawned = false
    }

    /// The world's `message` names a line of `strings.txt`; a level without one shows its `netname`.
    private func levelTitle(machine: VirtualMachine) throws(VirtualMachineError.Fault) -> [UInt8] {
        let number = machine.entities[.world, fields.message]
        let lines = machine.localizedStrings
        if number > 0 && number <= Float(lines.count) {
            return Array(try machine.strings.bytes(of: lines[Int(number.truncatedToInt32) - 1]))
        }
        return Array(try machine.strings.bytes(of: machine.entities[.world, fields.netName]))
    }

    /// `SV_SaveSpawnparms`: before a level change, only the server flags are kept; HeXen II's
    /// SetChangeParms call is commented out.
    mutating func saveSpawnParameters(machine: inout VirtualMachine) throws(VirtualMachineError.Fault) {
        serverFlags = machine.globals[globals.serverFlags]
    }

    /// `SV_ReadClientMessage`: runs every message the client sent since the last frame.
    /// Returns `false` when the client disconnected or sent something unreadable.
    mutating func readMessages(
        from index: Int, network: inout ServerNetwork, machine: inout VirtualMachine
    ) throws(VirtualMachineError.Fault) -> Bool {
        guard let connection = clients[index].connection else { return false }
        while true {
            let received: ChannelMessage
            switch network.receive(from: connection) {
            case .idle: return true
            case .closed:
                print("SV_ReadClientMessage: NET_GetMessage failed\n")
                return false
            case .message(let message): received = message
            }
            guard try runCommands(in: received.bytes, from: index, machine: &machine) else { return false }
        }
    }

    /// The commands in one message from the client. Returns `false` when the client disconnected
    /// or sent something unreadable.
    private mutating func runCommands(
        in bytes: [UInt8], from index: Int, machine: inout VirtualMachine
    ) throws(VirtualMachineError.Fault) -> Bool {
        var reader = NetworkMessageReader(bytes)
        while !reader.isAtEnd {
            guard clients[index].isActive else { return false }
            guard let command = try? reader.read(Int8.self) else { return badRead() }
            switch ClientCommand(rawValue: UInt8(bitPattern: command)) {
            case .nop: break
            case .stringCommand:
                guard let line = try? reader.readString() else { return badRead() }
                try runClientCommand(line, from: index, machine: &machine)
            case .disconnect: return false
            case .move:
                do {
                    try readMove(from: &reader, for: index, machine: &machine)
                } catch {
                    return badRead()
                }
            case .inventorySelect:
                guard let slot = try? reader.read(UInt8.self) else { return badRead() }
                machine.entities[EntityID(index + 1), fields.inventory] = Float(slot)
            case .frame:
                guard let frame = try? reader.read(UInt8.self), let sequence = try? reader.read(UInt8.self) else {
                    return badRead()
                }
                clients[index].frames.lastFrame = frame
                clients[index].frames.lastSequence = sequence
            case .bad, nil:
                print("SV_ReadClientMessage: unknown command char\n")
                return false
            }
        }
        return true
    }

    private mutating func badRead() -> Bool {
        print("SV_ReadClientMessage: badread\n")
        return false
    }

    /// `SV_ReadClientMove`: view angles, movement, buttons (attack, jump and crouch), impulse and
    /// the light level the client sees the player in.
    private mutating func readMove(
        from reader: inout NetworkMessageReader, for index: Int, machine: inout VirtualMachine
    ) throws(NetworkMessageError) {
        _ = try reader.readFloat()  // The client's time, used only for ping.
        var angles = SIMD3<Float>.zero
        for axis in 0..<3 { angles[axis] = Float(Double(try reader.read(Int8.self)) * (360.0 / 256)) }
        let entity = EntityID(index + 1)
        machine.entities[entity, fields.viewAngle] = angles
        clients[index].command = MoveCommand(
            forward: Float(try reader.read(Int16.self)), side: Float(try reader.read(Int16.self)),
            up: Float(try reader.read(Int16.self)))
        let buttons = try reader.read(UInt8.self)
        machine.entities[entity, fields.attackButton] = Float(buttons & 1)
        machine.entities[entity, fields.jumpButton] = Float((buttons & 2) >> 1)
        let crouched: Int32 = 4096  // FL2_CROUCHED (Server.h).
        let moreFlags = machine.entities[entity, fields.moreFlags].truncatedToInt32
        machine.entities[entity, fields.moreFlags] = Float(
            buttons & 4 != 0 ? moreFlags | crouched : moreFlags & ~crouched)
        let impulse = try reader.read(UInt8.self)
        if impulse != 0 { machine.entities[entity, fields.impulse] = Float(impulse) }
        machine.entities[entity, fields.lightLevel] = Float(try reader.read(UInt8.self))
    }
}
