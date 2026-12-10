// SPDX-License-Identifier: GPL-2.0-or-later
// id Software's WinQuake vid_win.c (VID_SetMode) as the video menu drives it, and the renderer variables
// (SCREEN.C's viewsize, scr_centertime and showpause, the crosshair, con_notifytime) passed to the renderers each frame.
import HexenCommands
import HexenFoundation
import HexenHost
import HexenMetalRenderer
import HexenSoftwareRenderer

extension GameController {
    /// `viewsize`, the clear colour and the other renderer variables, and how the picture fits the window.
    func applySettings(to target: LayerPresentationTarget) {
        var settings = display.settings
        settings.viewSize = session.viewSize
        settings.notifyTime = Double(number("con_notifytime", 3))
        settings.centerTime = number("scr_centertime", 4)
        settings.showsPause = number("showpause", 1) != 0
        settings.crosshair =
            number("crosshair", 1) != 0
            ? CrosshairPlacement(x: number("cl_crossx", 0), y: number("cl_crossy", 0)) : nil
        settings.hudScale = max(0, Int(number("sw_hudscale", 1)))
        if settings != display.settings { display.settings = settings }
    }

    /// The video menu's settings: the software renderer's mode and how it is scaled, or the Metal renderer's
    /// display options; and `vid_fullscreen` kept in step with the window both ways.
    func applyVideo(to target: LayerPresentationTarget, isFullScreen: Bool) {
        let layout = target.layout
        if (layout.drawableWidth, layout.drawableHeight) != writtenDrawable {
            writtenDrawable = (layout.drawableWidth, layout.drawableHeight)
            session.setVariable(named: "vid_width", to: String(layout.drawableWidth))
            session.setVariable(named: "vid_height", to: String(layout.drawableHeight))
        }
        let windowState = isFullScreen ? "1" : "0"
        let asked = session.host.interpreter.variables.value(named: "vid_fullscreen") ?? "0"
        if let written = writtenFullScreen, HexenNumber.value(of: asked) != HexenNumber.value(of: written) {
            windowRequest = .fullScreen(HexenNumber.value(of: asked) != 0)
            writtenFullScreen = asked
        } else if writtenFullScreen != windowState {
            writtenFullScreen = windowState
            session.setVariable(named: "vid_fullscreen", to: windowState)
        }
        switch display.backend {
        case .software: applySoftwareMode(to: target)
        case .metal: applyMetalDisplay(to: target)
        }
    }

    // VID_SetMode: the screen takes the mode's size, shown in whole multiples with square pixels (or 4:3 as on
    // WinQuake's monitors with `vid_integerscale 0`). A mode picked in the menu also sizes the window or fills the screen;
    // the first one, at launch, leaves the window as the launcher set it.
    private func applySoftwareMode(to target: LayerPresentationTarget) {
        let mode = VideoMode.current(
            modeVariable: number("vid_mode", -1),
            defaultVariable: number(
                "_vid_default_mode_win", Float(VideoMode.defaultMode)))
        target.scaling = number("vid_integerscale", 1) != 0 ? .integer : .aspectCorrect
        let video = VideoMode.all[mode]
        defer {
            let screen = display.software.screen
            windowUnit =
                video.matchesDisplay
                ? nil
                : target.scaling == .integer
                    ? (screen.width, screen.height)
                    : (screen.width, Int((Double(screen.width) / screen.displayAspect).rounded()))
        }
        if video.matchesDisplay {
            // The display-matched mode follows the drawable, so it settles once full screen is reached.
            let layout = target.layout
            let size = VideoMode.displayMatchedSize(
                displayWidth: layout.drawableWidth, displayHeight: layout.drawableHeight,
                largestHeight: ScreenGeometry.maximumHeight)
            let screen = ScreenGeometry(width: size.width, height: size.height)
            if display.software.screen != screen {
                display.software.screen = screen
                target.screen = screen
            }
        }
        guard mode != appliedVideoMode else { return }
        let isFirst = appliedVideoMode == nil
        appliedVideoMode = mode
        if !video.matchesDisplay {
            let screen = ScreenGeometry(width: video.width, height: video.height)
            display.software.screen = screen
            target.screen = screen
        }
        guard !isFirst else { return }
        if video.isFullScreen {
            windowRequest = .fullScreen(true)
        } else {
            // WinQuake stretched its 320-wide windowed mode by two.
            let stretch = video.width <= 320 ? 2 : 1
            windowRequest = .windowed(width: video.width * stretch, height: video.height * stretch)
        }
    }

    private func applyMetalDisplay(to target: LayerPresentationTarget) {
        var options = DisplayOptions()
        options.fillsWindow = number("vid_fill", 0) != 0
        options.hudStyle = HUDStyle(rawValue: Int(number("scr_hudstyle", 0))) ?? .classic
        options.hudScale = max(0, Int(number("scr_hudscale", 0)))
        options.statusBarAlpha = number("scr_sbaralpha", 0.75)
        if options != display.metal.display { display.metal.display = options }
        let rows = Int(number("r_resolution", 0))
        let resolution: RenderResolution =
            rows == MetalResolutionChoice.classic ? .classic : rows <= 0 ? .native : .lines(rows)
        if resolution != display.metal.resolution { display.metal.resolution = resolution }
        target.scaling = options.fillsWindow ? .fill : .aspectCorrect
        target.screen = .classic
        windowUnit = options.fillsWindow ? nil : (320, 240)
    }
}
