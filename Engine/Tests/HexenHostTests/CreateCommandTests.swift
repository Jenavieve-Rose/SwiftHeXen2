// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import HexenAssets
import HexenTestSupport
import HexenVM
import Testing

@testable import HexenClient
@testable import HexenHost
@testable import HexenServer

/// Chunk 8.7's `create` (Host_Create_f, Host_cmd.c): a spawn function run on a new edict in front of the
/// camera; and `map` with no level (Host_Map_f), which says where the player is.
@Suite("Create and map commands", .tags(.retailData), .enabled(if: RetailData.isAvailable))
struct CreateCommandTests {
    @Test("create runs a spawn function on a new edict, refuses at skill 3 and explains itself")
    func createSpawnsInFrontOfTheCamera() throws {
        var session = try ScriptedPlay.retailSession(assets: GameAssets(directory: try #require(RetailData.directory)))
        #expect(printed(by: "create\n", in: &session).contains("server is not active!\n"))

        session.enqueue("playerclass 2\nmap demo1\n")
        for _ in 0..<60 { session.advance(by: ScriptedPlay.frameDuration) }
        try #require(session.client.isSignedOn)
        let map = printed(by: "map\n", in: &session)
        #expect(map.contains("map <levelname>: start a new server\nCurrently on: Blackmarsh\nmap demo1 \n\n"))
        let before = rats(in: try #require(session.server))

        let output = printed(by: "create\ncreate zzzz\ncreate MONSTER_RAT\n", in: &session)
        #expect(output.contains("create <quake-ed spawn function>\n"))
        #expect(output.contains("Could not find spawn function\n"))
        #expect(output.contains("Executing monster_rat...\n"))
        #expect(rats(in: try #require(session.server)) == before + 1)  // ED_Alloc may reuse a freed edict.
        #expect(session.lastError == nil)

        // A prefix of several functions lists them.
        #expect(printed(by: "create monster_ra\n", in: &session).contains("   monster_rat\n"))
        #expect(printed(by: "skill 3\ncreate monster_rat\n", in: &session).contains("can't cheat anymore!\n"))
    }

    @Test("A weapon pickup in view is sent with the model of the player's class, as SV_WriteEntitiesToClient does")
    func classDependentModel() throws {
        var session = try ScriptedPlay.retailSession(assets: GameAssets(directory: try #require(RetailData.directory)))
        session.enqueue("playerclass 2\nmap demo1\n")
        for _ in 0..<60 { session.advance(by: ScriptedPlay.frameDuration) }
        try #require(session.client.isSignedOn)
        // wp_weapon2 sets FL_CLASS_DEPENDENT: the server renames models/w_l2_c1.mdl to the Crusader's c2.
        session.enqueue("create wp_weapon2\n")
        for _ in 0..<10 { session.advance(by: ScriptedPlay.frameDuration) }
        #expect(session.lastError == nil)
        let names = try #require(session.client.world).modelNames
        let shown = session.client.visibleEntities.map { names[$0.model] }
        #expect(shown.contains("models/w_l2_c2.mdl"))
        #expect(!shown.contains("models/w_l2_c1.mdl"))
    }

    private func rats(in server: GameServer) -> Int {
        server.machine.entities.ids.count {
            !server.machine.entities.isFree($0) && server.className(of: $0) == "monster_rat"
        }
    }

    /// What the console shows after `text` runs in one frame.
    private func printed(by text: String, in session: inout GameSession) -> String {
        session.enqueue(text)
        return (session.advance(by: ScriptedPlay.frameDuration)?.consoleOutput ?? "") + session.takeConsoleOutput()
    }
}
