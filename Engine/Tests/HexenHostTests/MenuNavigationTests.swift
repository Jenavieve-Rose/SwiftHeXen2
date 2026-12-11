// SPDX-License-Identifier: GPL-2.0-or-later
// HeXen II's menus by key, checked against Raven's Menu.c (M_Main_Key, M_SinglePlayer_Key, M_Class_Key,
// M_Difficulty_Key, M_Keys_Key, M_Help_Key, M_Quit_Draw, ScrollTitle) and KEYS.C (Key_Event's release and the
// mission pack's opening text).
import HexenClient
import HexenCommands
import HexenFoundation
import Testing

@testable import HexenHost

@Suite("HeXen II menu navigation")
struct MenuNavigationTests {
    /// The menus at the main page, with the keys pressed one by one; returns every command and sound they sent.
    private struct Driver {
        var menu = MenuSystem()
        var interpreter = CommandInterpreter()
        var context = MenuContext()
        var commands: [String] = []
        var sounds: [String] = []
        var last = MenuSystem.Effects()

        mutating func press(_ keys: Key...) {
            for key in keys {
                last = menu.press(key, context: context, interpreter: &interpreter)
                commands += last.firstCommands + last.commands
                sounds += last.sounds
            }
        }
    }

    @Test("A new game sends maxplayers, the class, the skill and Blackmarsh, as Menu.c does")
    func newGame() {
        var driver = Driver()
        driver.press(.enter)
        #expect(driver.menu.page == .singlePlayer)
        driver.press(.enter)
        #expect(driver.menu.page == .playerClass)
        driver.press(.downArrow, .downArrow, .enter)
        #expect(driver.menu.page == .difficulty)
        driver.press(.downArrow, .enter)
        #expect(driver.commands == ["timelimit 0\n", "maxplayers 1\n", "playerclass 3\n", "map demo1\n"])
        #expect(driver.interpreter.variables.value(named: "skill") == "1.000000")
        #expect(driver.sounds == Array(repeating: MenuSound.move, count: 3))
    }

    @Test("NEW MISSION with the mission pack opens its intermission text instead of a level")
    func newMissionWithPack() {
        var driver = Driver()
        driver.context.hasMissionPack = true
        driver.press(.enter, .enter, .enter, .enter)
        #expect(driver.last.showsMissionPackIntro)
        #expect(driver.last.closesMenu)
        #expect(!driver.commands.contains { $0.hasPrefix("map") })
    }

    @Test("A running game asks first; y disconnects and starts the new game, n goes back")
    func confirmsOverRunningGame() {
        var driver = Driver()
        driver.context.isServerActive = true
        driver.press(.enter, .enter)
        #expect(driver.menu.page == .confirmNewGame)
        driver.press(Key(number: UInt8(ascii: "x")))
        #expect(driver.menu.page == .confirmNewGame)
        driver.press(Key(number: UInt8(ascii: "n")))
        #expect(driver.menu.page == .singlePlayer)
        driver.press(.enter, Key(number: UInt8(ascii: "y")))
        #expect(driver.menu.page == .playerClass)
        #expect(driver.commands.suffix(2) == ["disconnect\n", "maxplayers 1\n"])
    }

    @Test("OLD MISSION is skipped unless m_oldmission is set")
    func oldMissionSkipped() {
        var driver = Driver()
        driver.press(.enter, .downArrow, .downArrow, .downArrow)
        #expect(driver.menu.singlePlayerCursor == 4)
        driver.press(.upArrow)
        #expect(driver.menu.singlePlayerCursor == 2)
        driver.interpreter.registerVariable(ConsoleVariable("m_oldmission", defaultValue: "0"))
        driver.interpreter.setVariable(named: "m_oldmission", to: "1")
        driver.press(.downArrow)
        #expect(driver.menu.singlePlayerCursor == 3)
    }

