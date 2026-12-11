// SPDX-License-Identifier: GPL-2.0-or-later
// Follows Raven's HeXen II Menu.c: M_Main_Key, M_SinglePlayer_Key, M_Class_Key, M_Difficulty_Key, M_Load_Key,
// M_Save_Key, the ClassNamesU and DiffNames tables, and SCR_ModalMessage's question (Screen.c).
import Foundation
import HexenCommands
import HexenFoundation

extension MenuSystem {
    /// `ClassNamesU`, in `playerclass` order.
    static let classNames = ["PALADIN", "CRUSADER", "NECROMANCER", "ASSASSIN", "DEMONESS"]
    /// `DiffNames`: each class's name for skills 0 to 3.
    static let difficultyNames = [
        ["APPRENTICE", "SQUIRE", "ADEPT", "LORD"],
        ["GALLANT", "HOLY AVENGER", "DIVINE HERO", "LEGEND"],
        ["SORCERER", "DARK SERVANT", "WARLOCK", "LICH KING"],
        ["ROGUE", "CUTTHROAT", "EXECUTIONER", "WIDOW MAKER"],
        ["LARVA", "SPAWN", "FIEND", "SHE BITCH"],
    ]
    /// SINGLE PLAYER, OPTIONS, HELP and QUIT: no MULTIPLAYER, as there is no network play (design doc D-51).
    static let mainItemCount = 4
    static let singlePlayerItemCount = 5
    /// OLD MISSION, shown only while `m_oldmission` is set.
    static let oldMissionItem = 3

    /// The classes the class menu offers: the Demoness only with the mission pack (design doc D-34).
    var classCount: Int { hasMissionPack ? Self.classNames.count : Self.classNames.count - 1 }

    mutating func pressMain(_ key: Key, context: MenuContext, effects: inout Effects) {
        switch key {
        case .escape: effects.closesMenu = true
        case .downArrow, .upArrow:
            Self.move(&mainCursor, by: key == .downArrow ? 1 : -1, count: Self.mainItemCount, effects: &effects)
        case .enter:
            playsEnterSound = true
            switch mainCursor {
            case 0: openSinglePlayer(context: context, effects: &effects)
            case 1: open(.options, context: context)
            case 2: open(.help, context: context)
            default: openQuit(fromMenu: true, context: context)
            }
        default: break
        }
    }

    /// M_Menu_SinglePlayer_f, which also clears a deathmatch's `timelimit`.
    mutating func openSinglePlayer(context: MenuContext, effects: inout Effects) {
        open(.singlePlayer, context: context)
        effects.commands.append("timelimit 0\n")
    }

    mutating func pressSinglePlayer(
        _ key: Key, context: MenuContext, interpreter: CommandInterpreter, effects: inout Effects
    ) {
        let showsOldMission = HexenNumber.value(of: interpreter.variables.value(named: "m_oldmission") ?? "0") != 0
        switch key {
        case .escape: open(.main, context: context)
        case .downArrow, .upArrow:
            let step = key == .downArrow ? 1 : -1
            Self.move(&singlePlayerCursor, by: step, count: Self.singlePlayerItemCount, effects: &effects)
            if !showsOldMission, singlePlayerCursor == Self.oldMissionItem { singlePlayerCursor += step }
        case .enter:
            playsEnterSound = true
            // NEW MISSION is the mission pack's; without it, it starts the original game as OLD MISSION does.
            entersMissionPack = singlePlayerCursor == 0 && context.hasMissionPack
            switch singlePlayerCursor {
            case 0, Self.oldMissionItem:
                if context.isServerActive {
                    page = .confirmNewGame
                } else {
                    startNewGame(context: context, effects: &effects)
                }
            case 1: open(.load, context: context)
            case 2: if context.canSave { open(.save, context: context) }
            default:
                effects.closesMenu = true
                effects.commands.append("playdemo t9\n")
            }
        default: break
        }
    }

