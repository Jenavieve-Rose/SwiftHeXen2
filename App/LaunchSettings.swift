// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import HexenFoundation
import HexenMetalRenderer
import Observation

/// The launcher's choices, remembered between launches: the data folder, the game, the class, the renderer and
/// full screen. Bindings and volumes are kept by the game itself, in each game's `config.cfg`.
@MainActor
@Observable
final class LaunchSettings {
    private enum Keys {
        static let folder = "dataFolder"
        static let game = "game"
        static let playerClass = "playerClass"
        static let renderer = "renderer"
        static let fullScreen = "fullScreen"
    }

    /// The mission pack's folder: the one game that offers the Demoness.
    static let missionPackGame = "portals"

    private let defaults: UserDefaults

    var folder: URL? {
        didSet { defaults.set(folder?.path, forKey: Keys.folder) }
    }
    var game: String {
        didSet { defaults.set(game, forKey: Keys.game) }
    }
    /// The class a new game starts with, as the class menu's `playerclass` sets it.
    var playerClass: PlayerClass {
        didSet { defaults.set(playerClass.rawValue, forKey: Keys.playerClass) }
    }
    var renderer: GameDisplay.Backend {
        didSet { defaults.set(renderer.rawValue, forKey: Keys.renderer) }
    }
    var startsFullScreen: Bool {
        didSet { defaults.set(startsFullScreen, forKey: Keys.fullScreen) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        // An empty path is no choice at all, so the launcher asks for the folder.
        folder = defaults.string(forKey: Keys.folder).flatMap {
            $0.isEmpty ? nil : URL(filePath: $0, directoryHint: .isDirectory)
        }
        game = defaults.string(forKey: Keys.game) ?? "data1"
        playerClass = PlayerClass(rawValue: defaults.integer(forKey: Keys.playerClass)) ?? .paladin
        renderer = defaults.string(forKey: Keys.renderer).flatMap(GameDisplay.Backend.init(rawValue:)) ?? .software
        startsFullScreen = defaults.bool(forKey: Keys.fullScreen)
    }

    /// The classes `game` offers: the original four, and the Demoness only in the mission pack, whose program is
    /// the only one that has her. (v1.12's Menu.c lists all five whatever the game.)
    static func classes(for game: String) -> [PlayerClass] {
        game.lowercased() == missionPackGame ? PlayerClass.allCases : PlayerClass.originalClasses
    }

    /// Keeps the game and class to ones the chosen folder offers: `data1` when the game has gone, the Paladin when
    /// the class is the Demoness outside the mission pack.
    func settle(games: [String]) {
        if !games.contains(game) { game = "data1" }
        if !Self.classes(for: game).contains(playerClass) { playerClass = .paladin }
    }

    /// What Play hands the game window for `folder`.
    func choice(folder: URL) -> LaunchChoice {
        LaunchChoice(
            folder: folder, game: game,
            playerClass: Self.classes(for: game).contains(playerClass) ? playerClass.rawValue : nil,
            renderer: renderer.rawValue, startsFullScreen: startsFullScreen)
    }
}

/// What the launcher hands the game window.
struct LaunchChoice: Hashable, Codable {
    var folder: URL
    var game: String
    /// The class number (`playerclass`), or `nil` to keep the one `config.cfg` remembers.
    var playerClass: Int?
    var renderer: String
    var startsFullScreen: Bool
}
