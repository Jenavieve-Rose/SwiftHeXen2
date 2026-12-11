// SPDX-License-Identifier: GPL-2.0-or-later
// The 2D layer follows Raven's Screen.c (SCR_UpdateScreen after V_RenderView: the intermission branch, then
// SCR_DrawPause, SCR_CheckDrawCenterString, SB_Draw, Plaque_Draw, SCR_DrawConsole, M_Draw, Info_Plaque_Draw and
// SCR_DrawLoading) in the same order.
import HexenAssets
import HexenClient
import HexenFoundation

/// The 2D layer's state carried between frames: console text, the centre-print countdown and the animations.
struct OverlayState: Sendable {
    var console = ConsoleText()
    /// How many of the client's printed texts are already in `console`.
    var printedConsumed = 0
    /// `scr_centertime_off`, counted down by the frame time while the centred text shows.
    var centerTimeRemaining: Float = 0
    var centerPrintTime: Double = -1
    var centerText = ""
    /// The `rand()` stream Draw_FadeScreen draws from. In C it is the stream client effects share; the menus
    /// that fade the screen are Phase 8's, which gives the fade the client's stream.
    var fadeRandom = HexenRandomGenerator()
    /// The loading skull's last frame (Draw_BeginDisc's `index`).
    var discFrame = 0
    /// Sbar.c's `BarHeight` and `ChainPosition`.
    var statusBarMotion = StatusBarMotion()
    /// `scr_needfull`: a plaque has been drawn since the program started. From then on the centre text counts
    /// down a second time each frame a plaque is up (SCR_UpdateScreen calls SCR_CheckDrawCenterString2 again).
    var hasDrawnPlaque = false
    /// SCR_DrawPause's `LogoPercent` while paused: how far the picture has slid down, 0 to 1.
    var pauseProgress: Float?
    /// Which intermission screen shows, and since when: the ending advances it from 6 to 8 by itself.
    var intermission = IntermissionProgress()
}

/// How the status bar is drawn. HeXen II has one bar; the Metal renderer can also show its backgrounds
/// see-through over a full-height view (`scr_sbaralpha`). vkQuake's modern HUD was Quake's and is gone
/// (design doc D-40): `scr_hudstyle` 2 now draws the classic bar.
public enum HUDStyle: Int, Sendable, CaseIterable {
    /// HeXen II's bar, the view shrunk above it.
    case classic
    /// The same bar with see-through backgrounds over a full-height view (`scr_sbaralpha` below 1).
    case translucent

    /// Whether the 3D view fills the screen behind the HUD rather than stopping above the bar.
    public var viewFillsScreen: Bool { self != .classic }
}

/// Where the 2D layer puts things on a screen that may be wider or taller than 320 by 200.
package struct OverlayLayout: Sendable, Equatable {
    package var hudStyle = HUDStyle.classic
    /// vkQuake's CANVAS_MENU: the menus' 320 by 200 area centred down the screen as well as across.
    /// HeXen II centres it across only.
    package var centresMenusVertically = false
    /// The 3D view's rectangle; the screen around it is covered with the back tile (SCR_TileClear).
    /// Nil when no view is drawn.
    package var viewRect: PixelRect?
    /// Draw the bar's background pictures. The Metal renderer leaves them out once to learn which pixels
    /// are background, so it can show them see-through.
    package var drawsBarBackgrounds = true
    /// The crosshair over the view, when `crosshair` is on.
    package var crosshair: CrosshairPlacement?
    /// Draw the status bar (SB_Draw).
    package var drawsStatusBar = true
    /// `scr_centertime` and `showpause`.
    package var centerTime: Float = 4
    package var showsPause = true

    package init() {}
}

