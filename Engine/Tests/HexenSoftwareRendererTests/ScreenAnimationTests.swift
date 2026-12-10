// SPDX-License-Identifier: GPL-2.0-or-later
// The status bar's slide and chain (Sbar.c), the pause picture's slide and the loading bars (Screen.c).
import HexenAssets
import HexenClient
import HexenTestSupport
import Testing

@testable import HexenSoftwareRenderer

@Suite("Screen animations")
struct ScreenAnimationTests {
    @Test("The bar slides by difference × barspeed × frame time, at least half a row, and stops on its target")
    func barSlides() {
        var motion = StatusBarMotion()
        motion.slideBar(toward: 144, speed: 5, frameTime: 1.0 / 60)
        #expect(motion.barHeight == Float(46 + Double(98 * 5) / 60))
        for _ in 0..<600 { motion.slideBar(toward: 144, speed: 5, frameTime: 1.0 / 60) }
        #expect(motion.barHeight == 144)
        motion.slideBar(toward: -23, speed: 0, frameTime: 1.0 / 60)
        #expect(motion.barHeight == 143.5)
    }

    @Test("The chain's gem follows health × 195 / maximum, rests within a tenth, and holds still for maximum 0")
    func chainFollowsHealth() {
        var motion = StatusBarMotion()
        for _ in 0..<600 { motion.moveChain(health: 50, maximumHealth: 100, frameTime: 1.0 / 60) }
        #expect(abs(motion.chainPosition - 97.5) < 0.1)
        let resting = motion.chainPosition
        motion.moveChain(health: 0, maximumHealth: 0, frameTime: 1.0 / 60)
        #expect(motion.chainPosition == resting)
        motion.moveChain(health: 500, maximumHealth: 100, frameTime: 10)
        #expect(motion.chainPosition == 195)
    }
}

@Suite("Pause and loading screens", .tags(.retailData), .enabled(if: RetailData.isAvailable))
struct PauseAndLoadingTests {
    static func overlay() throws -> ScreenOverlay {
        let assets = try GameAssets(directory: try #require(RetailData.directory))
        var overlay = ScreenOverlay(pictures: try PictureLibrary(assets: assets))
        overlay.layout.drawsStatusBar = false
        return overlay
    }

    @Test("SCR_DrawPause slides gfx/menu/paused.lmp down from above the screen, and starts again at each pause")
    func pauseSlides() throws {
        var overlay = try Self.overlay()
        var hud = HUDState()
        hud.isPaused = true
        hud.frameDuration = 1.0 / 60
        var screen = IndexedFramebuffer(width: 320, height: 200)
        overlay.draw(hud, lineAdjust: 0, notifyTime: 0, into: &screen)
        let first = try #require(overlay.state.pauseProgress)
        #expect(first == Float(Double(1) / 0.5 * (1.0 / 60)))
        for _ in 0..<600 { overlay.draw(hud, lineAdjust: 0, notifyTime: 0, into: &screen) }
        #expect(overlay.state.pauseProgress == 1)
        // Fully down, the picture hangs from the top of the screen: its rows are drawn from row 0.
        let picture = try #require(overlay.pictures.loadedPicture(at: "gfx/menu/paused.lmp"))
        let row = (0..<picture.height).first { row in
            (0..<picture.width).contains { picture.pixels[row * picture.width + $0] != 255 }
        }
        #expect(row.map { row in (0..<320).contains { screen.pixels[row * 320 + $0] != 0 } } == true)
        hud.isPaused = false
        overlay.draw(hud, lineAdjust: 0, notifyTime: 0, into: &screen)
        #expect(overlay.state.pauseProgress == nil)
    }

    @Test("showpause 0 hides the pause picture without restarting its slide, as SCR_DrawPause returns first")
    func showPauseOff() throws {
        var overlay = try Self.overlay()
        overlay.layout.showsPause = false
        var hud = HUDState()
        hud.isPaused = true
        hud.frameDuration = 1.0 / 60
        var screen = IndexedFramebuffer(width: 320, height: 200)
        overlay.draw(hud, lineAdjust: 0, notifyTime: 0, into: &screen)
        #expect(overlay.state.pauseProgress == nil)
        #expect(screen.pixels.allSatisfy { $0 == 0 })
    }

    @Test("scr_centertime sets how long a centred message stays up (SCR_CenterPrint)")
    func centerTimeFollowsVariable() throws {
        var overlay = try Self.overlay()
        overlay.layout.centerTime = 1.5
        var hud = HUDState()
        hud.centerText = "Hello"
        hud.centerPrintTime = 1
        var screen = IndexedFramebuffer(width: 320, height: 200)
        overlay.draw(hud, lineAdjust: 0, notifyTime: 0, into: &screen)
        #expect(overlay.state.centerTimeRemaining == 1.5)
    }

    @Test("SCR_DrawLoading: the first bar fills in stage 1 and shows full in stage 2 while the second fills")
    func loadingBars() throws {
        var overlay = try Self.overlay()
        var hud = HUDState()
        let picture = try #require(overlay.pictures.loadedPicture(at: "gfx/menu/loading.lmp"))
        let left = (320 - picture.width) / 2 + 42
        hud.loading = LoadingProgress(stage: 1, current: 1, total: 2)
        var screen = IndexedFramebuffer(width: 320, height: 200)
        overlay.draw(hud, lineAdjust: 0, notifyTime: 0, into: &screen)
        #expect(screen.pixels[87 * 320 + left] == 136 && screen.pixels[88 * 320 + left] == 138)
        #expect(screen.pixels[88 * 320 + left + 52] == 138 && screen.pixels[88 * 320 + left + 53] != 138)
        hud.loading = LoadingProgress(stage: 2, current: 1, total: 4)
        screen = IndexedFramebuffer(width: 320, height: 200)
        overlay.draw(hud, lineAdjust: 0, notifyTime: 0, into: &screen)
        #expect(screen.pixels[88 * 320 + left + 105] == 138)
        #expect(screen.pixels[97 * 320 + left] == 168 && screen.pixels[98 * 320 + left + 25] == 170)
        #expect(screen.pixels[98 * 320 + left + 26] != 170)
    }
}
