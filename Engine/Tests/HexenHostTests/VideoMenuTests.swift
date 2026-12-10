// SPDX-License-Identifier: GPL-2.0-or-later
// The video menus, checked against HeXen II's VID_WIN.C (VID_MenuKey's cursor arithmetic, Enter, T and D, and
// the five-second test in VID_Update) and Menu.c (the Options menu's Video Options line, last of OPT_*).
import HexenClient
import HexenCommands
import HexenFoundation
import Testing

@testable import HexenHost

@Suite("Video menus")
struct VideoMenuTests {
    private static let variables: [(String, String, Bool)] = [
        ("vid_mode", "-1", false), ("_vid_default_mode_win", "3", true), ("vid_fullscreen", "0", false),
        ("vid_fill", "0", true), ("r_resolution", "0", true), ("scr_hudstyle", "0", true),
        ("scr_hudscale", "0", true), ("scr_sbaralpha", "0.75", true), ("vid_width", "1920", false),
        ("vid_height", "1080", false), ("crosshair", "0", true), ("sw_hudscale", "1", true),
    ]

    /// A host with the video variables, its menu open at Video Options.
    private static func host() -> GameHost {
        var host = GameHost()
        for (name, value, archived) in variables {
            host.interpreter.registerVariable(ConsoleVariable(name, defaultValue: value, isArchived: archived))
        }
        host.interpreter.enqueue("menu_options\n")
        host.advance(by: 0.1)
        _ = press([.upArrow, .upArrow, .enter], on: &host)
        return host
    }

    @discardableResult
    private static func press(_ keys: [Key], on host: inout GameHost) -> HostFrame? {
        for key in keys {
            host.enqueue(.key(KeyEvent(key: key, isPressed: true)))
            host.enqueue(.key(KeyEvent(key: key, isPressed: false)))
        }
        return host.advance(by: 0.1)
    }

    private static func value(_ name: String, _ host: GameHost) -> Float {
        HexenNumber.value(of: host.interpreter.variables.value(named: name) ?? "nan")
    }