/// The 2D layer over the 3D view: status bar, intermission screens, pause picture, centred text, plaques and
/// the console. Both renderers draw it with this one type, so their 2D pixels are the same.
package struct ScreenOverlay: Sendable {
    package internal(set) var pictures: PictureLibrary
    var state = OverlayState()
    /// `mainTransTable` (`gfx/tinttab2.lmp`), shared with the 3D view's translucent writers.
    package var blendTable: [UInt8] = []
    package var layout = OverlayLayout()

    package init(pictures: PictureLibrary) {
        self.pictures = pictures
    }

    /// The 2D layer over the finished 3D view, which leaves `lineAdjust` rows below it for the bar.
    package mutating func draw(
        _ hud: HUDState, lineAdjust: Int, notifyTime: Double, into framebuffer: inout IndexedFramebuffer
    ) {
        consumePrintedText(hud)
        noteCenterPrint(hud)
        if state.console.lineWidth != (framebuffer.canvasWidth >> 3) - 2 {
            state.console.resize(toScreenWidth: framebuffer.canvasWidth)
        }
        let isIntermission = (1...12).contains(hud.intermission)
        if !isIntermission, let view = layout.viewRect, layout.hudStyle == .classic {
            tileClear(
                around: view, above: framebuffer.height - lineAdjust * framebuffer.overlayScale, into: &framebuffer)
        }
        // V_RenderView draws the crosshair, and SCR_UpdateScreen skips the view under an intermission.
        if !isIntermission { drawCrosshair(into: &framebuffer) }
        if state.hasDrawnPlaque, plaqueText(hud) != nil { countDownCenterText(hud) }
        if let plaque = hud.loadingPlaque {
            drawLoadingPlaqueScreen(plaque, hud: hud, into: &framebuffer)
        } else if isIntermission {
            drawIntermission(hud, into: &framebuffer)
            if state.intermission.screen < 12 {
                drawConsoleOrNotify(hud, notifyTime: notifyTime, into: &framebuffer)
                drawMenu(hud.screen.menu, into: &framebuffer)
            }
        } else {
            state.intermission = IntermissionProgress()
            drawPause(hud, into: &framebuffer)
            drawCenterText(hud, into: &framebuffer)
            drawStatusBar(hud, into: &framebuffer)
            if let plaque = plaqueText(hud) { drawPlaque(plaque, hud: hud, into: &framebuffer) }
            drawConsoleOrNotify(hud, notifyTime: notifyTime, into: &framebuffer)
            drawMenu(hud.screen.menu, into: &framebuffer)
            if hud.showsObjectives { drawObjectivesPlaque(hud, into: &framebuffer) }
        }
        if let loading = hud.loading { drawLoading(loading, into: &framebuffer) }
        if let rate = hud.screen.framesPerSecond { drawFrameRate(rate, into: &framebuffer) }
    }

    // `scr_showfps`, a Mac addition: the frame rate in the top right corner, over everything else.
    private func drawFrameRate(_ rate: Int, into framebuffer: inout IndexedFramebuffer) {
        let text = Array("\(rate) fps".utf8)
        framebuffer.drawString(
            text, x: framebuffer.canvasWidth - 8 * (text.count + 1), y: 8, sheet: pictures.characters)
    }

    /// `scr_drawloading`: the screen SCR_BeginLoadingPlaque drew (SB_Draw, Draw_FadeScreen, SCR_DrawLoading),
    /// which stays while the level loads.
    private mutating func drawLoadingPlaqueScreen(
        _ plaque: LoadingProgress, hud: HUDState, into framebuffer: inout IndexedFramebuffer
    ) {
        drawStatusBar(hud, into: &framebuffer)
        framebuffer.fadeScreen(table: blendTable, random: &state.fadeRandom)
        drawLoading(plaque, into: &framebuffer)
    }

    /// SB_Draw: nothing while the intro plays or the console fills the screen; otherwise the bar slides one
    /// frame toward its target, the chain follows the health, and the bar is drawn.
    private mutating func drawStatusBar(_ hud: HUDState, into framebuffer: inout IndexedFramebuffer) {
        guard layout.drawsStatusBar, !hud.isIntroPlaying,
            consoleLines(hud, screenHeight: framebuffer.canvasHeight) != framebuffer.canvasHeight
        else { return }
        state.statusBarMotion.slideBar(
            toward: hud.statusBar.targetHeight, speed: hud.barSpeed, frameTime: hud.frameDuration)
        state.statusBarMotion.moveChain(
            health: hud.status[.health], maximumHealth: hud.status[.maximumHealth], frameTime: hud.frameDuration)
        var bar = statusBar(hud, canvas: framebuffer)
        bar.draw(into: &framebuffer)
        pictures = bar.pictures
    }

    /// The status bar for this frame, sized to the canvas.
    func statusBar(_ hud: HUDState, canvas: IndexedFramebuffer) -> StatusBar {
        StatusBar(
            pictures: pictures, hud: hud, motion: state.statusBarMotion, screenWidth: canvas.canvasWidth,
            screenHeight: canvas.canvasHeight, drawsBackgrounds: layout.drawsBarBackgrounds)
    }

    // SCR_CenterPrint: a new message, or the same one sent again, starts its time over.
    private mutating func noteCenterPrint(_ hud: HUDState) {
        guard hud.centerPrintTime != state.centerPrintTime || hud.centerText != state.centerText else { return }
        state.centerPrintTime = hud.centerPrintTime
        state.centerText = hud.centerText
        state.centerTimeRemaining = hud.centerText.isEmpty ? 0 : layout.centerTime
    }

    // V_RenderView: Draw_Character with the '+' glyph's corner at the view's centre plus the offset. The view
    // is in screen pixels; the glyph goes on the canvas.
    private func drawCrosshair(into framebuffer: inout IndexedFramebuffer) {
        guard let crosshair = layout.crosshair, let view = layout.viewRect else { return }
        let scale = framebuffer.overlayScale
        let origin = framebuffer.canvasOrigin
        let x = Int(Float((view.x + view.width / 2 - origin.x) / scale) + crosshair.x)
        let y = Int(Float((view.y + view.height / 2 - origin.y) / scale) + crosshair.y)
        if y > -8, y <= framebuffer.canvasHeight - 8 {
            framebuffer.drawCharacter(UInt8(ascii: "+"), x: x, y: y, sheet: pictures.characters)
        }
    }

    /// The console's height in this screen's rows: the client counts it out of 200.
    func consoleLines(_ hud: HUDState, screenHeight: Int) -> Int {
        Int(Int32(saturating: hud.consoleHeight * (Float(screenHeight) / 200)))
    }

    // SCR_TileClear: the back tile wherever the view and the bar leave the screen showing, in screen pixels.
    private func tileClear(around view: PixelRect, above bottom: Int, into framebuffer: inout IndexedFramebuffer) {
        guard let tile = pictures.loadedPicture(at: MenuPictures.backgroundTile) else { return }
        let width = framebuffer.width
        if view.y > 0 { framebuffer.tileScreen(tile, left: 0, top: 0, right: width, bottom: view.y) }
        if view.bottom < bottom {
            framebuffer.tileScreen(tile, left: 0, top: view.bottom, right: width, bottom: bottom)
        }
        if view.x > 0 { framebuffer.tileScreen(tile, left: 0, top: view.y, right: view.x, bottom: view.bottom) }
        if view.right < width {
            framebuffer.tileScreen(tile, left: view.right, top: view.y, right: width, bottom: view.bottom)
        }
    }

    // Feeds the console every text printed since the last frame; a fresh client starts the count again.
    private mutating func consumePrintedText(_ hud: HUDState) {
        if hud.printedCount < state.printedConsumed { state.printedConsumed = 0 }
        let newCount = min(hud.printedCount - state.printedConsumed, hud.printedText.count)
        for text in hud.printedText.suffix(newCount) {
            state.console.print(text.unicodeScalars.map { UInt8(truncatingIfNeeded: $0.value) }, time: hud.time)
        }
        state.printedConsumed = hud.printedCount
    }

    // SCR_DrawConsole: the console while it is down, otherwise the notify lines.
    private func drawConsoleOrNotify(_ hud: HUDState, notifyTime: Double, into framebuffer: inout IndexedFramebuffer) {
        if hud.consoleHeight != 0 {
            framebuffer.drawConsole(
                state.console, lines: consoleLines(hud, screenHeight: framebuffer.canvasHeight),
                background: pictures.loadedPicture(at: PictureLibrary.consoleBackground), input: hud.screen,
                sheet: pictures.characters)
        } else {
            framebuffer.drawNotifyLines(
                state.console, time: hud.time, notifyTime: notifyTime, input: hud.screen,
                lineWidth: state.console.lineWidth, sheet: pictures.characters)
        }
    }
}

extension SoftwareRenderer {
    /// The 2D layer drawn straight onto the finished 3D view.
    func drawOverlay(_ hud: HUDState, lineAdjust: Int, viewRect: PixelRect?) {
        screenOverlay.layout.viewRect = viewRect
        screenOverlay.layout.crosshair = settings.crosshair
        screenOverlay.layout.drawsStatusBar = settings.drawsStatusBar
        screenOverlay.layout.centerTime = settings.centerTime
        screenOverlay.layout.showsPause = settings.showsPause
        screenOverlay.draw(hud, lineAdjust: lineAdjust, notifyTime: settings.notifyTime, into: &framebuffer)
    }
}
