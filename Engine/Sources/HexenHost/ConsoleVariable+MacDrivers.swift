// SPDX-License-Identifier: GPL-2.0-or-later
// The Mac drivers replace HeXen II's VID_WIN.C, IN_WIN.C and SYS_WIN.C. The archived names those files
// register are kept, with their C defaults, so a retail config.cfg loads and saves without loss.
import HexenCommands

extension ConsoleVariable {
    // MARK: Video (VID_WIN.C)

    /// The mode in use. The Mac driver keeps -1 until a mode is chosen; VID_WIN.C starts at 0 and
    /// switches to `_vid_default_mode_win` in `VID_Init`.
    public static let videoMode = ConsoleVariable("vid_mode", defaultValue: "-1")
    public static let defaultWindowedVideoMode = ConsoleVariable(
        "_vid_default_mode_win", defaultValue: "\(VideoMode.defaultMode)", isArchived: true)
    // Archived by VID_WIN.C and present in retail configs; the Mac driver has no use for them.
    static let defaultVideoMode = ConsoleVariable("_vid_default_mode", defaultValue: "0", isArchived: true)
    static let noPageFlip = ConsoleVariable("vid_nopageflip", defaultValue: "0", isArchived: true)
    static let videoWaitOverride = ConsoleVariable("_vid_wait_override", defaultValue: "0", isArchived: true)
    static let configuredWidth = ConsoleVariable("vid_config_x", defaultValue: "800", isArchived: true)
    static let configuredHeight = ConsoleVariable("vid_config_y", defaultValue: "600", isArchived: true)
    static let stretchByTwo = ConsoleVariable("vid_stretch_by_2", defaultValue: "1", isArchived: true)
    static let windowedMouse = ConsoleVariable("_windowed_mouse", defaultValue: "0", isArchived: true)
    /// SYS_WIN.C's milliseconds of sleep per frame. The display link paces the Mac app instead.
    static let frameDelay = ConsoleVariable("sys_delay", defaultValue: "0", isArchived: true)

    // MARK: Mac extensions

    /// The software screen shown in whole multiples with square pixels (1, design doc chunk 8.9), or stretched to
    /// 4:3 as on WinQuake's monitors (0).
    public static let integerScale = ConsoleVariable("vid_integerscale", defaultValue: "1", isArchived: true)
    public static let fullScreen = ConsoleVariable("vid_fullscreen", defaultValue: "0")
    /// The Metal renderer's display: fill the window, render rows (0 native, -1 the 2D layer's own),
    /// HUD style (0 classic, 1 translucent, 2 modern), HUD scale (0 automatic) and the bar's opacity.
    public static let fillWindow = ConsoleVariable("vid_fill", defaultValue: "0", isArchived: true)
    public static let renderResolution = ConsoleVariable("r_resolution", defaultValue: "0", isArchived: true)
    public static let hudStyle = ConsoleVariable("scr_hudstyle", defaultValue: "0", isArchived: true)
    public static let hudScale = ConsoleVariable("scr_hudscale", defaultValue: "0", isArchived: true)
    public static let statusBarOpacity = ConsoleVariable("scr_sbaralpha", defaultValue: "0.75", isArchived: true)
    /// The software renderer's 2D scale: 1 is pixel for pixel, 0 the largest whole number.
    public static let softwareHUDScale = ConsoleVariable("sw_hudscale", defaultValue: "1", isArchived: true)
    /// Spatial sound: 1 places each sound in the world around the listener (headphones or speakers),
    /// 0 is WinQuake's stereo panning.
    public static let spatialSound = ConsoleVariable("snd_spatial", defaultValue: "0", isArchived: true)
    /// The window's drawable in pixels, kept current by the app for the video menu.
    public static let drawableWidth = ConsoleVariable("vid_width", defaultValue: "0")
    public static let drawableHeight = ConsoleVariable("vid_height", defaultValue: "0")
    /// WinQuake's crosshair offset from the view's centre; HeXen II dropped it.
    public static let crosshairOffsetX = ConsoleVariable("cl_crossx", defaultValue: "0")
    public static let crosshairOffsetY = ConsoleVariable("cl_crossy", defaultValue: "0")
    /// An unbound mouse wheel picks weapons: down the next (impulse 10), up the previous (impulse 12). D-11.
    public static let wheelPicksWeapons = ConsoleVariable("cl_wheelweapons", defaultValue: "1", isArchived: true)

    /// What the Mac drivers register after the engine's catalogue, in this order.
    public static let macDriverVariables: [ConsoleVariable] = [
        videoMode, defaultVideoMode, defaultWindowedVideoMode, noPageFlip, videoWaitOverride, configuredWidth,
        configuredHeight, stretchByTwo, windowedMouse, frameDelay, integerScale, fullScreen, fillWindow,
        renderResolution, hudStyle, hudScale, statusBarOpacity, softwareHUDScale, spatialSound, drawableWidth,
        drawableHeight,
        crosshairOffsetX, crosshairOffsetY, wheelPicksWeapons,
    ]
}
