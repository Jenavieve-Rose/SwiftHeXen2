// SPDX-License-Identifier: GPL-2.0-or-later
// Writes the same screens as the C reference's `hud` capture mode (Reference/capture_hud.c), so
// Reference/verify_hud.py can compare the status bar, plaques and intermission screens.
import Foundation
import HexenAssets
import HexenClient
import HexenFoundation
import HexenHost
import HexenSoftwareRenderer

/// Plays a demo at 60 host frames a second through the software renderer, following a hud script: console
/// commands and server messages before given host frames, and the finished screen saved after others.
struct HUDCapture {
    let demo: String
    let script: URL
    let output: URL

    struct ScriptError: Error, CustomStringConvertible {
        let description: String
    }

    /// One line of the script: what to do at the start of a host frame, or after it.
    enum Action: Equatable {
        case command(String)
        case message([UInt8])
        case capture
    }

    func run(assets: GameAssets) throws -> String {
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let actions = try Self.parse(String(contentsOf: script, encoding: .utf8))
        var player = try DemoPlayer(assets: assets, demoNamed: demo)
        let renderer = try SoftwareRenderer(assets: assets)
        renderer.settings.notifyTime = 0
        renderer.settings.viewSize = 110
        player.viewSize = 110
        var clock = HostClock()
        var playerClass: Float = 5
        var captured = 0
        while player.ending == nil {
            let number = player.client.frameNumber + 1
            let frameActions = actions[number] ?? []
            // C parses the messages before the host frame and runs the console text at its start.
            for case .message(let bytes) in frameActions { try player.changeClient { try $0.receive(bytes) } }
            for case .command(let text) in frameActions { try Self.run(text, on: &player, playerClass: &playerClass) }
            _ = clock.advance(by: 1 / 60)
            guard var frame = try player.advance(delta: clock.frameDuration, observer: nil) else { continue }
            frame.hud.playerClass = playerClass
            renderer.render(frame)
            guard frameActions.contains(.capture) else { continue }
            let name = String(format: "hud-%06d.idx", frame.number)
            try Data(renderer.framebuffer.pixels).write(to: output.appending(path: name))
            captured += 1
        }
        return "\(demo): \(captured) hud screens in \(player.client.frameNumber) host frames\n"
    }

    /// The console commands the scripts use, as Sbar.c's command functions and the `_cl_playerclass` setting.
    private static func run(_ text: String, on player: inout DemoPlayer, playerClass: inout Float) throws {
        let words = text.split(separator: " ")
        switch words.first {
        case "invright": player.changeClient { $0.selectInventoryRight() }
        case "invleft": player.changeClient { $0.selectInventoryLeft() }
        case "invuse": _ = player.changeClient { $0.useInventory() }
        case "+showinfo": player.changeClient { $0.showInformation() }
        case "-showinfo": player.changeClient { $0.hideInformation(viewSize: 110) }
        case "+showdm": player.changeClient { $0.showScores(true) }
        case "-showdm": player.changeClient { $0.showScores(false) }
        case "_cl_playerclass" where words.count == 2: playerClass = HexenNumber.value(of: words[1])
        default: throw ScriptError(description: "unknown hud command: \(text)")
        }
    }

    /// The script's actions by host frame, in order.
    static func parse(_ text: String) throws -> [Int: [Action]] {
        var actions: [Int: [Action]] = [:]
        for line in text.split(separator: "\n") where !line.hasPrefix("#") {
            let parts = line.split(separator: "\t", maxSplits: 1)
            guard parts.count == 2, let frame = Int(parts[0]) else { continue }
            let action = String(parts[1])
            if action == "capture" {
                actions[frame, default: []].append(.capture)
            } else if action.hasPrefix("command ") {
                actions[frame, default: []].append(.command(String(action.dropFirst(8))))
            } else if action.hasPrefix("message ") {
                let bytes = action.dropFirst(8).split(separator: " ").compactMap { UInt8($0, radix: 16) }
                actions[frame, default: []].append(.message(bytes))
            } else {
                throw ScriptError(description: "unknown hud action: \(action)")
            }
        }
        return actions
    }
}
