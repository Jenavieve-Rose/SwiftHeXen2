// SPDX-License-Identifier: GPL-2.0-or-later
// Paths from Raven's HeXen II DRAW.C (Draw_Init, Draw_ConsoleBackground) and DRAW.H (MAX_DISC).

/// The loose pictures HeXen II loads by name for the console and the loading screen.
///
/// WinQuake read the disc and the back tile from `gfx.wad`; HeXen II reads them from `gfx/menu`.
public enum MenuPictures {
    /// Frames of the spinning skull shown while loading (`draw_disc`).
    public static let loadingDiscFrameCount = 18
    public static let backgroundTile = "gfx/menu/backtile.lmp"
    public static let consoleBackground = "gfx/menu/conback.lmp"
    /// The status bar's small font, a lump in `gfx.wad`.
    public static let smallFontLump = "tinyfont"

    public static func loadingDiscFrame(_ frame: Int) -> String? {
        guard (0..<loadingDiscFrameCount).contains(frame) else { return nil }
        return "gfx/menu/skull\(frame).lmp"
    }
}
