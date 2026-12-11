// SPDX-License-Identifier: GPL-2.0-or-later
// The mission pack's folder over data1: Raven's HeXen II COMMON.C (COM_InitFilesystem, COM_AddGameDirectory,
// COM_FindFile). Design doc 10.2 and ledger row L-28.
import Foundation
import HexenAssets
import HexenFoundation
import HexenTestSupport
import Testing

@Suite("Mission packs", .tags(.retailData, .missionPackData), .enabled(if: RetailData.hasMissionPack))
struct MissionPackTests {
    private let base: URL

    init() throws {
        base = try #require(RetailData.directory)
    }

    @Test("Game folders beside data1 that hold a pack are offered, data1 first")
    func listsGames() {
        let games = GameFileSystem.games(in: base)
        #expect(games.first == GameFileSystem.baseGame)
        #expect(games.contains(MissionPack.portals.rawValue))
        #expect(!games.dropFirst().contains(GameFileSystem.baseGame))
    }

    @Test("The mission pack's files come first, then data1's: its own program (CRC 26905), strings and objectives")
    func searchesGameFirst() throws {
        let files = try GameFileSystem(directory: base, game: "portals")
        let original = try GameFileSystem(directory: base)
        #expect(files.directory.lastPathComponent.lowercased() == "portals")
        #expect(files.packNames.first?.lowercased() == "pak3.pak")
        #expect(files.packs.count == original.packs.count + 1)
        // `dprograms_t`: the version, then the CRC of the header the program was compiled with.
        let program = try files.file("progs.dat")
        #expect(program.source.lowercased() == "portals")
        #expect(Self.int32(program.contents, at: 0) == 6)
        #expect(Self.int32(program.contents, at: 4) == 26905)
        #expect(Self.int32(try original.file("progs.dat").contents, at: 4) == 38488)
        // The base game's pictures are still found beneath the mission pack.
        #expect(try files.file("gfx/palette.lmp").contents == original.file("gfx/palette.lmp").contents)
        #expect(try StringTable(data: files.file(StringTable.path).contents).lines.count == 562)
        #expect(try StringTable(data: original.file(StringTable.path).contents).lines.count == 409)
        #expect(try ObjectiveList(data: files.file(ObjectiveList.path).contents).lines.count == 65)
        #expect(!original.contains(ObjectiveList.path))
        #expect(files.contains("maps/keep1.bsp") && !original.contains("maps/keep1.bsp"))
    }

    @Test("Music is found loose, the mission pack's folder first")
    func findsMusic() throws {
        let files = try GameFileSystem(directory: base, game: "portals")
        let packMusic = try #require(files.looseFileURL("music/tulku1.ogg"))
        #expect(
            packMusic.deletingLastPathComponent().deletingLastPathComponent().lastPathComponent.lowercased()
                == "portals")
        // data1's music is still found beneath it.
        let original = try GameFileSystem(directory: base)
        #expect(original.looseFileURL("music/tulku1.ogg") == nil)
        #expect(files.looseFileURL("music/casa1.ogg") == original.looseFileURL("music/casa1.ogg"))
        #expect(files.looseFileURL("music/casa1.ogg") != nil)
        #expect(files.looseFileURL("../data1/music/casa1.ogg") == nil)
    }

    @Test("The game folder says whether the mission pack is mounted")
    func detectsMissionPack() throws {
        #expect(try GameFileSystem(directory: base).missionPack == nil)
        #expect(try GameFileSystem(directory: base, game: "data1").missionPack == nil)
        #expect(try GameFileSystem(directory: base, game: "portals").missionPack == .portals)
        #expect(try GameFileSystem(directory: base, game: "PORTALS").missionPack == .portals)
        #expect(MissionPack.portals.startLevel == "keep1")
    }

    @Test("An unknown game folder is refused")
    func refusesUnknown() {
        #expect(throws: MalformedDataError.self) { try GameFileSystem(directory: base, game: "nonesuch") }
        #expect(throws: MalformedDataError.self) { try GameFileSystem(directory: base, game: "../data1") }
    }

    private static func int32(_ data: Data, at offset: Int) -> Int32 {
        data.dropFirst(offset).prefix(4).reversed().reduce(0) { $0 << 8 | Int32($1) }
    }
}
