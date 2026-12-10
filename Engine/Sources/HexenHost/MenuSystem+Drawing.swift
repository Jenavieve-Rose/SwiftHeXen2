// SPDX-License-Identifier: GPL-2.0-or-later
// Follows Raven's HeXen II Menu.c (M_Draw, ScrollTitle's drawing, M_DrawBigString, M_DrawBigCharacter's advance,
// M_DrawSlider, M_DrawCheckbox, M_DrawTextBox, M_Print, M_PrintWhite) and Screen.c (Plaque_Draw, for
// SCR_ModalMessage's question).
import Foundation
import HexenAssets
import HexenClient
import HexenCommands
import HexenFoundation

/// What the menus read to draw a frame.
struct MenuFrame {
    var consoleIsDown = false
    /// `host_time`, which spins the cursor.
    var hostTime = 0.0
    /// `realtime`, which blinks the line cursors.
    var realTime = 0.0
    var variables = ConsoleVariables()
    var bindings = KeyBindings()
    var isMouseLooking = false

    /// `12 + ((int)(realtime*4)&1)`: the line cursor's two glyphs.
    var blinkingCursor: Int { 12 + (Int(realTime * 4) & 1) }
    /// `gfx/menu/menudot%i.lmp`, frame `(int)(host_time * 10) % 8 + 1`.
    var spinningCursor: String { "gfx/menu/menudot\(Int(hostTime * 10) % 8 + 1).lmp" }

    func number(_ name: String) -> Float { HexenNumber.value(of: variables.value(named: name) ?? "0") }
}

extension MenuSystem {
    /// M_Draw: a faded game, or a full console background while the console is down, then the page.
    func drawing(_ frame: MenuFrame) -> [MenuDrawing] {
        if page == .confirmNewGame {
            // SCR_ModalMessage draws the faded game and the question, without the menu.
            var steps: [MenuDrawing] = [.fadeScreen]
            Self.drawNewGameQuestion(into: &steps)
            return steps
        }
        var steps: [MenuDrawing] = [frame.consoleIsDown ? .consoleBackground : .fadeScreen]
        draw(page, frame, into: &steps)
        return steps
    }

    func draw(_ page: Page, _ frame: MenuFrame, into steps: inout [MenuDrawing]) {
        switch page {
        case .main:
            drawTitle(page, into: &steps)
            let items = ["SINGLE PLAYER", "MULTIPLAYER", "OPTIONS", "HELP", "QUIT"]
            drawBigItems(items, cursor: mainCursor, frame, into: &steps)
        case .singlePlayer, .confirmNewGame:
            drawSinglePlayer(frame, into: &steps)
        case .playerClass: drawClassChoice(frame, into: &steps)
        case .difficulty:
            drawTitle(page, into: &steps)
            let names = Self.difficultyNames[Self.difficultyClass(frame.variables)]
            drawBigItems(names, cursor: difficultyCursor, frame, into: &steps)
        case .load, .save: drawSlots(page, frame, into: &steps)
        case .multiplayer: drawMultiplayer(frame, into: &steps)
        case .options: drawOptions(frame, into: &steps)
        case .moreOptions: drawMoreOptions(frame, into: &steps)
        case .keys: drawKeys(frame, into: &steps)
        case .video: drawVideo(into: &steps, realTime: frame.realTime, variables: frame.variables, kind: videoMenuKind)
        case .help: steps.append(.picture(String(format: "gfx/menu/help%02d.lmp", helpPage + 1), x: 0, y: 0))
        case .quit:
            if let pageBeforeQuit { draw(pageBeforeQuit, frame, into: &steps) }
            drawCredits(into: &steps)
        }
    }

    /// Each page's title (the first argument of its ScrollTitle call).
    static func title(of page: Page) -> String {
        switch page {
        case .main: "gfx/menu/title0.lmp"
        case .singlePlayer, .confirmNewGame: "gfx/menu/title1.lmp"
        case .playerClass: "gfx/menu/title2.lmp"
        case .options, .moreOptions: "gfx/menu/title3.lmp"
        case .multiplayer: "gfx/menu/title4.lmp"
        case .difficulty: "gfx/menu/title5.lmp"
        case .keys: "gfx/menu/title6.lmp"
        case .video: "gfx/menu/title7.lmp"
        case .load: "gfx/menu/load.lmp"
        case .save: "gfx/menu/save.lmp"
        case .help, .quit: ""
        }
    }

    /// ScrollTitle's drawing: the title in view (perhaps still the last page's), and the plaque but on the keys
    /// menu.
    func drawTitle(_ page: Page, into steps: inout [MenuDrawing]) {
        steps.append(.slidingPicture(titles.title, x: nil, shown: titles.titleShown))
        if page != .keys { steps.append(.slidingPicture(TitleScroll.plaque, x: 10, shown: titles.plaqueShown)) }
    }

