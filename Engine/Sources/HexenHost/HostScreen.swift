// SPDX-License-Identifier: GPL-2.0-or-later
// Follows id Software's WinQuake keys.c (key_dest, Key_Event's escape and typing paths, Key_Message,
// Key_Message_f), console.c (Con_ToggleConsole_f) and host_cmd.c (Host_Quit_f), and Raven's HeXen II Menu.c
// (M_ToggleMenu_f, the menu_* commands, M_Draw's enter sound).
import HexenClient
import HexenCommands

/// Where typed keys go (`key_dest`).
public enum KeyDestination: Sendable, Equatable {
    case game, console, message, menu
}

/// The host's screen state: where keys go, the console line, the chat line and the menus.
struct HostScreen: Sendable {
    static let commands = [
        "toggleconsole", "togglemenu", "messagemode", "messagemode2", "menu_main", "menu_singleplayer", "menu_load",
        "menu_save", "menu_multiplayer", "menu_options", "menu_keys", "menu_video", "menu_class", "help", "menu_quit",
        "quit",
    ]

    var destination: KeyDestination = .game
    var console = ConsoleEditor()
    var chat = ChatEditor()
    var menu = MenuSystem()
    /// Sounds the menus asked for since the last frame (`S_LocalSound`).
    var sounds: [String] = []
    /// The CD track the quit menu's credits asked for since it was last taken (`CDAudio_Play (12, false)`).
    var cdTrackRequest: Int?
    /// Commands a menu opened from the console queued, run after the console's current text.
    var queuedCommands: [String] = []
    /// `cl.intermission = 12` was asked for: the mission pack's opening text.
    var showsMissionPackIntro = false
    /// The options menu's screen size changed: the status bar follows.
    var changesViewSize = false
    /// `Host_Quit_f` ran: the player chose to leave.
    var isQuitRequested = false

    /// A screen command, or `nil` for any other.
    mutating func run(_ command: ConsoleCommand, context: MenuContext) -> String? {
        // Host_Map_f (host_cmd.c) removes the console or menu before the level loads; the
        // command itself still goes on to the game.
        if command.name.lowercased() == "map", !command.arguments.isEmpty {
            destination = .game
            return nil
        }
        switch command.name.lowercased() {
        case "toggleconsole": toggleConsole(context: context)
        case "togglemenu": toggleMenu(context: context)
        case "messagemode", "messagemode2":
            destination = .message
            chat.isTeamMessage = command.name.lowercased() == "messagemode2"
        case "menu_main": openMenu(.main, context: context)
        case "menu_singleplayer":
            destination = .menu
            var effects = MenuSystem.Effects()
            menu.openSinglePlayer(context: context, effects: &effects)
            queuedCommands += effects.commands
        case "menu_load": openMenu(.load, context: context)
        case "menu_save": if context.canSave { openMenu(.save, context: context) }
        case "menu_multiplayer": return LocalGame.noNetworkPlay  // No network play (design doc D-51).
        case "menu_options": openMenu(.options, context: context)
        case "menu_keys": openMenu(.keys, context: context)
        case "menu_video": openMenu(.video, context: context)
        case "menu_class":
            destination = .menu
            menu.openClassChoice(returningToGame: true, context: context)
        case "help": openMenu(.help, context: context)
        case "menu_quit": openQuit(context: context)
        case "quit":
            // From the game or a menu, quitting asks first; at the console it is immediate.
            if destination == .console { isQuitRequested = true } else { openQuit(context: context) }
        default: return nil
        }
        return ""
    }

    /// Escape, which can never be bound: the menu, or out of the chat line.
    mutating func pressEscape(context: MenuContext, interpreter: inout CommandInterpreter) {
        switch destination {
        case .message:
            _ = chat.type(.escape)
            destination = .game
        case .menu:
            apply(
                menu.press(.escape, context: context, interpreter: &interpreter), context: context,
                interpreter: &interpreter)
        case .game, .console: toggleMenu(context: context)
        }
    }