    @Test("Video Options is the last Options line and opens the mode list")
    func opensFromOptions() {
        var host = Self.host()
        #expect(host.keyDestination == .menu)
        // The options title slides away before the video menu's slides in.
        for _ in 0..<20 { host.advance(by: 0.1) }
        let menu = host.screenInput(consoleIsDown: false, isConsoleForcedUp: false).menu
        #expect(
            menu.contains {
                if case .slidingPicture("gfx/menu/title7.lmp", nil, _) = $0 { true } else { false }
            })
        // The current mode, 320x200 fullscreen, is printed white; the others in the menu's colour.
        let white = "320x200".utf8.enumerated().map { MenuDrawing.character(Int($1), x: 16 + 8 * $0, y: 108) }
        #expect(white.allSatisfy(menu.contains))
    }

    @Test("Arrows move round WinQuake's grid of three and Enter sets the mode")
    func cursorArithmetic() {
        var host = Self.host()
        Self.press([.leftArrow, .enter], on: &host)
        #expect(Self.value("vid_mode", host) == 2)
        Self.press([.downArrow, .enter], on: &host)
        #expect(Self.value("vid_mode", host) == 5)
        Self.press([.upArrow, .upArrow, .enter], on: &host)
        #expect(Self.value("vid_mode", host) == 14)
        Self.press([.downArrow, .downArrow, .enter], on: &host)
        #expect(Self.value("vid_mode", host) == 5)
    }

    @Test("T shows a mode for five seconds, then the previous one returns; D makes the current one the default")
    func testAndDefault() {
        var host = Self.host()
        Self.press([.downArrow, .enter], on: &host)
        #expect(Self.value("vid_mode", host) == 3)
        Self.press([.rightArrow, Key(number: UInt8(ascii: "t"))], on: &host)
        #expect(Self.value("vid_mode", host) == 4)
        for _ in 0..<30 { host.advance(by: 0.1) }
        #expect(Self.value("vid_mode", host) == 4)
        for _ in 0..<30 { host.advance(by: 0.1) }
        #expect(Self.value("vid_mode", host) == 3)
        Self.press([.enter], on: &host)
        Self.press([Key(number: UInt8(ascii: "d"))], on: &host)
        #expect(Self.value("_vid_default_mode_win", host) == 4)
    }

    @Test("The display-matched 4:3 mode is a fifth fullscreen row, and Enter selects it")
    func nativeMode() {
        var host = Self.host()
        let menu = host.screenInput(consoleIsDown: false, isConsoleForcedUp: false).menu
        let name = "native 4:3".utf8.enumerated().map {
            MenuDrawing.character(Int($1) + 256, x: 16 + 8 * $0, y: 140)
        }
        #expect(name.allSatisfy(menu.contains))
        Self.press([.upArrow, .enter], on: &host)
        #expect(Self.value("vid_mode", host) == 15)
        #expect(VideoMode.all[15].matchesDisplay && VideoMode.all[15].isFullScreen)
    }

    @Test("H steps the software HUD scale 1, 2 … 8, auto, and the menu names the setting")
    func hudScaleKey() {
        var host = Self.host()
        let line = "H for HUD scale: 1x (original)".utf8
        let menu = host.screenInput(consoleIsDown: false, isConsoleForcedUp: false).menu
        #expect(
            line.enumerated().map { MenuDrawing.character(Int($1) + 256, x: 40 + 8 * $0, y: 180) }
                .allSatisfy(menu.contains))
        var seen: [Float] = []
        for _ in 0..<9 {
            Self.press([Key(number: UInt8(ascii: "h"))], on: &host)
            seen.append(Self.value("sw_hudscale", host))
        }
        #expect(seen == [2, 3, 4, 5, 6, 7, 8, 0, 1])
    }

    @Test("The Metal page cycles fullscreen, fill, resolution, HUD style, HUD scale and bar opacity")
    func metalPage() {
        var host = GameHost()
        for (name, value, archived) in Self.variables {
            host.interpreter.registerVariable(ConsoleVariable(name, defaultValue: value, isArchived: archived))
        }
        host.screen.menu.videoMenuKind = .metal
        host.screen.destination = .menu
        host.screen.menu.page = .video
        Self.press([.enter], on: &host)
        #expect(Self.value("vid_fullscreen", host) == 1)
        Self.press([.downArrow, .enter], on: &host)
        #expect(Self.value("vid_fill", host) == 1)
        Self.press([.downArrow, .leftArrow], on: &host)
        #expect(Self.value("r_resolution", host) == 2160)
        Self.press([.downArrow, .rightArrow, .rightArrow, .rightArrow], on: &host)
        #expect(Self.value("scr_hudstyle", host) == 1)
        Self.press([.downArrow, .rightArrow], on: &host)
        #expect(Self.value("scr_hudscale", host) == 1)
        Self.press([.downArrow, .leftArrow], on: &host)
        #expect(abs(Self.value("scr_sbaralpha", host) - 0.65) < 0.001)
        #expect(MetalResolutionChoice.name(1080, width: 2880, height: 1800) == "1728x1080")
        #expect(MetalResolutionChoice.name(0, width: 2880, height: 1800) == "2880x1800")
    }

    @Test("Show Crosshair, two lines above Video Options, turns the crosshair on and off")
    func crosshairLine() {
        var host = Self.host()
        Self.press([.escape, .upArrow, .upArrow, .enter], on: &host)
        #expect(Self.value("crosshair", host) == 1)
        Self.press([.leftArrow], on: &host)
        #expect(Self.value("crosshair", host) == 0)
        let menu = host.screenInput(consoleIsDown: false, isConsoleForcedUp: false).menu
        let label = "Show Crosshair".utf8.enumerated().map {
            MenuDrawing.character(Int($1) + 256, x: 80 + 8 * $0, y: 164)
        }
        #expect(label.allSatisfy(menu.contains))
    }
}
