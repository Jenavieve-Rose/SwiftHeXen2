// SPDX-License-Identifier: GPL-2.0-or-later
// Chunk 8.9: the launcher's choices outlive the app.
import Foundation
import HexenMetalRenderer
import Testing

@testable import SwiftHeXen2

@Suite("Launch settings")
@MainActor
struct LaunchSettingsTests {
    @Test("Folder, game, renderer and full screen are remembered; a first launch picks data1 and software")
    func remembers() throws {
        let suite = "SwiftHeXen2Tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let first = LaunchSettings(defaults: defaults)
        #expect(first.folder == nil)
        #expect(first.game == "data1")
        #expect(first.renderer == .software)
        #expect(!first.startsFullScreen)

        first.folder = URL(filePath: "/Games/HeXen II", directoryHint: .isDirectory)
        first.game = "portals"
        first.renderer = .metal
        first.startsFullScreen = true

        let second = LaunchSettings(defaults: defaults)
        #expect(second.folder?.path == "/Games/HeXen II")
        #expect(second.game == "portals")
        #expect(second.renderer == .metal)
        #expect(second.startsFullScreen)
    }

    @Test("T10.3: an empty remembered folder is no choice, so the launcher asks for the data folder")
    func emptyFolderIsNotChosen() throws {
        let suite = "SwiftHeXen2Tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("", forKey: "dataFolder")
        let settings = LaunchSettings(defaults: defaults)
        #expect(settings.folder == nil)
        let library = GameDataLibrary(environment: [:], remembered: settings.folder)
        #expect(library.status == .notChosen)
        #expect(library.folder == nil && library.games.isEmpty)
    }

    @Test("A game the folder no longer offers falls back to data1")
    func settlesGame() throws {
        let suite = "SwiftHeXen2Tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = LaunchSettings(defaults: defaults)
        settings.game = "portals"
        let folder = URL(filePath: "/Games/HeXen II/data1", directoryHint: .isDirectory)
        #expect(settings.choice(folder: folder).game == "portals")
        settings.settle(games: ["data1"])
        #expect(settings.game == "data1")
    }
}
