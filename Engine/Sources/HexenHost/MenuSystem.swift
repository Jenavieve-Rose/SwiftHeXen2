// SPDX-License-Identifier: GPL-2.0-or-later
// Follows Raven's HeXen II Menu.c (m_state, M_Keydown, the M_Menu_*_f functions and each menu's cursor). The
// multiplayer menu's network pages wait for Phase 9; until then it says "No Communications Available", as
// HeXen II does without a network driver.
import HexenAssets
import HexenCommands

/// What the menus need to know of the game.
public struct MenuContext: Sendable {
    /// `cls.state == ca_connected`.
    public var isConnected = false
    /// `sv.active`.
    public var isServerActive = false
    /// A single-player level is running and not at intermission, so it can be saved.
    public var canSave = false
    /// Where the load and save menus look for `s0` to `s11` (M_ScanSaves).
    public var saves: SaveDirectory?
    /// `con_forcedup`: no level is shown, so the console fills the screen and takes typing.
    public var isConsoleForcedUp = false
    /// Which video menu Options opens: the software renderer's modes or the Metal renderer's settings.
    public var videoMenu = VideoMenuKind.software
    /// The mission pack's levels are installed: NEW MISSION and the Demoness need them (design doc D-33).
    public var hasMissionPack = false
    /// `cl.intermission == 12`: the mission pack's opening text is up, and any key starts `keep1` (KEYS.C).
    public var isShowingMissionPackIntro = false
    /// `in_mlook.state & 1`, which the options menu shows and toggles.
    public var isMouseLooking = false
    /// `host_time`, which stamps the multiplayer menu's message.
    public var hostTime = 0.0

    public init(
        isConnected: Bool = false, isServerActive: Bool = false, canSave: Bool = false, saves: SaveDirectory? = nil,
        isConsoleForcedUp: Bool = false, videoMenu: VideoMenuKind = .software, hasMissionPack: Bool = false,
        isShowingMissionPackIntro: Bool = false
    ) {
        self.isShowingMissionPackIntro = isShowingMissionPackIntro
        self.videoMenu = videoMenu
        self.isConnected = isConnected
        self.isConsoleForcedUp = isConsoleForcedUp
        self.isServerActive = isServerActive
        self.canSave = canSave
        self.saves = saves
        self.hasMissionPack = hasMissionPack
    }
}

/// The menu state (`m_state` and each menu's cursor) and what a key does to it.
struct MenuSystem: Sendable {
    enum Page: Sendable, Equatable {
        case main, singlePlayer, playerClass, difficulty, load, save, multiplayer, options, keys, help, quit, video
        /// SwiftHeXen2's Mac settings: mouse wheel weapons and spatial sound (design doc D-45).
        case moreOptions
        /// "Are you sure you want to start a new game?", HeXen II's `SCR_ModalMessage`.
        case confirmNewGame
    }

    static let saveSlotCount = 12
    static let helpPageCount = 5
    static let unusedSlot = "--- UNUSED SLOT ---"

    var page: Page = .main
    var mainCursor = 0
    var singlePlayerCursor = 0
    var classCursor = 0
    var difficultyCursor = 0
    var multiplayerCursor = 0
    var loadCursor = 0
    var optionsCursor = 0
    var moreOptionsCursor = 0
    /// Whether Options shows the More Options line. The C comparison turns it off, as HeXen II has no line there.
    public var showsMoreOptions = true
    var keysCursor = 0
    /// `keys_top`: the first of the keys menu's lines in view.
    var keysTop = 0
    var helpPage = 0
    /// `vid_line`, or the Metal page's line.
    var videoCursor = 0
    var videoTest: VideoTest?
    var videoMenuKind = VideoMenuKind.software
    /// Waiting for the key to bind to the keys menu's line (`bind_grab`).
    var isGrabbingKey = false
    var slotTitles: [String?] = []
    /// Where escape from the quit menu goes: back to that menu, or to the game (`wasInMenus`).
    var pageBeforeQuit: Page?
    /// `m_entersound`: play `raven/menu2.wav` when the menu is next drawn.
    var playsEnterSound = false
    /// `m_enter_portals`: the new game is the mission pack's, which opens on its intermission text.
    var entersMissionPack = false
    /// `class_flag`: `menu_class` opened the class menu, so choosing returns to the game.
    var returnsToGameAfterClass = false
    /// When the multiplayer menu's "Only a network server" message went up (`message_time`).
    var multiplayerMessageTime: Double?
    var titles = TitleScroll()
    var credits = QuitCredits()
    /// `BigCharWidth`, from `gfx/menu/fontsize.lmp`; without it the big font advances a whole cell.
    var bigFontKerning: BigFontKerning?
    /// The mission pack is installed, as the last context said.
    var hasMissionPack = false

