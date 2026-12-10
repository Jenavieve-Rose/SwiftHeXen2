// SPDX-License-Identifier: GPL-2.0-or-later
// Follows Raven's HeXen II Menu.c: M_SinglePlayer_Draw, M_Class_Draw, M_Load_Draw, M_Save_Draw,
// M_MultiPlayer_Draw, M_Options_Draw, M_Keys_Draw and M_Quit_Draw.
import HexenClient
import HexenCommands

extension MenuSystem {
    func drawSinglePlayer(_ frame: MenuFrame, into steps: inout [MenuDrawing]) {
        drawTitle(.singlePlayer, into: &steps)
        let showsOldMission = frame.number("m_oldmission") != 0
        let items = ["NEW MISSION", "LOAD", "SAVE", showsOldMission ? "OLD MISSION" : nil, "VIEW INTRO"]
        drawBigItems(items, cursor: singlePlayerCursor, frame, into: &steps)
    }

    // M_Class_Draw: the names, then the chosen class's portrait inside its frame.
    func drawClassChoice(_ frame: MenuFrame, into steps: inout [MenuDrawing]) {
        drawTitle(.playerClass, into: &steps)
        drawBigItems(Array(Self.classNames.prefix(classCount)), cursor: classCursor, frame, into: &steps)
        steps.append(.picture("gfx/cport\(classCursor + 1).lmp", x: 251, y: 54 + 21))
        steps.append(.maskedPicture("gfx/menu/frame.lmp", x: 242, y: 54))
    }

    // M_Load_Draw and M_Save_Draw.
    func drawSlots(_ page: Page, _ frame: MenuFrame, into steps: inout [MenuDrawing]) {
        drawTitle(page, into: &steps)
        for (slot, title) in slotTitles.enumerated() {
            Self.print(title ?? Self.unusedSlot, x: 16, y: 60 + 8 * slot, into: &steps)
        }
        steps.append(.character(frame.blinkingCursor, x: 8, y: 60 + loadCursor * 8))
    }

    func drawMultiplayer(_ frame: MenuFrame, into steps: inout [MenuDrawing]) {
        drawTitle(.multiplayer, into: &steps)
        let items = ["JOIN A GAME", "NEW GAME", "SETUP", "LOAD", "SAVE"]
        drawBigItems(items, cursor: multiplayerCursor, frame, into: &steps)
        let left = 320 / 2 - 27 * 8 / 2
        // The message stays until five seconds have passed (`host_time - 5 > message_time`).
        if let time = multiplayerMessageTime, !(frame.hostTime - Self.multiplayerMessageSeconds > time) {
            Self.print(Self.multiplayerSaveMessage[0], x: left, y: 168, white: true, into: &steps)
            Self.print(Self.multiplayerSaveMessage[1], x: left, y: 176, white: true, into: &steps)
        }
        Self.print("No Communications Available", x: left, y: 160, white: true, into: &steps)
    }

    func drawOptions(_ frame: MenuFrame, into steps: inout [MenuDrawing]) {
        drawTitle(.options, into: &steps)
        func row(_ line: OptionLine) -> Int { 60 + line.rawValue * 8 }
        func label(_ line: OptionLine, _ text: String) { Self.print(text, x: 16, y: row(line), into: &steps) }
        func slider(_ line: OptionLine, _ range: Float) {
            Self.drawSlider(x: 220, y: row(line), range: range, into: &steps)
        }
        func checkbox(_ line: OptionLine, _ isOn: Bool) {
            Self.print(isOn ? "on" : "off", x: 220, y: row(line), into: &steps)
        }
        label(.customizeControls, "    Customize controls")
        label(.console, "         Go to console")
        label(.defaults, "     Reset to defaults")
        label(.screenSize, "           Screen size")
        slider(.screenSize, (frame.number("viewsize") - 30) / (120 - 30))
        label(.brightness, "            Brightness")
        slider(.brightness, (1 - frame.number("gamma")) / 0.5)
        label(.mouseSpeed, "           Mouse Speed")
        slider(.mouseSpeed, (frame.number("sensitivity") - 1) / 10)
        label(.musicType, "            Music Type")
        let musicType = (frame.variables.value(named: "bgmtype") ?? "").lowercased()
        Self.print(
            musicType == "midi" ? "MIDI" : musicType == "cd" ? "CD" : "None", x: 220, y: row(.musicType),
            into: &steps)
        label(.musicVolume, "          Music Volume")
        slider(.musicVolume, frame.number("bgmvolume"))
        label(.soundVolume, "          Sound Volume")
        slider(.soundVolume, frame.number("volume"))
        label(.alwaysRun, "            Always Run")
        checkbox(.alwaysRun, frame.number("cl_forwardspeed") > 200)
        label(.invertMouse, "          Invert Mouse")
        checkbox(.invertMouse, frame.number("m_pitch") < 0)
        label(.lookspring, "            Lookspring")
        checkbox(.lookspring, frame.number("lookspring") != 0)
        label(.lookstrafe, "            Lookstrafe")
        checkbox(.lookstrafe, frame.number("lookstrafe") != 0)
        label(.crosshair, "        Show Crosshair")
        checkbox(.crosshair, frame.number("crosshair") != 0)
        label(.mouseLook, "            Mouse Look")
        checkbox(.mouseLook, frame.isMouseLooking)
        label(.video, "         Video Options")
        if showsMoreOptions { label(.moreOptions, "          More Options") }
        steps.append(.character(frame.blinkingCursor, x: 200, y: 60 + optionsCursor * 8))
    }