    /// Big-font items 20 pixels apart from (72, 60), with the spinning cursor beside the chosen one. A `nil`
    /// item leaves its line empty.
    func drawBigItems(_ items: [String?], cursor: Int, _ frame: MenuFrame, into steps: inout [MenuDrawing]) {
        for (index, item) in items.enumerated() {
            if let item { drawBigString(item, x: 72, y: 60 + index * 20, into: &steps) }
        }
        steps.append(.maskedPicture(frame.spinningCursor, x: 43, y: 54 + cursor * 20))
    }

    /// M_DrawBigString: each character advances by the kerning to the next. A space advances 32; a letter
    /// before a space or the end advances nothing; anything but `A` to `Z` and `/` draws nothing.
    func drawBigString(_ text: String, x: Int, y: Int, into steps: inout [MenuDrawing]) {
        let bytes = Array(text.utf8)
        var x = x
        for (index, byte) in bytes.enumerated() {
            if byte == UInt8(ascii: " ") {
                x += 32
                continue
            }
            guard let glyph = Self.bigGlyph(byte) else { continue }
            steps.append(.bigCharacter(glyph, x: x, y: y))
            guard index + 1 < bytes.count, let next = Self.bigGlyph(bytes[index + 1]) else { continue }
            x += bigFontKerning?.advance(from: glyph, to: next) ?? 20
        }
    }

    // M_DrawBigCharacter: `/` is glyph 26; otherwise the code less 65, kept when it is 0 to 26.
    private static func bigGlyph(_ byte: UInt8) -> Int? {
        let glyph = byte == UInt8(ascii: "/") ? 26 : Int(byte) - 65
        return (0..<27).contains(glyph) ? glyph : nil
    }

    // M_DrawSlider: ten bar glyphs between two ends, the knob placed by `range`.
    static func drawSlider(x: Int, y: Int, range: Float, into steps: inout [MenuDrawing]) {
        let range = min(max(range, 0), 1)
        steps.append(.character(256, x: x - 8, y: y))
        for index in 0..<10 { steps.append(.character(257, x: x + index * 8, y: y)) }
        steps.append(.character(258, x: x + 80, y: y))
        // `x + (SLIDER_RANGE-1)*8 * range`: an int plus a float, truncated.
        steps.append(.character(259, x: Int(Float(x) + Float(9 * 8) * range), y: y))
    }

    /// M_DrawTextBox: the box pictures around `width` by `lines` characters.
    static func drawTextBox(x: Int, y: Int, width: Int, lines: Int, into steps: inout [MenuDrawing]) {
        func column(_ x: Int, top: String, middle: (Int) -> String, bottom: String) {
            steps.append(.maskedPicture(top, x: x, y: y))
            for line in 0..<lines { steps.append(.maskedPicture(middle(line), x: x, y: y + 8 * (line + 1))) }
            steps.append(.maskedPicture(bottom, x: x, y: y + 8 * (lines + 1)))
        }
        column(x, top: "gfx/box_tl.lmp", middle: { _ in "gfx/box_ml.lmp" }, bottom: "gfx/box_bl.lmp")
        var columnX = x + 8
        var remaining = width
        while remaining > 0 {
            column(
                columnX, top: "gfx/box_tm.lmp", middle: { $0 >= 1 ? "gfx/box_mm2.lmp" : "gfx/box_mm.lmp" },
                bottom: "gfx/box_bm.lmp")
            remaining -= 2
            columnX += 16
        }
        column(columnX, top: "gfx/box_tr.lmp", middle: { _ in "gfx/box_mr.lmp" }, bottom: "gfx/box_br.lmp")
    }

    /// M_Print (glyph + 256, HeXen II's gold set) and M_PrintWhite (the glyph itself).
    static func print(_ text: String, x: Int, y: Int, white: Bool = false, into steps: inout [MenuDrawing]) {
        for (index, byte) in text.utf8.enumerated() {
            steps.append(.character(white ? Int(byte) : Int(byte) + 256, x: x + 8 * index, y: y))
        }
    }

    /// Plaque_Draw of "Are you sure you want to\nstart a new game?\n" at 320 by 200. FindTextBreaks splits only
    /// at spaces and `@`, so the newlines stay in the second line and print as glyph 266.
    private static func drawNewGameQuestion(into steps: inout [MenuDrawing]) {
        let lines = ["Are you sure you want", "to\nstart a new game?\n"]
        let top = (25 - lines.count) * 8 / 2
        drawTextBox(x: 32, y: top - 16, width: 30, lines: lines.count + 2, into: &steps)
        for (index, line) in lines.enumerated() {
            print(line, x: (40 - line.utf8.count) * 8 / 2, y: top + 8 * index, into: &steps)
        }
    }
}