    /// SCR_ModalMessage waits for `y`, `n` or escape and ignores every other key.
    mutating func pressConfirmNewGame(_ key: Key, context: MenuContext, effects: inout Effects) {
        switch key.number {
        case UInt8(ascii: "y"): startNewGame(context: context, effects: &effects)
        case UInt8(ascii: "n"), Key.escape.number: page = .singlePlayer
        default: break
        }
    }

    // The rest of M_SinglePlayer_Key's new game. CL_RemoveGIPFiles is `disconnect`'s work here (LocalGame).
    private mutating func startNewGame(context: MenuContext, effects: inout Effects) {
        if context.isServerActive { effects.commands.append("disconnect\n") }
        effects.commands.append("maxplayers 1\n")
        openClassChoice(returningToGame: false, context: context)
    }

    /// M_Menu_Class_f, or M_Menu_Class2_f for the `menu_class` command, after which choosing a class goes
    /// straight back to the game. Neither plays the enter sound itself.
    mutating func openClassChoice(returningToGame: Bool, context: MenuContext) {
        page = .playerClass
        hasMissionPack = context.hasMissionPack
        returnsToGameAfterClass = returningToGame
        classCursor = min(classCursor, classCount - 1)
    }

    mutating func pressClass(_ key: Key, context: MenuContext, effects: inout Effects) {
        switch key {
        case .leftArrow, .rightArrow: break
        case .escape: openSinglePlayer(context: context, effects: &effects)
        case .downArrow, .upArrow:
            Self.move(&classCursor, by: key == .downArrow ? 1 : -1, count: classCount, effects: &effects)
        case .enter:
            effects.commands.append("playerclass \(classCursor + 1)\n")
            playsEnterSound = true
            if returnsToGameAfterClass { effects.closesMenu = true } else { page = .difficulty }
        default: effects.closesMenu = true  // Any other key leaves the menus.
        }
    }

    mutating func pressDifficulty(
        _ key: Key, context: MenuContext, interpreter: inout CommandInterpreter, effects: inout Effects
    ) {
        switch key {
        case .leftArrow, .rightArrow: break
        case .escape: openClassChoice(returningToGame: false, context: context)
        case .downArrow, .upArrow:
            let count = Self.difficultyNames[0].count
            Self.move(&difficultyCursor, by: key == .downArrow ? 1 : -1, count: count, effects: &effects)
        case .enter:
            interpreter.setVariable(named: "skill", to: String(format: "%f", Double(difficultyCursor)))
            playsEnterSound = true
            if entersMissionPack {
                effects.closesMenu = true
                effects.showsMissionPackIntro = true
            } else {
                // The menu stays up until `map` takes it down, as in C.
                effects.commands.append("map demo1\n")
            }
        default: effects.closesMenu = true
        }
    }

    /// The class whose skill names the difficulty menu shows: `cl_playerclass`, the last if out of range.
    static func difficultyClass(_ variables: ConsoleVariables) -> Int {
        let playerClass = Int(HexenNumber.value(of: variables.value(named: "_cl_playerclass") ?? "0"))
        return (1...classNames.count).contains(playerClass) ? playerClass - 1 : classNames.count - 1
    }

    mutating func pressSlots(_ key: Key, context: MenuContext, effects: inout Effects) {
        switch key {
        case .escape: openSinglePlayer(context: context, effects: &effects)
        case .enter:
            if page == .load {
                effects.sounds.append(MenuSound.enter)
                guard slotTitles.indices.contains(loadCursor), slotTitles[loadCursor] != nil else { return }
                effects.commands = ["load s\(loadCursor)\n"]
            } else {
                effects.commands = ["save s\(loadCursor)\n"]
            }
            effects.closesMenu = true
        case .upArrow, .leftArrow, .downArrow, .rightArrow:
            let step = key == .upArrow || key == .leftArrow ? -1 : 1
            Self.move(&loadCursor, by: step, count: Self.saveSlotCount, effects: &effects)
        default: break
        }
    }
}
