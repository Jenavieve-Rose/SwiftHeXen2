// SPDX-License-Identifier: GPL-2.0-or-later
// Follows id Software's WinQuake cl_main.c (CL_EstablishConnection, CL_Disconnect), net_main.c (NET_Connect,
// MaxPlayers_f) and host.c (Host_ShutdownServer, Host_FindMaxClients, Host_Status_f). No network play (design
// doc D-51): the client's one connection is the loopback to the server in this process.
import Foundation
import HexenClient
import HexenCommands
import HexenFoundation
import HexenNetworking
import HexenServer

/// The client's end of its connection (`cls.netcon`).
enum ClientConnection: Sendable, Equatable {
    /// To the server in this process. No network play (design doc D-51), so there is no other kind.
    case loopback
}

/// `svs.maxclients` and `svs.maxclientslimit`.
struct MultiplayerSettings: Sendable {
    /// `Host_FindMaxClients` allows four players unless `-listen` asks for more.
    static let defaultClientLimit = 4
    var maximumClients = 1
    var clientLimit = defaultClientLimit
}

extension LocalGame {
    /// What the console says to a command that only network play needs (design doc D-51).
    static let noNetworkPlay = "No network play in SwiftHeXen2\n"

    // MARK: The client's connection

    /// `NET_CanSendMessage` on the client's connection.
    mutating func canSendReliable() -> Bool {
        guard connection != nil else { return false }
        return network.loopback?.canSendReliable(from: .client) ?? false
    }

    /// `NET_SendMessage` on the client's connection.
    mutating func sendReliable(_ message: [UInt8]) throws(ChannelError) {
        guard connection != nil else { throw .closed }
        do {
            try network.loopback?.sendReliable(message, from: .client)
        } catch {
            throw .overflow
        }
    }

    /// `NET_SendUnreliableMessage` on the client's connection.
    mutating func sendUnreliable(_ message: [UInt8]) {
        guard connection != nil else { return }
        network.loopback?.sendUnreliable(message, from: .client)
    }

    /// `NET_GetMessage` on the client's connection.
    mutating func receive() -> ConnectionEvent {
        guard connection != nil, network.loopback != nil else { return .closed }
        return network.loopback?.receive(at: .client).map(ConnectionEvent.message) ?? .idle
    }

    // MARK: Connecting and disconnecting

    /// `CL_Disconnect`: the connection closes and the server running here shuts down.
    mutating func disconnect() {
        stopPlayback()  // `CL_Disconnect` stops a demo first.
        // CL_Disconnect forgets the hub when it was connected (CL_RemoveGIPFiles).
        if connection != nil { hub.removeAll() }
        connection = nil
        shutDownServer()
        client.connect()
    }

    /// `Host_ShutdownServer`: the player is told and dropped, and the loopback closes.
    mutating func shutDownServer() {
        guard var server else { return }
        server.random = client.random  // ClientDisconnect may draw from the shared generator.
        try? server.shutDown(network: &network)
        client.random = server.random
        consoleOutput += server.takeConsoleOutput()
        self.server = nil
        network.loopback = nil
        if connection == .loopback { connection = nil }
    }

    // MARK: Hosting

    /// `MaxPlayers_f`. The server still makes that many slots and `deathmatch` follows, as in HeXen II; with no
    /// network play (design doc D-51) only the local player ever fills one, and there is no `listen` to start.
    mutating func setMaximumPlayers(_ command: ConsoleCommand, variables: inout ConsoleVariables) -> String {
        guard let argument = command.arguments.first else {
            return "\"maxplayers\" is \"\(multiplayer.maximumClients)\"\n"
        }
        guard server == nil else { return "maxplayers can not be changed while a server is running.\n" }
        var count = max(Int(HexenNumber.leadingInteger(of: argument)), 1)
        var output = ""
        if count > multiplayer.clientLimit {
            count = multiplayer.clientLimit
            output += "\"maxplayers\" set to \"\(count)\"\n"
        }
        multiplayer.maximumClients = count
        variables.set("deathmatch", to: count == 1 ? "0" : "1")
        return output
    }

    /// `Host_Status_f` on the server.
    func status() -> String {
        guard let server else { return "" }
        let players = server.players(on: network)
        var text = "host:    \(serverHostName)\nversion: 1.09\n"
        text += "map:     \(server.levelName)\n"
        text += "players: \(players.count) active (\(server.maximumClients) max)\n\n"
        for player in players {
            let seconds = Int(player.connectedTime)
            let clock = String(format: "%2d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
            let name = player.name.padding(toLength: 16, withPad: " ", startingAt: 0)
            text +=
                "#\(String(format: "%-2d", Int(player.number) + 1)) \(name)  \(String(format: "%3d", player.frags))  \(clock)\n"
            text += "   \(player.address)\n"
        }
        return text
    }

    private var serverHostName: String { server?.consoleVariables["hostname"] ?? "UNNAMED" }
}
