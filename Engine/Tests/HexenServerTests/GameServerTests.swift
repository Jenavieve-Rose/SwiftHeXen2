// SPDX-License-Identifier: GPL-2.0-or-later
import HexenFoundation
import HexenNetworking
import HexenTestSupport
import HexenVM
import Testing

@testable import HexenServer

@Suite("Game server")
struct GameServerTests {
    @Test(
        "demo1 spawns and a Paladin signs on", .tags(.retailData),
        .enabled(if: RetailData.isAvailable))
    func signOn() throws {
        var level = try RetailServer()
        try level.signOn()
        #expect(level.received.contains { !$0.isReliable })
        let player = EntityID(1)
        let health = try level.program.field("health", as: Float.self)
        let playerClass = try level.program.field("playerclass", as: Float.self)
        // stats_NewPlayer (STATS.HC) rolls the Paladin's health between 70 and 85.
        #expect((70...85).contains(level.server.machine.entities[player, health]))
        #expect(level.server.machine.entities[player, playerClass] == 1)
    }

    /// What the server prints for each kind of bad or final client message before dropping it.
    static let badMessages: [(bytes: [UInt8], message: String)] = [
        ([ClientCommand.move.rawValue, 0, 0], "SV_ReadClientMessage: badread\n"),
        ([200], "SV_ReadClientMessage: unknown command char\n"),
        ([ClientCommand.bad.rawValue], "SV_ReadClientMessage: unknown command char\n"),
        ([ClientCommand.disconnect.rawValue], ""),
    ]

    @Test(
        "A truncated, unknown or disconnecting message drops the client", .tags(.retailData),
        .enabled(if: RetailData.isAvailable), arguments: 0..<4)
    func badClientMessage(case index: Int) throws {
        let (bytes, message) = Self.badMessages[index]
        var level = try RetailServer()
        try level.signOn()
        _ = level.server.takeConsoleOutput()
        level.network.loopback?.sendUnreliable(bytes, from: .client)
        try level.frame()
        #expect(!level.server.runtime.clients[0].isActive)
        #expect(level.server.takeConsoleOutput() == message + "Client player removed\n")
    }
}
