// SPDX-License-Identifier: GPL-2.0-or-later
import HexenAssets
import HexenClient
import HexenTestSupport
import Testing

@testable import HexenSoftwareRenderer

/// Screen.c's plaques and centred text over an empty screen.
@Suite("Plaques", .tags(.retailData), .enabled(if: RetailData.isAvailable))
struct PlaqueTests {
    static func overlay() throws -> ScreenOverlay {
        let assets = try GameAssets(directory: try #require(RetailData.directory))
        return ScreenOverlay(pictures: try PictureLibrary(assets: assets))
    }

    @Test("svc_plaque's string shows in a text box centred on the screen, until the plaque is 0")
    func plaqueShows() throws {
        var overlay = try Self.overlay()
        overlay.layout.drawsStatusBar = false
        var hud = HUDState()
        hud.plaque = 3
        var screen = IndexedFramebuffer(width: 320, height: 200)
        overlay.draw(hud, lineAdjust: 0, notifyTime: 0, into: &screen)
        #expect(screen.pixels.contains { $0 != 0 })
        #expect(overlay.state.hasDrawnPlaque)
        hud.plaque = 0
        var empty = IndexedFramebuffer(width: 320, height: 200)
        overlay.draw(hud, lineAdjust: 0, notifyTime: 0, into: &empty)
        #expect(empty.pixels.allSatisfy { $0 == 0 })
    }
}