    @Test("The Demoness is offered only with the mission pack (D-34)")
    func demonessNeedsPack() {
        var driver = Driver()
        driver.press(.enter, .enter, .upArrow)
        #expect(driver.menu.classCursor == 3)
        driver.context.hasMissionPack = true
        driver.press(.downArrow)
        #expect(driver.menu.classCursor == 4)
        driver.press(.enter)
        #expect(driver.commands.last == "playerclass 5\n")
    }

    @Test("The main menu is SINGLE PLAYER, OPTIONS, HELP and QUIT, and its cursor wraps over four (design doc D-51)")
    func mainMenu() {
        var driver = Driver()
        driver.press(.upArrow)
        #expect(driver.menu.mainCursor == 3)
        driver.press(.downArrow)
        #expect(driver.menu.mainCursor == 0)
        var pages: [MenuSystem.Page] = []
        for line in 1...3 {
            driver.menu.open(.main, context: driver.context)
            driver.menu.mainCursor = line
            driver.press(.enter)
            pages.append(driver.menu.page)
        }
        #expect(pages == [.options, .help, .quit])
        // M_Main_Draw's rows, 60 + line * 20, and the cursor dot at 54 + cursor * 20 beside QUIT.
        let steps = driver.menu.drawing(MenuFrame())
        let rows = steps.compactMap { step -> Int? in
            guard case .bigCharacter(_, x: 72, let y) = step else { return nil }
            return y
        }
        let dots = steps.compactMap { step -> Int? in
            guard case .maskedPicture(_, x: 43, let y) = step else { return nil }
            return y
        }
        #expect(Set(rows) == [60, 80, 100, 120] && dots == [114])
    }

    @Test("menu_class sends the class and goes straight back to the game")
    func classFromGame() {
        var driver = Driver()
        driver.menu.openClassChoice(returningToGame: true, context: driver.context)
        driver.press(.downArrow, .enter)
        #expect(driver.commands == ["playerclass 2\n"])
        #expect(driver.last.closesMenu)
    }

    @Test("Load sends load sN only for a used slot; save sends save sN")
    func slots() {
        var driver = Driver()
        driver.menu.open(.load, context: driver.context)
        driver.press(.downArrow, .enter)
        #expect(driver.commands.isEmpty)
        driver.menu.slotTitles[1] = "Blackmarsh"
        driver.press(.enter)
        #expect(driver.commands == ["load s1\n"])
        driver.menu.open(.save, context: driver.context)
        driver.press(.downArrow, .downArrow, .enter)
        #expect(driver.commands.last == "save s3\n")
    }

    @Test("The keys menu finds keys by exact command, clears them by prefix, and scrolls 14 lines")
    func keysMenu() {
        var driver = Driver()
        driver.interpreter.enqueue("bind a \"impulse 10\"\nbind b \"impulse 100\"\nbind c \"impulse 10\"\n")
        _ = driver.interpreter.execute()
        #expect(MenuSystem.keys(boundTo: "impulse 10", in: driver.interpreter.bindings).map(\.name) == ["a", "c"])
        driver.menu.open(.keys, context: driver.context)
        driver.press(.downArrow, .enter)
        // Two keys were bound, so Enter clears `impulse 10` and, by prefix, `impulse 100` too.
        #expect(driver.interpreter.bindings[Key(number: UInt8(ascii: "b"))] == "")
        driver.press(Key(number: UInt8(ascii: "k")))
        #expect(driver.commands == ["bind \"k\" \"impulse 10\"\n"])
        for _ in 0..<20 { driver.press(.downArrow) }
        #expect(driver.menu.keysCursor == 21)
        #expect(driver.menu.keysTop == 21 - MenuSystem.keysVisibleLines + 1)
        #expect(MenuSystem.originalBindableActions.count == 43)
    }

    @Test("Help turns through five pages both ways")
    func helpPages() {
        var driver = Driver()
        driver.menu.open(.help, context: driver.context)
        driver.press(.leftArrow)
        #expect(driver.menu.helpPage == 4)
        driver.press(.rightArrow, .rightArrow)
        #expect(driver.menu.helpPage == 1)
    }

