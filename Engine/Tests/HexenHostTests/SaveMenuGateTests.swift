// SPDX-License-Identifier: GPL-2.0-or-later
import HexenAssets
import HexenClient
import HexenTestSupport
import Testing

@testable import HexenHost

/// Menu.c's M_Menu_Save_f opens the save menu only for an active single-player server out of intermission.
@Suite("Save menu gate", .tags(.retailData), .enabled(if: RetailData.isAvailable))
struct SaveMenuGateTests {
    @Test("The save menu is offered in a single-player game and not with maxplayers above 1", arguments: [1, 2])
    func saveNeedsOnePlayer(maximumPlayers: Int) throws {
        let assets = try GameAssets(directory: try #require(RetailData.directory))
        var session = try ScriptedPlay.retailSession(assets: assets)
        session.enqueue("maxplayers \(maximumPlayers)\nplayerclass 1\nmap demo1\n")
        var frames = 0
        while !(session.game.server != nil && session.game.client.isSignedOn) {
            frames += 1
            try #require(frames < 400, "Timed out")
            session.advance(by: ScriptedPlay.frameDuration)
        }
        #expect(session.lastError == nil)
        #expect(session.game.menuContext.canSave == (maximumPlayers == 1))
    }
}
