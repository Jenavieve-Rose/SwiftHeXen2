// SPDX-License-Identifier: GPL-2.0-or-later
// The loading screen: Screen.c (SCR_BeginLoadingPlaque, SCR_DrawLoading, `loading_stage`), SV_MAIN.C
// (SV_SpawnServer), Pr_edict.c (ED_LoadFromFile), Host_cmd.c (Host_Map_f, Host_Reconnect_f), Cl_parse.c
// (CL_ParseServerInfo) and CL_MAIN.C (CL_Disconnect, CL_SignonReply). Phase 8 leftovers taken by Phase 10.
import Foundation
import HexenAssets
import HexenClient
import HexenCommands
import HexenTestSupport
import Testing

@testable import HexenHost

@Suite("Loading screen", .tags(.retailData), .enabled(if: RetailData.isAvailable))
struct LoadingScreenTests {
    static func signedOn(_ command: String) throws -> GameSession {
        var session = try ScriptedPlay.retailSession(assets: GameAssets(directory: try #require(RetailData.directory)))
        session.enqueue(command)
        for _ in 0..<600 where !session.client.isSignedOn { session.advance(by: ScriptedPlay.frameDuration) }
        try #require(session.client.isSignedOn)
        return session
    }

    @Test("map advances the counters as SV_SpawnServer, ED_LoadFromFile and CL_ParseServerInfo do, then clears them")
    func mapSteps() throws {
        var session = try Self.signedOn("playerclass 1; map demo1\n")
        let steps = session.game.client.loading.takeShownSteps()
        let map = try session.game.assets.map(named: "demo1")
        let world = try #require(session.client.world)
        // SV_SpawnServer: 10 for the program, 5, 5 once the world is in; then 80 shared out over the entity lump.
        var expected = [10, 15, 20].map { LoadingProgress(stage: 1, current: $0, total: 100) }
        expected += map.entityStarts.map {
            LoadingProgress(stage: 1, current: 20 + $0 * 80 / map.entityLumpSize, total: 100)
        }
        // CL_ParseServerInfo: from 1, a step for each model after the world and for each sound.
        let total = world.modelNames.count + world.soundNames.count
        expected += (2...(total - 2)).map { LoadingProgress(stage: 2, current: $0, total: total) }
        #expect(steps == expected)
        #expect(map.entityStarts.count == 670)
        #expect(map.entityStarts.first == 1 && map.entityStarts.allSatisfy { $0 < map.entityLumpSize })
        #expect(session.game.client.loading.progress == nil)
        #expect(session.displayFrame?.hud.loading == nil)
        #expect(session.displayFrame?.hud.loadingPlaque == nil)
    }

    @Test("A level change puts up the loading plaque over the frozen last frame until the next level signs on")
    func plaqueWhileChangingLevel() throws {
        var session = try Self.signedOn("playerclass 1; map demo1\n")
        for _ in 0..<5 { session.advance(by: ScriptedPlay.frameDuration) }
        let before = try #require(session.displayFrame)
        session.enqueue("changelevel demo2\n")
        var plaques = 0
        for _ in 0..<600 {
            session.advance(by: ScriptedPlay.frameDuration)
            guard let frame = session.displayFrame else { continue }
            if let plaque = frame.hud.loadingPlaque {
                plaques += 1
                // Screen.c: SCR_BeginLoadingPlaque drew with `loading_stage` 0, so the plaque has no bars.
                #expect(plaque.stage == 0)
                #expect(frame.world.identity == before.world.identity)
            } else if plaques > 0 {
                #expect(frame.world.identity != before.world.identity)
                break
            }
        }
        #expect(plaques > 0)
        #expect(session.client.isSignedOn && session.displayFrame?.hud.loadingPlaque == nil)
    }
}

@Suite("The commands command")
struct CommandListTests {
    @Test("commands lists every command, then every variable, newest first, as Host_Commands_f writes them")
    func commandList() throws {
        var interpreter = CommandInterpreter()
        _ = interpreter.registerCommand("newest")
        let host = GameHost(interpreter: interpreter)
        let text = host.commandList
        #expect(text.hasPrefix("\n\nConsole Commands:\n   newest\n"))
        let parts = text.components(separatedBy: "\n\nConsole Variables:\n")
        #expect(parts.count == 2)
        let variables = host.interpreter.variables.namesNewestFirst
        #expect(parts[1] == variables.map { "   \($0)\n" }.joined())
        #expect(parts[0].contains("\n   commands\n") && parts[0].contains("\n   stuffcmds\n"))
        let folder = FileManager.default.temporaryDirectory.appending(path: "commands-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let profile = GameProfile(gameDirectory: folder, supportDirectory: folder)
        try profile.writeCommandList(of: host)
        let written = profile.settingsDirectory.appending(path: GameProfile.commandListFileName)
        #expect(try String(contentsOf: written, encoding: .utf8) == text)
    }
}
