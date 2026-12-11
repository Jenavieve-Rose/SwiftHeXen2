// SPDX-License-Identifier: GPL-2.0-or-later
// The console key over a menu (design doc D-66), a SwiftHeXen2 addition: HeXen II's M_Keydown (Menu.c) swallows
// it. Host_Map_f (host_cmd.c) removes the console before the level loads, and Con_ToggleConsole_f (console.c)
// toggles it in the level that follows.
import HexenAssets
import HexenClient
import HexenCommands
import HexenTestSupport
import Testing

@testable import HexenHost

@Suite("Console over menus", .tags(.retailData), .enabled(if: RetailData.isAvailable))
struct ConsoleOverMenuTests {
    static let consoleKey = Key(number: UInt8(ascii: "`"))

    static func press(_ key: Key, in session: inout GameSession) {
        session.enqueue(.key(KeyEvent(key: key, isPressed: true)))
        session.enqueue(.key(KeyEvent(key: key, isPressed: false)))
        session.advance(by: ScriptedPlay.frameDuration)
    }

    static func type(_ text: String, in session: inout GameSession) {
        for character in text.utf8 { press(Key(number: character), in: &session) }
        press(.enter, in: &session)
    }

    @Test("The console key opens the console over the main menu; a map typed there closes it")
    func consoleOverMainMenu() throws {
        var session = try ScriptedPlay.retailSession(assets: GameAssets(directory: try #require(RetailData.directory)))
        // config.cfg as the app saves it: the class and the console key.
        session.enqueue("_cl_playerclass 1\nbind \"`\" \"toggleconsole\"\n")
        session.openMainMenu()
        session.advance(by: ScriptedPlay.frameDuration)
        #expect(session.keyDestination == .menu)
        Self.press(Self.consoleKey, in: &session)
        #expect(session.keyDestination == .console)
        Self.type("map demo1", in: &session)
        for _ in 0..<400 where !session.game.client.isSignedOn {
            session.advance(by: ScriptedPlay.frameDuration)
        }
        #expect(session.game.client.isSignedOn)
        #expect(session.keyDestination == .game)
        Self.press(Self.consoleKey, in: &session)
        #expect(session.keyDestination == .console)
        Self.press(Self.consoleKey, in: &session)
        #expect(session.keyDestination == .game)
    }
}
