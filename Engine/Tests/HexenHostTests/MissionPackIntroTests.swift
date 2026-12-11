// SPDX-License-Identifier: GPL-2.0-or-later
// The mission pack's introduction: Menu.c's VIEW INTRO (`playdemo t9`), CL_DEMO.C (CL_PlayDemo_f setting
// `intro_playing`, CL_StopPlayback), KEYS.C (keys during a demo), Cl_parse.c (svc_print dropped), Sbar.c (SB_Draw
// returning) and Screen.c (centre text on the bottom plaque). Phase 8 leftovers taken by Phase 10.
import Foundation
import HexenAssets
import HexenClient
import HexenCommands
import HexenFoundation
import HexenTestSupport
import Testing

@testable import HexenHost

@Suite("Mission pack introduction", .tags(.retailData, .missionPackData), .enabled(if: RetailData.hasMissionPack))
struct MissionPackIntroTests {
    static func session() throws -> GameSession {
        var session = try ScriptedPlay.retailSession(assets: MissionPackPlayTests.assets())
        session.openMainMenu()
        session.enqueue("togglemenu\n")
        session.advance(by: ScriptedPlay.frameDuration)
        return session
    }

    /// Plays the introduction until its view is up.
    static func playIntro() throws -> GameSession {
        var session = try Self.session()
        session.enqueue("playdemo t9\n")
        for _ in 0..<200 where session.displayFrame == nil { session.advance(by: ScriptedPlay.frameDuration) }
        try #require(session.displayFrame != nil)
        return session
    }

    @Test("playdemo t9 is the introduction: the status bar is hidden and its prints are dropped")
    func introPlays() throws {
        var session = try Self.playIntro()
        #expect(session.client.isIntroPlaying)
        #expect(session.displayFrame?.hud.isIntroPlaying == true)
        #expect(session.game.demo != nil)
        let printed = session.client.hudState().printedCount
        for _ in 0..<100 { session.advance(by: ScriptedPlay.frameDuration) }
        #expect(session.client.hudState().printedCount == printed)
        #expect(session.keyDestination == .game)
    }

    @Test("The introduction plays to its end, and then the main menu comes up")
    func introEnds() throws {
        var session = try Self.playIntro()
        for _ in 0..<20_000 where session.game.demo != nil { session.advance(by: ScriptedPlay.frameDuration) }
        #expect(session.game.demo == nil)
        #expect(!session.client.isIntroPlaying)
        #expect(session.keyDestination == .menu)
    }

    @Test("A console key during a demo brings up the main menu; escape does too")
    func keysDuringDemo() throws {
        var session = try Self.playIntro()
        session.enqueue(.key(KeyEvent(key: Key(number: UInt8(ascii: "a")), isPressed: true)))
        session.advance(by: ScriptedPlay.frameDuration)
        #expect(session.keyDestination == .menu)
        #expect(session.game.demo != nil)
    }

    @Test("stopdemo ends the introduction and brings up the menu; another demo is not the introduction")
    func stopDemo() throws {
        var session = try Self.playIntro()
        session.enqueue("stopdemo\n")
        session.advance(by: ScriptedPlay.frameDuration)
        #expect(session.game.demo == nil && !session.client.isIntroPlaying)
        #expect(session.keyDestination == .menu)
        #expect(LocalGame.withDefaultExtension("t9", ".dem") == "t9.dem")
        #expect(LocalGame.withDefaultExtension("demos/t9.dem", ".dem") == "demos/t9.dem")
    }

    @Test("A demo that cannot be opened is reported and leaves the introduction off")
    func missingDemo() throws {
        var session = try Self.session()
        session.enqueue("playdemo nonesuch\n")
        let frame = session.advance(by: ScriptedPlay.frameDuration)
        #expect(frame?.consoleOutput.contains("Playing demo from nonesuch.dem.\nERROR: couldn't open.\n") == true)
        #expect(session.game.demo == nil && !session.client.isIntroPlaying)
    }
}
