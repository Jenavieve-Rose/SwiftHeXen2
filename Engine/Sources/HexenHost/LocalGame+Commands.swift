// SPDX-License-Identifier: GPL-2.0-or-later
// Follows Raven's Host_cmd.c (Host_Map_f, Host_Reconnect_f, Host_Name_f, Host_Class_f,
// Host_Color_f), SV_MAIN.C (SV_SpawnServer, SV_SendReconnect), CMD.C (Cmd_ForwardToServer),
// CL_INPUT.C (IN_Impulse) and VIEW.C (V_StartPitchDrift). Level travel is in LocalGame+Hub.swift.
import Foundation
import HexenAssets
import HexenClient
import HexenCommands
import HexenFoundation
import HexenNetworking
import HexenServer
import HexenVM

extension LocalGame {
    /// Commands the server runs for the player when the console forwards them.
    static let forwardedCommands = ["kill", "god", "notarget", "noclip", "fly", "pause", "say", "say_team", "give"]
    static let gameCommands = [
        "map", "changelevel", "changelevel2", "restart", "playerclass", "save", "load", "disconnect", "maxplayers",
        "sizeup", "sizedown", "startdemos", "playdemo", "timedemo",
        "stopdemo", "reconnect", "name", "color", "impulse", "centerview", "bf", "v_cshift", "connect", "listen",
        "port", "slist", "status", "create",
    ]

    /// Registers the game's commands, the server's variables and the Mac drivers' variables. The engine's own
    /// catalogue is already registered by `ConsoleVariables`.
    static func register(on interpreter: inout CommandInterpreter) {
        for name in gameCommands + forwardedCommands { interpreter.registerCommand(name) }
        for variable in ServerVariable.allCases {
            interpreter.registerVariable(ConsoleVariable(variable.rawValue, defaultValue: variable.defaultValue))
        }
        for variable in ConsoleVariable.macDriverVariables { interpreter.registerVariable(variable) }
    }

    mutating func run(_ command: ConsoleCommand, context: inout CommandContext) -> String {
        let name = command.name.lowercased()
        if Self.forwardedCommands.contains(name) { return forward(command) }
        if runStatusBarCommand(name, variables: &context.variables) { return "" }
        switch name {
        case "map": return startMap(command, variables: &context.variables)
        case "changelevel": return changeLevel(command, variables: &context.variables)
        case "changelevel2": return changeLevelInHub(command, variables: &context.variables)
        case "restart": return restart(command, variables: &context.variables)
        case "playerclass": return setPlayerClass(command, variables: &context.variables)
        case "save": return save(command, variables: context.variables)
        case "disconnect": disconnect()  // `CL_Disconnect_f`.
        case "maxplayers": return setMaximumPlayers(command, variables: &context.variables)
        case "listen", "port", "slist": return Self.noNetworkPlay  // No network play (design doc D-51).
        case "connect": return connect(command, variables: context.variables)
        case "status":
            guard server != nil else { return forward(command) }
            return status()
        case "startdemos": break  // The start-up demo loop is not played; the main menu opens instead.
        case "playdemo": return playDemo(command)
        case "timedemo": return playDemo(command, isTimedemo: true)
        case "stopdemo": stopDemo()
        case "load": return load(command, variables: &context.variables)
        case "create": return create(command, variables: context.variables)
        case "reconnect": client.reconnect()
        case "name": return setName(command, variables: &context.variables)
        case "color": return setColor(command, variables: &context.variables)
        case "impulse":
            impulse = UInt8(truncatingIfNeeded: HexenNumber.leadingInteger(of: command.arguments.first ?? ""))
        case "centerview": client.startPitchDrift(settings: MoveSettings(context.variables))
        default: client.runConsoleCommand(command.words)
        }
        return ""
    }

    /// `CL_Connect_f`: `local` joins the server running here. Any other address would be a server over the
    /// network, and there is no network play (design doc D-51).
    private mutating func connect(_ command: ConsoleCommand, variables: ConsoleVariables) -> String {
        guard let address = command.arguments.first else { return "" }
        guard address.lowercased() == "local" else { return Self.noNetworkPlay }
        if server != nil { connectLocally(spawnParameters: "", variables: variables) }
        return ""
    }

    /// `Cmd_ForwardToServer`.
    private mutating func forward(_ command: ConsoleCommand) -> String {
        guard connection != nil else { return "Can't \"\(command.name)\", not connected\n" }
        let arguments = command.arguments.isEmpty ? "\n" : command.arguments.joined(separator: " ")
        client.forwardToServer(command.name + " " + arguments)
        return ""
    }

    /// `Host_Map_f`: ends any game, spawns the level and connects to it.
    private mutating func startMap(_ command: ConsoleCommand, variables: inout ConsoleVariables) -> String {
        guard !command.arguments.isEmpty else {
            let title = client.world?.levelName ?? ""
            return "map <levelname>: start a new server\nCurrently on: \(title)\n\(mapString)\n"
        }
        mapString = command.words.map { $0 + " " }.joined() + "\n"
        disconnect()  // `CL_Disconnect` and `Host_ShutdownServer`.
        isMenuOpen = false
        let output = spawn(command.arguments.first ?? "", variables: &variables)
        guard server != nil else { return output }
        client.loading.awaitClient()  // Cleared again by CL_EstablishConnection's CL_Disconnect.
        connectLocally(spawnParameters: command.arguments.dropFirst().map { $0 + " " }.joined(), variables: variables)
        return output
    }

