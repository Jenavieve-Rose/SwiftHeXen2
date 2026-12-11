// SPDX-License-Identifier: GPL-2.0-or-later
// What HeXen II's menus (Menu.c) ask of the rest of the game: the credits' CD track, the mission pack's opening
// text, and the big font's kerning they draw with.
import HexenAssets

extension GameHost {
    /// The CD track the quit menu's credits started since the last call (M_Quit_Draw's `CDAudio_Play (12,
    /// false)`): played once, not looped.
    public mutating func takeMenuCDTrack() -> Int? {
        defer { screen.cdTrackRequest = nil }
        return screen.cdTrackRequest
    }

    /// Whether the difficulty menu started the mission pack since the last call (M_Difficulty_Key sets
    /// `cl.intermission` to 12 and `cl.completed_time`; the caller does that to the client).
    /// Whether the options menu's screen size slider moved since the last call; the caller tells the status
    /// bar (SB_ViewSizeChanged).
    public mutating func takeViewSizeChange() -> Bool {
        defer { screen.changesViewSize = false }
        return screen.changesViewSize
    }

    /// `M_ToggleMenu_f`, as the end of the mission pack's introduction calls it (CL_StopPlayback).
    mutating func toggleMenu(context: MenuContext) {
        screen.toggleMenu(context: context)
    }

    public mutating func takeMissionPackIntroRequest() -> Bool {
        defer { screen.showsMissionPackIntro = false }
        return screen.showsMissionPackIntro
    }

    /// `BigCharWidth`, read from `gfx/menu/fontsize.lmp` by M_BuildBigCharWidth.
    public mutating func useBigFontKerning(_ kerning: BigFontKerning?) {
        screen.menu.bigFontKerning = kerning
    }

    /// Opens the save menu although no game is running, for the menu capture (`hexentool menus`).
    package mutating func openSaveMenuWithoutGame(context: MenuContext) {
        screen.openSaveMenuWithoutGame(context: context)
    }
}

extension GameHost {
    /// Whether the menus show SwiftHeXen2's additions (the Spatial Headphones line, the next and previous weapon
    /// actions). `hexentool menus` turns them off to compare the screens with Menu.c's.
    public var showsMacAdditions: Bool {
        get { screen.menu.showsMacAdditions }
        set { screen.menu.showsMacAdditions = newValue }
    }
}
