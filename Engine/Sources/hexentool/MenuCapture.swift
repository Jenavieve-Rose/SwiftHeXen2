// SPDX-License-Identifier: GPL-2.0-or-later
// Writes the same screens as the C reference's `menu` capture mode (Reference/capture_menu.c), so
// Reference/verify_menus.py can compare HeXen II's menus index for index.
import Foundation
import HexenAssets
import HexenClient
import HexenCommands
import HexenFoundation
import HexenHost
import HexenSoftwareRenderer

/// Starts the game as `hexen.rc` does (its `menu_main` opens the main menu), then plays the steps: each presses
/// its keys, runs its host frames of 0.05 seconds, and may save the finished 320 by 200 screen and its palette.
struct MenuCapture {
    /// One line of the steps file: keys, a tab, host frames, a tab, and a capture name or `-`.
    struct Step {
        var keys: [String]
        var frames: Int
        var capture: String?
    }

    /// The pseudo-key that opens the save menu with no game running (`M_Menu_Save_f` with `sv.active` forced).
    static let saveMenuKey = "SAVEMENU"
    static let frameDuration: Float = 0.05

    let steps: [Step]
    let output: URL

    init(steps text: String, output: URL) throws {
        self.output = output
        steps = try text.split(separator: "\n").compactMap { line in
            guard !line.hasPrefix("#"), !line.allSatisfy(\.isWhitespace) else { return nil }
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard fields.count == 3, let frames = Int(fields[1]) else {
                throw ToolCommand.UsageError(description: "bad menu step: \(line)")
            }
            let keys = fields[0] == "-" ? [] : fields[0].split(separator: " ").map(String.init)
            return Step(keys: keys, frames: frames, capture: fields[2] == "-" ? nil : fields[2])
        }
    }

    func run(assets: GameAssets) throws -> String {
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        var session = try GameSession(assets: assets, transport: nil)
        session.start(scripts: StartupScripts(files: assets.files))
        // Menu.c has no line after Video Options on the Mac's reference: hide SwiftHeXen2's own (D-45).
        session.showsMoreOptions = false
        let renderer = try SoftwareRenderer(assets: assets)
        var captured = 0
        for step in steps {
            for name in step.keys { try press(name, on: &session) }
            for _ in 0..<step.frames { session.advance(by: Self.frameDuration) }
            guard let name = step.capture else { continue }
            renderer.renderScreen(session.displayHUD)
            try Data(renderer.framebuffer.pixels).write(to: output.appending(path: name + ".idx"))
            try Data(session.screenPalette).write(to: output.appending(path: name + ".pal"))
            captured += 1
        }
        return "menus: \(captured) screens\n"
    }

    /// The scripts the C reference's run folder offers: the loose `hexen.rc`, and the rest from the packs only
    /// (the mission pack's first), so the player's own `default.cfg`, `config.cfg` and `autoexec.cfg` change
    /// nothing.
    struct StartupScripts: ScriptSource {
        let files: GameFileSystem

        func script(named name: String) -> String? {
            if name.lowercased() == "hexen.rc" { return PackedScripts(files: files).script(named: name) }
            guard let contents = files.packs.lazy.compactMap({ $0.contents(of: name) }).first else { return nil }
            return String(decoding: contents.prefix { $0 != 0 }, as: UTF8.self)
        }
    }

    // Key_Event down and up, as the C capture sends them between host frames.
    private func press(_ name: String, on session: inout GameSession) throws {
        if name == Self.saveMenuKey {
            session.openSaveMenuWithoutGame()
            return
        }
        guard let key = Key(name: name) else { throw ToolCommand.UsageError(description: "unknown key \(name)") }
        session.enqueue(.key(KeyEvent(key: key, isPressed: true)))
        session.enqueue(.key(KeyEvent(key: key, isPressed: false)))
    }
}