    /// `connect local`: `CL_EstablishConnection` and `Host_Reconnect_f`.
    mutating func connectLocally(spawnParameters: String, variables: ConsoleVariables) {
        client.connect(to: .localServer)
        client.identity = PlayerIdentity(
            name: variables.value(named: "_cl_name") ?? "player",
            color: Int(Int32(saturating: HexenNumber.value(of: variables.value(named: "_cl_color") ?? "0"))),
            playerClass: Int(
                Int32(saturating: HexenNumber.value(of: variables.value(named: "_cl_playerclass") ?? "0"))),
            spawnParameters: spawnParameters)
        network.loopback = LoopbackChannel.connect()
        connection = .loopback
    }

    /// `SV_SpawnServer`: clients of a running level are told to reconnect, the level loads, and
    /// the rest of this frame runs with a frame time of 0.1 seconds. When PF_changelevel asked for
    /// the change, the players are saved first (`clients.gip`).
    mutating func spawn(_ level: String, startSpot: String = "", variables: inout ConsoleVariables) -> String {
        if let server {  // `SV_SendReconnect`.
            if server.isChangeLevelIssued {
                do {
                    hub.clientsFile = try server.savedClients().bytes
                } catch {
                    fail(error.description)
                    return ""
                }
            }
            server.sendReconnect(network: &network)
            if connection == .loopback { client.reconnect() }
        }
        let previous = server
        server = nil
        client.reset()  // `Host_ClearMemory`.
        client.loading.beginServerSpawn()
        defer { client.loading.finish() }
        do {
            let map = try assets.map(named: level)
            client.loading.loadEntities(of: map)
            // PR_LoadProgs as v1.11 ran it: the program `maplist.txt` names for the level (design doc D-17).
            let program = try programs.program(forMap: level)
            var next = try GameServer(
                level: level, map: map, program: program, resources: assets,
                consoleVariables: variables.assignments, random: client.random,
                maximumClients: multiplayer.maximumClients, previous: previous, startSpot: startSpot)
            next.recordsPlayerTouches = recordsPlayerTouches
            client.random = next.random
            Self.copy(next.consoleVariables, into: &variables)
            consoleOutput += next.takeConsoleOutput()
            server = next
        } catch {
            if var previous { try? previous.shutDown(network: &network, afterFailure: true) }
            fail("SV_SpawnServer \(level): \(error)")
            return ""
        }
        replacedFrameDuration = 0.1
        return ""
    }

    /// `Host_Name_f` from the console: the name is kept and, when connected, sent to the server.
    private mutating func setName(_ command: ConsoleCommand, variables: inout ConsoleVariables) -> String {
        let current = variables.value(named: "_cl_name") ?? ""
        guard !command.arguments.isEmpty else { return "\"name\" is \"\(current)\"\n" }
        let name = String(command.arguments.joined(separator: " ").utf8.prefix(15)) ?? ""
        guard name != current else { return "" }
        variables.set("_cl_name", to: name)
        client.identity.name = name
        return connection == nil ? "" : forward(command)
    }

    /// `Host_Class_f` from the console: kept in `_cl_playerclass` and, when connected, sent.
    private mutating func setPlayerClass(_ command: ConsoleCommand, variables: inout ConsoleVariables) -> String {
        guard !command.arguments.isEmpty else {
            let number = Int32(saturating: HexenNumber.value(of: variables.value(named: "_cl_playerclass") ?? "0"))
            let names = ["Paladin", "Crusader", "Necromancer", "Assassin", "Demoness"]  // ClassNames (Menu.c).
            let name = (1...names.count).contains(Int(number)) ? names[Int(number) - 1] : "unknown"
            return "\"playerclass\" is \(number) (\"\(name)\")\n"
        }
        let newClass = HexenNumber.value(of: command.arguments.joined(separator: " "))
        variables.set("_cl_playerclass", to: String(format: "%f", Double(newClass)))
        client.identity.playerClass = Int(Int32(saturating: newClass))
        return connection == nil ? "" : forward(command)
    }

    /// `Host_Color_f` from the console.
    private mutating func setColor(_ command: ConsoleCommand, variables: inout ConsoleVariables) -> String {
        let arguments = command.arguments
        guard let first = arguments.first else {
            let color = Int32(saturating: HexenNumber.value(of: variables.value(named: "_cl_color") ?? "0"))
            return "\"color\" is \"\(color >> 4) \(color & 15)\"\ncolor <0-13> [0-13]\n"
        }
        let top = min(Int(HexenNumber.leadingInteger(of: first)) & 15, 13)
        let bottom = min(Int(HexenNumber.leadingInteger(of: arguments.count > 1 ? arguments[1] : first)) & 15, 13)
        variables.set("_cl_color", to: String(format: "%f", Double(top * 16 + bottom)))
        client.identity.color = top * 16 + bottom
        return connection == nil ? "" : forward(command)
    }
}