    /// What a key press asks of the host.
    struct Effects: Sendable {
        var commands: [String] = []
        /// Text to run before anything else pending (`Cbuf_InsertText`).
        var firstCommands: [String] = []
        var sounds: [String] = []
        var closesMenu = false
        var togglesConsole = false
        /// `cl.intermission = 12`: the mission pack's opening text (Menu.c, M_Difficulty_Key).
        var showsMissionPackIntro = false
        /// The screen size slider moved, so the status bar follows (M_AdjustSliders calls SB_ViewSizeChanged).
        var changesViewSize = false
    }

    /// The M_Menu_*_f functions that only change the page.
    mutating func open(_ page: Page, context: MenuContext) {
        self.page = page
        hasMissionPack = context.hasMissionPack
        playsEnterSound = true
        switch page {
        case .load, .save: scanSaves(context)
        case .help: helpPage = 0
        case .multiplayer: multiplayerMessageTime = nil
        case .options:
            // M_Menu_Options_f: the line after Video Options ("Use Mouse" in a Windows window) may be hidden.
            if optionsCursor == Self.moreOptionsLine, !showsMoreOptions { optionsCursor = 0 }
        case .moreOptions: moreOptionsCursor = 0
        case .video:
            if context.videoMenu != videoMenuKind { videoCursor = 0 }
            videoMenuKind = context.videoMenu
        default: break
        }
    }

    /// M_Keydown.
    mutating func press(_ key: Key, context: MenuContext, interpreter: inout CommandInterpreter) -> Effects {
        var effects = Effects()
        hasMissionPack = context.hasMissionPack
        switch page {
        case .main: pressMain(key, context: context, effects: &effects)
        case .singlePlayer: pressSinglePlayer(key, context: context, interpreter: interpreter, effects: &effects)
        case .confirmNewGame: pressConfirmNewGame(key, context: context, effects: &effects)
        case .playerClass: pressClass(key, context: context, effects: &effects)
        case .difficulty: pressDifficulty(key, context: context, interpreter: &interpreter, effects: &effects)
        case .load, .save: pressSlots(key, context: context, effects: &effects)
        case .multiplayer: pressMultiplayer(key, context: context, effects: &effects)
        case .options: pressOptions(key, context: context, interpreter: &interpreter, effects: &effects)
        case .keys: pressKeys(key, context: context, interpreter: &interpreter, effects: &effects)
        case .help: pressHelp(key, context: context)
        case .video: pressVideo(key, context: context, interpreter: &interpreter, effects: &effects)
        case .moreOptions: pressMoreOptions(key, context: context, interpreter: &interpreter, effects: &effects)
        case .quit: pressQuit(key, effects: &effects)
        }
        return effects
    }

    /// M_Menu_Quit_f: remembers the menu it came from, if any, and starts the credits again.
    mutating func openQuit(fromMenu: Bool, context: MenuContext) {
        guard page != .quit || !fromMenu else { return }
        pageBeforeQuit = fromMenu ? page : nil
        credits = QuitCredits()
        open(.quit, context: context)
    }

    /// The page whose title ScrollTitle slides in this frame, or `nil` when the page has none (help, the quit
    /// menu over the game, the new-game question).
    var titledPage: Page? {
        switch page {
        case .help, .confirmNewGame: nil
        case .quit: pageBeforeQuit.flatMap { $0 == .help ? nil : $0 }
        default: page
        }
    }

    /// One drawn frame of the menu's animations: the sliding title and plaque, and the quit menu's credits.
    /// Returns the sounds and the CD track the credits start (M_Quit_Draw).
    mutating func animate(frameTime: Double) -> (sounds: [String], cdTrack: Int?) {
        if let titled = titledPage { titles.advance(toward: Self.title(of: titled), frameTime: frameTime) }
        guard page == .quit else { return ([], nil) }
        return credits.advance(frameTime: frameTime)
    }

    // M_ScanSaves.
    private mutating func scanSaves(_ context: MenuContext) {
        slotTitles =
            context.saves?.slotTitles(count: Self.saveSlotCount) ?? Array(repeating: nil, count: Self.saveSlotCount)
    }

    /// Moves a cursor round its items with `raven/menu1.wav`.
    static func move(_ cursor: inout Int, by step: Int, count: Int, effects: inout Effects) {
        effects.sounds.append(MenuSound.move)
        cursor = (cursor + step + count) % count
    }
}

/// The menus' sounds (Menu.c's `S_LocalSound` calls).
enum MenuSound {
    static let move = "raven/menu1.wav"
    static let enter = "raven/menu2.wav"
    static let slider = "raven/menu3.wav"
    /// Played once as the second credits scroll by.
    static let credits = "rj/steve.wav"
}
