// SPDX-License-Identifier: GPL-2.0-or-later
// Follows Raven's SV_MAIN.C (SV_SendClientDatagram, SV_UpdateToReliableMessages,
// SV_SendClientMessages) and Host_cmd.c (Host_Spawn_f).
import HexenFoundation
import HexenNetworking
import HexenVM

extension ServerRuntime {
    /// `SV_SendNop` and the sign-on keepalive: a client still loading hears from the server at
    /// least this often, in seconds.
    static let keepaliveInterval = 5.0

    /// `SV_SendClientMessages`: the unreliable update to each spawned client, a keepalive to one
    /// still signing on, then any reliable message the connection can take.
    mutating func sendClientMessages(network: inout ServerNetwork, machine: inout VirtualMachine)
        throws(VirtualMachineError.Fault)
    {
        updateToReliableMessages(machine: machine)
        for index in clients.indices where clients[index].isActive {
            guard let connection = clients[index].connection else { continue }
            if clients[index].isSpawned {
                guard try sendDatagram(to: index, over: connection, network: &network, machine: &machine) else {
                    dropCrashedClient(index, network: &network)
                    continue
                }
            } else if !clients[index].sendsSignon {
                if network.time - clients[index].lastMessageTime > Self.keepaliveInterval {
                    network.sendUnreliable([ServerCommand.nop.rawValue], to: connection)
                    clients[index].lastMessageTime = network.time
                }
                continue
            }
            guard !clients[index].message.isEmpty, network.canSendReliable(to: connection) else { continue }
            do {
                try network.sendReliable(clients[index].message.bytes, to: connection)
            } catch {
                print("Client message overflowed; dropping the client\n")
                dropCrashedClient(index, network: &network)
                continue
            }
            clients[index].message.clear()
            clients[index].lastMessageTime = network.time
            clients[index].sendsSignon = false
        }
        clearMuzzleFlashes(&machine.entities)
    }

    /// `SV_DropClient(true)` from inside the send loop: the connection is closed without goodbyes.
    private mutating func dropCrashedClient(_ index: Int, network: inout ServerNetwork) {
        if let connection = clients[index].connection { network.close(connection) }
        clients[index] = ClientSlot()
        clients[index].oldFrags = -999_999
    }

    /// `SV_SendClientDatagram`: the time, the player's view data and every visible entity, then
    /// the frame's sounds and particles and this client's own datagram if they fit. HeXen II's
    /// buffers hold `NET_MAXMESSAGE` bytes. Returns `false` when the connection is gone.
    private mutating func sendDatagram(
        to index: Int, over connection: ConnectionID, network: inout ServerNetwork, machine: inout VirtualMachine
    ) throws(VirtualMachineError.Fault) -> Bool {
        var message = NetworkMessageWriter()
        message.write(ServerCommand.time.rawValue)
        message.writeFloat(Float(time))
        let status = try writeClientData(forClient: index, to: &message, machine: &machine)
        clients[index].message.writeBytes(status)
        try writeEntities(forClient: index, to: &message, machine: machine)
        let limit = HexenProtocol.maximumNetworkMessage
        if message.count + datagram.count < limit { message.writeBytes(datagram.bytes) }
        if message.count + clients[index].datagram.count < limit { message.writeBytes(clients[index].datagram.bytes) }
        clients[index].datagram.clear()
        // A loopback queue that is full drops the update, as WinQuake's does; only a closed
        // network connection fails.
        return network.sendUnreliable(message.bytes, to: connection) || connection == .loopback
    }

    /// `SV_UpdateToReliableMessages`: announces frag changes, then copies the broadcast
    /// reliable messages into every client's message.
    private mutating func updateToReliableMessages(machine: VirtualMachine) {
        for index in clients.indices {
            let frags = machine.entities[EntityID(index + 1), fields.frags]
            guard Float(clients[index].oldFrags) != frags else { continue }
            for other in clients.indices where clients[other].isActive {
                clients[other].message.write(ServerCommand.updateFrags.rawValue)
                clients[other].message.write(UInt8(index))
                clients[other].message.write(Int16(truncatingIfNeeded: frags.truncatedToInt32))
            }
            clients[index].oldFrags = frags.truncatedToInt32
        }
        for index in clients.indices where clients[index].isActive {
            clients[index].message.writeBytes(reliableDatagram.bytes)
        }
        reliableDatagram.clear()
    }

