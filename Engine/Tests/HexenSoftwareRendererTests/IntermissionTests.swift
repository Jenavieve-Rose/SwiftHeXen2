// SPDX-License-Identifier: GPL-2.0-or-later
// SB_IntermissionOverlay (Screen.c): the screens' messages and the ending's advance from 6 to 8.
import HexenAssets
import HexenClient
import HexenTestSupport
import Testing

@testable import HexenSoftwareRenderer

@Suite("Intermission screens", .tags(.retailData), .enabled(if: RetailData.isAvailable))
struct IntermissionTests {
    static func overlay() throws -> ScreenOverlay {
        let assets = try GameAssets(directory: try #require(RetailData.directory))
        return ScreenOverlay(pictures: try PictureLibrary(assets: assets))
    }

    @Test("Screens 1 to 4 read strings 395 to 398; screen 5's string 411 is past the original game's table")
    func messages() throws {
        let overlay = try Self.overlay()
        let texts = overlay.pictures.texts
        #expect(overlay.intermissionMessage(1) == texts.string(zeroBased: 395))
        #expect(overlay.intermissionMessage(6) == texts.string(zeroBased: 392))
        #expect(texts.stringCount <= 411)
        #expect(overlay.intermissionMessage(5).isEmpty)
        #expect(overlay.intermissionMessage(13).isEmpty)
    }

    @Test("The ending moves on from 6 to 7 once its text and 300 more characters' time are shown, then to 8")
    func endingAdvances() throws {
        var overlay = try Self.overlay()
        var hud = HUDState()
        hud.intermission = 6
        hud.completedTime = 10
        var screen = IndexedFramebuffer(width: 320, height: 200)
        hud.time = 11
        overlay.draw(hud, lineAdjust: 0, notifyTime: 0, into: &screen)
        #expect(overlay.state.intermission.screen == 6)
        hud.time = 1000.75
        overlay.draw(hud, lineAdjust: 0, notifyTime: 0, into: &screen)
        #expect(overlay.state.intermission.screen == 7)
        // C keeps `cl.completed_time` in an int.
        #expect(overlay.state.intermission.completedTime == 1000)
        hud.time = 2000
        overlay.draw(hud, lineAdjust: 0, notifyTime: 0, into: &screen)
        #expect(overlay.state.intermission.screen == 8)
        overlay.draw(hud, lineAdjust: 0, notifyTime: 0, into: &screen)
        #expect(overlay.state.intermission.screen == 8)
    }

    @Test("Screen 12 types a quarter of a character a frame, from 0 each time it starts")
    func screenTwelveTypes() throws {
        var overlay = try Self.overlay()
        var hud = HUDState()
        hud.intermission = 12
        var screen = IndexedFramebuffer(width: 320, height: 200)
        for _ in 0..<8 { overlay.draw(hud, lineAdjust: 0, notifyTime: 0, into: &screen) }
        #expect(overlay.state.intermission.introTime == 2)
        hud.intermission = 0
        overlay.draw(hud, lineAdjust: 0, notifyTime: 0, into: &screen)
        hud.intermission = 12
        hud.completedTime = 5
        overlay.draw(hud, lineAdjust: 0, notifyTime: 0, into: &screen)
        #expect(overlay.state.intermission.introTime == 0.25)
    }
}
