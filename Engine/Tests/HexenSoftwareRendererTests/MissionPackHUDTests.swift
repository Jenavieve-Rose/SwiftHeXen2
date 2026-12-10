// SPDX-License-Identifier: GPL-2.0-or-later
// The mission pack's part of HeXen II's status bar (Sbar.c DrawLowerBar): the Demoness, class 5, has a portrait
// only in Portal of Praevus (`gfx/cport5.lmp` in pak3). The original game's data has none, and the panel
// then draws no portrait, where C stops with Draw_CachePic's error.
import Foundation
import HexenAssets
import HexenClient
import HexenTestSupport
import Testing

@testable import HexenSoftwareRenderer

@Suite("Mission-pack status bar", .tags(.retailData))
struct MissionPackHUDTests {
    /// The bar drawn fully raised, information panel and all, for `playerClass`.
    static func panel(_ pictures: PictureLibrary, playerClass: Float) -> IndexedFramebuffer {
        var hud = HUDState()
        hud.playerClass = playerClass
        var motion = StatusBarMotion()
        motion.barHeight = Float(StatusBarControls.totalHeight)
        var screen = IndexedFramebuffer(width: 320, height: 200)
        var bar = StatusBar(pictures: pictures, hud: hud, motion: motion, screenWidth: 320, screenHeight: 200)
        bar.draw(into: &screen)
        return screen
    }

    /// DrawLowerBar's portrait row with the bar fully raised: 50 rows into the 144-row bar.
    static let portraitY = 200 - Int(StatusBarControls.totalHeight) + 50

    /// Whether `picture` covers the screen at `x`, `y`, every pixel (Draw_PicCropped draws them all).
    static func shows(_ picture: IndexedImage, at x: Int, _ y: Int, on screen: IndexedFramebuffer) -> Bool {
        (0..<picture.height).allSatisfy { row in
            (0..<picture.width).allSatisfy { column in
                screen.pixels[(y + row) * 320 + x + column] == picture.pixels[row * picture.width + column]
            }
        }
    }

    @Test(
        "The Demoness's panel shows her portrait from the mission pack", .tags(.missionPackData),
        .enabled(if: RetailData.hasMissionPack))
    func demonessPortrait() throws {
        let data = try #require(RetailData.directory)
        let pack = try #require(RetailData.missionPackDirectory)
        let assets = try GameAssets(files: GameFileSystem(directory: data, game: pack.lastPathComponent))
        var pictures = try PictureLibrary(assets: assets)
        let portrait = pictures.picture(at: "gfx/cport5.lmp")
        let picture = try #require(portrait)
        let screen = Self.panel(pictures, playerClass: 5)
        #expect(Self.shows(picture, at: 134, Self.portraitY, on: screen))
    }

    @Test("Without the mission pack, class 5 draws the panel without a portrait", .enabled(if: RetailData.isAvailable))
    func originalGameHasNoDemoness() throws {
        let assets = try GameAssets(directory: try #require(RetailData.directory))
        var pictures = try PictureLibrary(assets: assets)
        #expect(pictures.picture(at: "gfx/cport5.lmp") == nil)
        let portrait = pictures.picture(at: "gfx/cport1.lmp")
        let paladin = try #require(portrait)
        let screen = Self.panel(pictures, playerClass: 1)
        #expect(Self.shows(paladin, at: 134, Self.portraitY, on: screen))
        let demoness = Self.panel(pictures, playerClass: 5)
        #expect(!Self.shows(paladin, at: 134, Self.portraitY, on: demoness))
    }
}