    @Test("The options menu steps HeXen II's ranges and cycles the music type")
    func options() {
        var driver = Driver()
        for (name, value) in [("viewsize", "110"), ("bgmtype", "cd"), ("gamma", "1")] {
            driver.interpreter.registerVariable(ConsoleVariable(name, defaultValue: value))
        }
        driver.menu.open(.options, context: driver.context)
        driver.press(.downArrow, .downArrow, .downArrow, .rightArrow, .rightArrow)
        #expect(driver.interpreter.variables.value(named: "viewsize") == "120.000000")
        driver.press(.downArrow, .rightArrow)
        #expect(driver.interpreter.variables.value(named: "gamma") == "0.950000")
        driver.press(.downArrow, .downArrow, .rightArrow)
        #expect(driver.interpreter.variables.value(named: "bgmtype") == "none")
        driver.press(.rightArrow)
        #expect(driver.interpreter.variables.value(named: "bgmtype") == "midi")
        #expect(driver.sounds.filter { $0 == MenuSound.slider }.count == 5)
    }

    @Test("The quit credits run twice, then the joke credits start CD track 12 and play steve.wav once")
    func quitCredits() {
        var credits = QuitCredits()
        var tracks: [Int] = []
        var sounds: [String] = []
        for _ in 0..<(60 * 600) {
            let (played, track) = credits.advance(frameTime: 1.0 / 60)
            sounds += played
            if let track { tracks.append(track) }
            if credits.showsJokeCredits, credits.position > 60 { break }
        }
        #expect(tracks == [12])
        #expect(sounds == [MenuSound.credits])
        #expect(QuitCreditText.first.count == 138 && QuitCreditText.second.count == 150)
    }

    @Test("ScrollTitle slides a new title down only after the old one is out of view")
    func titleScroll() {
        var titles = TitleScroll()
        for _ in 0..<60 { titles.advance(toward: "gfx/menu/title0.lmp", frameTime: 0.05) }
        #expect(titles.title == "gfx/menu/title0.lmp" && titles.titleShown == 1 && titles.plaqueShown == 1)
        titles.advance(toward: "gfx/menu/title3.lmp", frameTime: 0.05)
        #expect(titles.title == "gfx/menu/title0.lmp")
        for _ in 0..<60 { titles.advance(toward: "gfx/menu/title3.lmp", frameTime: 0.05) }
        #expect(titles.title == "gfx/menu/title3.lmp" && titles.titleShown == 1)
    }

    @Test("A key held when the menu opens still releases its button (Key_Event)")
    func heldKeyReleases() {
        var host = GameHost()
        host.interpreter.enqueue("bind w +forward\n")
        host.advance(by: 0.1)
        let w = Key(number: UInt8(ascii: "w"))
        host.enqueue(.key(KeyEvent(key: w, isPressed: true)))
        host.advance(by: 0.1)
        #expect(host.buttons[.forward].isHeld)
        host.enqueue(.key(KeyEvent(key: .escape, isPressed: true)))
        host.enqueue(.key(KeyEvent(key: .escape, isPressed: false)))
        host.advance(by: 0.1)
        #expect(host.keyDestination == .menu)
        host.enqueue(.key(KeyEvent(key: w, isPressed: false)))
        host.advance(by: 0.1)
        #expect(!host.buttons[.forward].isHeld)
    }

    @Test("Any key but escape over the mission pack's opening text starts keep1 (KEYS.C)")
    func introKeyStartsKeep() {
        var keyboard = KeyboardState()
        let space = KeyEvent(key: Key(number: UInt8(ascii: " ")), isPressed: true)
        let result = keyboard.handle(space, bindings: KeyBindings(), isShowingMissionPackIntro: true)
        #expect(result.commands == ["map keep1\n"])
        let escape = keyboard.handle(
            KeyEvent(key: .escape, isPressed: true), bindings: KeyBindings(),
            isShowingMissionPackIntro: true)
        #expect(escape.commands.isEmpty && escape.isEscape)
    }
}