    /// A key the bindings did not take, shifted as typed. Returns the console text it prints.
    mutating func type(_ key: Key, context: MenuContext, interpreter: inout CommandInterpreter) -> String {
        switch destination {
        case .message:
            let (command, isFinished) = chat.type(key)
            if let command { interpreter.enqueue(command) }
            if isFinished { destination = .game }
        case .menu:
            // HeXen II's menus swallow the console key, so the console needs Escape first. The Mac version opens
            // it over any menu, but leaves the key to the keys menu while it waits for one to bind.
            if menu.showsMacAdditions, !menu.isGrabbingKey,
                key.number == UInt8(ascii: "`") || key.number == UInt8(ascii: "~")
            {
                destination = .console
                return ""
            }
            apply(
                menu.press(key, context: context, interpreter: &interpreter), context: context,
                interpreter: &interpreter)
        case .game, .console:
            return console.type(key, interpreter: &interpreter)
        }
        return ""
    }

    /// The video menu's timed test: commands to run once it ends.
    mutating func updateTimers(realTime: Double) -> [String] {
        menu.updateVideoTest(realTime: realTime)
    }

    /// One drawn frame of the menus' animations (ScrollTitle and M_Quit_Draw's scroll, which C runs while it
    /// draws): the sounds and CD track they start join those waiting to be taken.
    mutating func animateMenu(frameTime: Double) {
        guard destination == .menu else { return }
        let (newSounds, track) = menu.animate(frameTime: frameTime)
        sounds += newSounds
        if let track { cdTrackRequest = track }
    }

    /// M_Draw's enter sound, once per opening.
    mutating func takeSounds() -> [String] {
        if destination == .menu, menu.playsEnterSound {
            sounds.append(MenuSound.enter)
            menu.playsEnterSound = false
        }
        defer { sounds = [] }
        return sounds
    }

    func screenInput(consoleIsDown: Bool, isConsoleForcedUp: Bool, menuFrame: MenuFrame) -> ScreenInput {
        var input = ScreenInput()
        input.realTime = menuFrame.realTime
        if destination == .console || isConsoleForcedUp {
            input.consoleLine = console.currentLine
            input.consoleCursor = console.position
        }
        input.consoleBackscroll = console.backscroll
        if destination == .message {
            input.chatLine = Array((chat.isTeamMessage ? "say_team: " : "say: ").utf8) + chat.text
        }
        if destination == .menu {
            var menuFrame = menuFrame
            menuFrame.consoleIsDown = consoleIsDown
            input.menu = menu.drawing(menuFrame)
        }
        return input
    }

    // Con_ToggleConsole_f: closing the console with no game to return to brings up the main menu.
    private mutating func toggleConsole(context: MenuContext) {
        if destination == .console {
            if context.isConnected {
                destination = .game
                console.clearLine()
            } else {
                openMenu(.main, context: context)
            }
        } else {
            destination = .console
        }
    }

    // M_ToggleMenu_f.
    mutating func toggleMenu(context: MenuContext) {
        menu.playsEnterSound = true
        switch destination {
        case .menu:
            guard menu.page != .main else {
                destination = .game
                return
            }
            menu.titles.restart()
            openMenu(.main, context: context)
        case .console: toggleConsole(context: context)
        case .game, .message:
            menu.titles.restart()
            openMenu(.main, context: context)
        }
    }

    private mutating func openMenu(_ page: MenuSystem.Page, context: MenuContext) {
        destination = .menu
        menu.open(page, context: context)
    }

    /// The save menu without M_Menu_Save_f's check for a running single-player game, for the menu capture,
    /// which has none (Reference/capture_menu.c forces `sv.active` the same way).
    mutating func openSaveMenuWithoutGame(context: MenuContext) {
        openMenu(.save, context: context)
    }

    // M_Menu_Quit_f.
    private mutating func openQuit(context: MenuContext) {
        menu.openQuit(fromMenu: destination == .menu, context: context)
        destination = .menu
    }

    private mutating func apply(
        _ effects: MenuSystem.Effects, context: MenuContext, interpreter: inout CommandInterpreter
    ) {
        for command in effects.firstCommands.reversed() { interpreter.enqueueFirst(command) }
        for command in effects.commands { interpreter.enqueue(command) }
        sounds += effects.sounds
        if effects.closesMenu { destination = .game }
        if effects.showsMissionPackIntro { showsMissionPackIntro = true }
        if effects.changesViewSize { changesViewSize = true }
        if effects.togglesConsole { toggleConsole(context: context) }
        // Saying yes to quit runs `quit` from the console, so it is not asked again.
        if effects.commands.contains("quit\n") { destination = .console }
    }
}