    func drawKeys(_ frame: MenuFrame, into steps: inout [MenuDrawing]) {
        drawTitle(.keys, into: &steps)
        if isGrabbingKey {
            Self.print("Press a key or button for this action", x: 12, y: 64, into: &steps)
        } else {
            Self.print("Enter to change, backspace to clear", x: 18, y: 64, into: &steps)
        }
        if keysTop > 0 { steps.append(.character(128, x: 6, y: 80)) }
        if keysTop + Self.keysVisibleLines < Self.bindableActions.count {
            steps.append(.character(129, x: 6, y: 80 + (Self.keysVisibleLines - 1) * 8))
        }
        for line in 0..<Self.keysVisibleLines {
            let y = 80 + 8 * line
            let action = Self.bindableActions[keysTop + line]
            Self.print(action.name, x: 16, y: y, into: &steps)
            let keys = Self.keys(boundTo: action.command, in: frame.bindings)
            guard let first = keys.first else {
                Self.print("???", x: 140, y: y, into: &steps)
                continue
            }
            Self.print(first.name, x: 140, y: y, into: &steps)
            if keys.count > 1 {
                let width = first.name.utf8.count * 8
                Self.print("or", x: 140 + width + 8, y: y, into: &steps)
                Self.print(keys[1].name, x: 140 + width + 32, y: y, into: &steps)
            }
        }
        let cursor = isGrabbingKey ? Int(UInt8(ascii: "=")) : frame.blinkingCursor
        steps.append(.character(cursor, x: 130, y: 80 + (keysCursor - keysTop) * 8))
    }

    // M_Quit_Draw after its update: the box, the heading, the credits in view and the strips that hide lines
    // scrolling in and out.
    func drawCredits(into steps: inout [MenuDrawing]) {
        let size = QuitCredits.visibleLines
        Self.drawTextBox(x: 0, y: 0, width: 38, lines: 23, into: &steps)
        Self.print("        Hexen II version 1.12       ", x: 16, y: 12, white: true, into: &steps)
        Self.print("         by Raven Software          ", x: 16, y: 20, white: true, into: &steps)
        let top = 36
        let position = credits.position
        let place = Int(position.rounded(.down))
        var y = top - Int((Double(position - Float(place)) * 8).rounded(.down))
        let lines = credits.lines
        for index in 0..<size {
            defer { y += 8 }
            let line = index + place - size
            if line >= lines.count { break }
            guard line >= 0 else { continue }
            Self.print(lines[line], x: 24, y: y, white: lines[line].hasPrefix(" "), into: &steps)
        }
        for column in 0..<(38 - 4) {
            steps.append(.picture("gfx/box_mm2.lmp", x: 24 + column * 8, y: top - 8))
            steps.append(.picture("gfx/box_mm2.lmp", x: 24 + column * 8, y: top - 8 + size * 8))
        }
        Self.print("          Press y to exit           ", x: 16, y: top + size * 8, white: true, into: &steps)
    }
}
