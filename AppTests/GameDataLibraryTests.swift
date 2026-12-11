// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import HexenTestSupport
import Testing

@testable import SwiftHeXen2

@Suite("Game data library")
@MainActor
struct GameDataLibraryTests {
    @Test("Starts with no folder chosen when the environment names none")
    func startsUnchosen() {
        #expect(GameDataLibrary(environment: [:]).status == .notChosen)
        #expect(GameDataLibrary(environment: ["SWIFTHEXEN2_DATA": ""]).status == .notChosen)
    }

    @Test("A folder without pack files is reported as unusable")
    func rejectsEmptyFolder() throws {
        let folder = FileManager.default.temporaryDirectory.appending(
            path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let library = GameDataLibrary()
        library.choose(folder)
        guard case .unusable(let reported, _) = library.status else {
            Issue.record("Expected .unusable, got \(library.status)")
            return
        }
        #expect(reported == folder)
    }

    @Test("First launch without data asks for the HeXen II folder (T10.4)")
    func firstLaunchPrompts() throws {
        let library = GameDataLibrary(environment: [:], remembered: nil)
        let prompt = try #require(library.prompt)
        #expect(prompt.title == "Choose your HeXen II folder to play")
        #expect(prompt.message.contains("data1"))
        #expect(prompt.message.contains("pak0.pak"))
        #expect(library.folder == nil)
        #expect(library.games.isEmpty)
    }

    @Test("A remembered folder that lost its data asks again (T10.4)")
    func emptyRememberedFolderPrompts() throws {
        let folder = FileManager.default.temporaryDirectory.appending(
            path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let library = GameDataLibrary(environment: [:], remembered: folder)
        let prompt = try #require(library.prompt)
        #expect(prompt.title == "That folder has no HeXen II data: choose another")
        #expect(prompt.message == GameDataLibrary.promptMessage)
        #expect(library.folder == nil)
    }

    @Test("The retail folder mounts both packs", .tags(.retailData), .enabled(if: RetailData.isAvailable))
    func mountsRetailData() throws {
        let folder = try #require(RetailData.directory)
        let library = GameDataLibrary(environment: ["SWIFTHEXEN2_DATA": folder.path])
        guard case .found(_, let packNames) = library.status else {
            Issue.record("Expected .found, got \(library.status)")
            return
        }
        #expect(packNames.count == 2)
        #expect(library.prompt == nil)
        #expect(library.games.first == "data1")
        #expect(library.games.contains("portals") == RetailData.hasMissionPack)
        // The folder above data1 is accepted too, as the launcher's folder picker most often gives it.
        let install = GameDataLibrary(environment: ["SWIFTHEXEN2_DATA": folder.deletingLastPathComponent().path])
        #expect(install.folder?.standardizedFileURL == library.folder?.standardizedFileURL)
    }
}
