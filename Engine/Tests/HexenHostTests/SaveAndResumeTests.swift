// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import HexenAssets
import HexenClient
import HexenFoundation
import HexenServer
import HexenTestSupport
import HexenVM
import Testing

@testable import HexenHost

/// Ledger row L-25 and the engine part of T8.3: play Blackmarsh, cross the hub to Barbican, save, quit,
/// start again, load, and carry on through the hub with the levels the save held.
@Suite("Save and resume", .tags(.retailData), .enabled(if: RetailData.isAvailable))
struct SaveAndResumeTests {
    @Test("A saved hub resumes where it was saved and goes back to the level it left")
    func saveQuitResume() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "SaveAndResume-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let saves = SaveDirectory(directory: root)
        let assets = try GameAssets(directory: try #require(RetailData.directory))

        let saved = try playAndSave(assets: assets, saves: saves)
        let contents = try #require(saves.read("s0"))
        #expect(Set(contents.gameFiles.keys) == ["demo1.gip", "demo2.gip"])  // No clients.gip.
        let info = try SavedGameInfo(bytes: contents.info)
        #expect(SaveComment.title(ofInfoFile: contents.info)?.hasPrefix("Barbican             09/13/2020") == true)
        #expect(info.levelName == "demo2" && info.playerClass == 2)

        // Quit: a new session, as after relaunching the app.
        var second = try ScriptedPlay.retailSession(assets: assets)
        second.saveDirectory = saves
        second.enqueue("load s0\n")
        try run(&second) { $0.server?.levelName == "demo2" }
        let loaded = try #require(second.server)
        #expect(loaded.isPaused)  // Until the player is back in.
        #expect(loaded.time == Double(Float(info.time)))
        let status = loaded.status(of: EntityID(1))
        #expect(status.origin == saved.origin && status.health == saved.health && status.values == saved.values)
        try run(&second) { $0.client.isSignedOn && $0.server?.isClientSpawned(0) == true }
        second.advance(by: ScriptedPlay.frameDuration)
        #expect(try #require(second.server).isPaused == false)
        #expect(try #require(second.server).time > loaded.time)

        second.enqueue("+forward\n")
        for _ in 0..<20 { second.advance(by: ScriptedPlay.frameDuration) }
        #expect(try #require(second.server).status(of: EntityID(1)).origin != saved.origin)
        #expect(second.lastError == nil)

        // Back to Blackmarsh through the hub: it comes back from the save's demo1.gip, with its own clock.
        second.enqueue("-forward\nchangelevel2 demo1\n")
        try run(&second) { $0.server?.levelName == "demo1" && $0.client.isSignedOn }
        #expect(try #require(second.server).time > 2.5)  // A fresh spawn would start again near 1.45.
        #expect(try #require(second.server).status(of: EntityID(1)).health == saved.health)
    }

    /// Plays demo1 as the Crusader, crosses to demo2 and saves to `s0`; returns the player as saved.
    private func playAndSave(assets: GameAssets, saves: SaveDirectory) throws -> HexenServer.PlayerStatus {
        var session = try ScriptedPlay.retailSession(assets: assets)
        session.saveDirectory = saves
        session.saveClock = { ScriptedSave.referenceClock }
        session.enqueue("playerclass 2\nmap demo1\n")
        try run(&session) { $0.client.isSignedOn && $0.server?.isClientSpawned(0) == true }
        session.enqueue("+forward\n")
        for _ in 0..<40 { session.advance(by: ScriptedPlay.frameDuration) }
        session.enqueue("-forward\nchangelevel2 demo2\n")
        try run(&session) { $0.server?.levelName == "demo2" && $0.client.isSignedOn }
        for _ in 0..<40 { session.advance(by: ScriptedPlay.frameDuration) }
        session.enqueue("save s0\n")
        session.advance(by: ScriptedPlay.frameDuration)
        #expect(session.lastError == nil)
        return try #require(session.server).status(of: EntityID(1))
    }

    private func run(_ session: inout GameSession, until done: (GameSession) -> Bool) throws {
        var frames = 0
        while !done(session) {
            frames += 1
            try #require(frames < 2_000, "Timed out")
            session.advance(by: ScriptedPlay.frameDuration)
            #expect(session.lastError == nil)
        }
    }
}
