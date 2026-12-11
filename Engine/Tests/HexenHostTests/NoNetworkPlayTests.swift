// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import HexenAssets
import HexenClient
import HexenNetworking
import HexenTestSupport
import Testing

@testable import HexenHost

/// SwiftHeXen2 has no network play (design doc D-51): the commands HeXen II registers for it stay in the catalogue,
/// which is compared with the C engine's, but only say so, and the local game goes on.
@Suite("No network play", .tags(.retailData), .enabled(if: RetailData.isAvailable))
struct NoNetworkPlayTests {
    @Test("connect to an address, listen, port, slist and menu_multiplayer leave the local game running")
    func networkCommands() throws {
        let assets = try GameAssets(directory: try #require(RetailData.directory))
        var session = try ScriptedPlay.retailSession(assets: assets)
        session.enqueue("playerclass 1\nmap demo1\n")
        var frames = 0
        while !(session.game.server != nil && session.game.client.isSignedOn) {
            frames += 1
            try #require(frames < 400, "Timed out")
            session.advance(by: ScriptedPlay.frameDuration)
        }
        _ = session.takeConsoleOutput()
        var console = ""
        for command in ["connect 127.0.0.1", "listen 1", "port 26000", "slist", "menu_multiplayer"] {
            session.enqueue(command + "\n")
            console += session.advance(by: ScriptedPlay.frameDuration)?.consoleOutput ?? ""
            console += session.takeConsoleOutput()
        }
        #expect(console.components(separatedBy: LocalGame.noNetworkPlay).count == 6)
        #expect(session.lastError == nil)
        #expect(session.game.client.isSignedOn && session.game.connection == .loopback)
        #expect(session.game.network.connectionCount == 1)
    }
}
