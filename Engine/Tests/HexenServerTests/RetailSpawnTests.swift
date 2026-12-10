// SPDX-License-Identifier: GPL-2.0-or-later
import CryptoKit
import Foundation
import HexenAssets
import HexenServer
import HexenTestSupport
import HexenVM
import Testing

/// T3.7: retail levels spawn exactly as Raven's engine spawns them. The hashes are of the traces
/// the C reference writes, which Reference/verify_spawn.py compares byte for byte.
@Suite("Retail level spawning", .tags(.retailData), .enabled(if: RetailData.isAvailable))
struct RetailSpawnTests {
    private static let plainHash = "02e065db8e3de097beae00d1648e23076976e0306cf977e65afa6c7957c4b6ce"
    private static let fullHash = "8960c6099ff5f6622c3a9f990d5e21d08e9311c46dc3a0b95f3eb7445038c805"

    @Test("Retail start map spawn", arguments: [Float(1), 2, 3, 4])
    func retailStart(playerClass: Float) throws {
        let files = try GameFileSystem(directory: try #require(RetailData.directory))
        let assets = try GameAssets(files: files)
        var programs = ProgramLibrary(files: files)
        var settings = LevelSpawner.Settings()
        settings.playerClass = playerClass
        let level = try GameServer.spawnLevel(
            named: "demo1", map: try assets.map(named: "demo1"), program: try programs.program(forMap: "demo1"),
            resources: assets, settings: settings, recordsTrace: true)
        #expect(level.entities.count == 592)
        #expect(level.entities.first?.className == "worldspawn")
        // 330 models and 215 sounds, after the empty entry C keeps at index 0.
        #expect(level.modelPrecache.prefix(3) == ["", "maps/demo1.bsp", "*1"])
        #expect(level.modelPrecache.dropFirst().count == 330)
        #expect(level.soundPrecache.dropFirst().count == 215)
        #expect(level.music.midiName == "casa1")
        #expect(level.music.cdTrack == 2)
        #expect(Self.hash(SpawnTrace(level, includesFields: false)) == Self.plainHash)
        #expect(Self.hash(SpawnTrace(level, includesFields: true)) == Self.fullHash)
    }

    @Test("Each map runs the program maplist.txt gives it")
    func programPerMap() throws {
        let files = try GameFileSystem(directory: try #require(RetailData.directory))
        var programs = ProgramLibrary(files: files)
        #expect(programs.mapList.program(forMap: "demo1") == "progs.dat")
        #expect(programs.mapList.program(forMap: "RIDER1A") == "progs2.dat")
        let original = try programs.program(forMap: "demo1")
        let second = try programs.program(forMap: "rider1a")
        #expect(original.statements.count == 61718)
        #expect(second.statements.count == 58202)
        // Going back to a map swaps the first program back in without reading it again.
        #expect(try programs.program(forMap: "village1").statements.count == 61718)
    }

    private static func hash(_ trace: SpawnTrace) -> String {
        SHA256.hash(data: trace.bytes).map { String(format: "%02x", $0) }.joined()
    }
}