    /// Host_Spawn_f: HexenC puts the player in the level, then the client gets names, classes,
    /// frags, colors, light styles, level totals, running effects, its view angle and status, and
    /// sign-on stage 3. A player whose stats came over from the last level keeps its edict.
    mutating func spawnPlayer(_ index: Int, machine: inout VirtualMachine) throws(VirtualMachineError.Fault) {
        guard !clients[index].isSpawned else { return print("Spawn not valid -- allready spawned\n") }
        let entity = EntityID(index + 1)
        clients[index].message.clear()  // Anything queued is dropped.
        isPaused = false
        let isRestored = machine.entities[entity, fields.statsRestored] != 0 && settings[.deathmatch] == 0
        if !isLoadedGame && !isRestored { try setUpPlayer(entity, index: index, machine: &machine) }
        try writeSpawnMessage(forClient: index, machine: &machine)
        clients[index].sendsSignon = true
    }

    /// Host_Spawn_f's new-player part: a fresh edict, the spawn parameters, `ClientConnect` and
    /// `PutClientInServer`. HeXen II leaves the colormap at 0 and sets the class.
    private mutating func setUpPlayer(_ entity: EntityID, index: Int, machine: inout VirtualMachine)
        throws(VirtualMachineError.Fault)
    {
        machine.entities.clear(entity)
        machine.entities[entity, fields.team] = Float((clients[index].colors & 15) + 1)
        machine.entities[entity, fields.netName] = machine.strings.allocate(clients[index].name)
        machine.entities[entity, fields.playerClass] = clients[index].playerClass
        setSpawnParameterGlobals(of: index, machine: &machine)
        setTime(&machine)
        machine.globals[globals.selfEntity] = entity
        try run(machine.globals[globals.clientConnect], machine: &machine)
        print("\(clients[index].name) entered the game\n")
        try run(machine.globals[globals.putClientInServer], machine: &machine)
    }

    /// What a newly spawned client is told, in its reliable message: the time, everyone's name,
    /// class, frags and colors, the light styles, the level totals, the running effects, its view
    /// angle, view data and status, and sign-on stage 3.
    private mutating func writeSpawnMessage(forClient index: Int, machine: inout VirtualMachine)
        throws(VirtualMachineError.Fault)
    {
        let entity = EntityID(index + 1)
        var message = NetworkMessageWriter()
        message.write(ServerCommand.time.rawValue)
        message.writeFloat(Float(time))
        writePlayerRoster(to: &message)
        writeLightStyles(to: &message, strings: machine.strings)
        let totals = [globals.totalSecrets, globals.totalMonsters, globals.foundSecrets, globals.killedMonsters]
        for (stat, total) in zip(UInt8(11)...14, totals) {
            message.write(ServerCommand.updateStat.rawValue)
            message.write(stat)
            message.write(machine.globals[total].truncatedToInt32)
        }
        writeRunningEffects(to: &message)
        let angles = machine.entities[entity, fields.angles]
        message.write(ServerCommand.setAngle.rawValue)
        message.writeAngle(converting: angles.x)
        message.writeAngle(converting: angles.y)
        message.writeAngle(converting: 0)
        let status = try writeClientData(forClient: index, to: &message, machine: &machine)
        message.writeBytes(status)
        message.write(ServerCommand.signOnNumber.rawValue)
        message.write(UInt8(3))
        clients[index].message.writeBytes(message.bytes)
    }

    /// Every client slot's name, class, frags and colors.
    private func writePlayerRoster(to message: inout NetworkMessageWriter) {
        for (number, client) in clients.enumerated() {
            message.write(ServerCommand.updateName.rawValue)
            message.write(UInt8(number))
            message.writeString(bytes: NetworkMessage.bytes(of: client.name) ?? [])
            message.write(ServerCommand.updateClass.rawValue)
            message.write(UInt8(number))
            message.write(NetworkEntityState.byte(client.playerClass))
            message.write(ServerCommand.updateFrags.rawValue)
            message.write(UInt8(number))
            message.write(Int16(truncatingIfNeeded: client.oldFrags))
            message.write(ServerCommand.updateColors.rawValue)
            message.write(UInt8(number))
            message.write(UInt8(truncatingIfNeeded: client.colors))
        }
    }

    /// Every light style's pattern, empty for a style no map or HexenC set.
    private func writeLightStyles(to message: inout NetworkMessageWriter, strings: StringTable) {
        for style in 0..<LevelBuiltins.maximumLightStyles {
            message.write(ServerCommand.lightStyle.rawValue)
            message.write(UInt8(style))
            let pattern = levelBuiltins.lightStyles[style].map { try? strings.bytes(of: $0) } ?? nil
            message.writeString(bytes: pattern ?? [])
        }
    }
}
