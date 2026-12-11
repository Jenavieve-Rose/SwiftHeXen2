// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import HexenAssets
import Observation

/// Tracks the player's chosen game data folder, whether its packs can be mounted, and which games it holds.
///
/// The folder is only ever read. It comes from the launcher's folder picker, remembered between launches,
/// or from the `SWIFTHEXEN2_DATA` environment variable, which wins when set.
@MainActor
@Observable
final class GameDataLibrary {
    enum Status: Equatable {
        case notChosen
        case found(folder: URL, packNames: [String])
        case unusable(folder: URL, reason: String)
    }

    static let environmentKey = "SWIFTHEXEN2_DATA"

    private(set) var status: Status = .notChosen
    /// `data1` and the mission packs or mods beside it: the `-game` folders the launcher offers.
    private(set) var games: [String] = []

    init(environment: [String: String] = [:], remembered: URL? = nil) {
        if let configured = environment[Self.environmentKey], !configured.isEmpty {
            choose(URL(filePath: configured, directoryHint: .isDirectory))
        } else if let remembered {
            choose(remembered)
        }
    }

    var folder: URL? {
        if case .found(let folder, _) = status { folder } else { nil }
    }

    /// The launcher's request for the player's own data, shown above everything else until a usable folder is
    /// chosen: on a first launch with no folder, and when the remembered or chosen folder holds no packs (T10.4).
    struct Prompt: Equatable {
        let title: String
        let message: String
    }

    static let promptMessage =
        "SwiftHeXen2 comes without the game's data. Choose the folder of your own copy of HeXen II: the one "
        + "that holds the data1 folder with pak0.pak and pak1.pak, and the portals folder for the mission pack. "
        + "Copies from Steam, GOG or the CD work."

    var prompt: Prompt? {
        switch status {
        case .notChosen: Prompt(title: "Choose your HeXen II folder to play", message: Self.promptMessage)
        case .unusable: Prompt(title: "That folder has no HeXen II data: choose another", message: Self.promptMessage)
        case .found: nil
        }
    }

    /// Mounts the folder's packs and records the outcome.
    func choose(_ folder: URL) {
        do {
            let fileSystem = try GameFileSystem(directory: folder)
            // Loose files alone are legal for the engine, but not enough to start a game.
            guard !fileSystem.packs.isEmpty else {
                status = .unusable(folder: folder, reason: "no pak0.pak was found in it or in its data1 folder")
                games = []
                return
            }
            status = .found(folder: fileSystem.directory, packNames: fileSystem.packNames)
            games = GameFileSystem.games(in: fileSystem.directory)
        } catch {
            status = .unusable(folder: folder, reason: String(describing: error))
            games = []
        }
    }

    /// The name the launcher shows for a game folder.
    static func title(of game: String) -> String {
        switch game {
        case GameFileSystem.baseGame: "HeXen II"
        case "portals": "Portal of Praevus"
        default: game
        }
    }
}
