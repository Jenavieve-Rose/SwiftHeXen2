// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import HexenAssets
import HexenHost
import HexenTestSupport
import Testing

/// Design doc 10.1 and T10.1: every level of data1 starts from its campaign checkpoint as the C engine starts it.
/// `Reference/verify_campaign.py` (run by `Scripts/parity.sh`) pins one row per level and class from the C
/// reference's `campaign` capture in `Fixtures/campaign-checkpoints-v1.tsv`; each is played here through the real
/// server and client and must give the same row.
@Suite("Campaign checkpoints", .tags(.retailData, .parity), .enabled(if: RetailData.isAvailable))
struct CampaignTests {
    /// Every level in data1's packs, as the retail scan finds them (`maps/*.bsp`).
    static func packedLevels(_ assets: GameAssets) -> Set<String> {
        Set(
            assets.files.packedPaths.map { $0.lowercased() }
                .filter { $0.hasPrefix("maps/") && $0.hasSuffix(".bsp") }
                .map { String($0.dropFirst("maps/".count).dropLast(".bsp".count)) })
    }

    @Test("10.1: the checkpoint file covers all 42 levels of data1, the start level in every class")
    func checkpointsCoverEveryLevel() throws {
        let directory = try #require(RetailData.directory)
        let levels = Self.packedLevels(try GameAssets(directory: directory))
        let original = CampaignCheckpoints.all.filter { !$0.isMissionPack }
        #expect(levels.count == 42)
        #expect(Set(original.filter { $0.playerClass == 1 }.map(\.map)) == levels, "every level as the Paladin")
        #expect(Set(original.filter { $0.map == "demo1" }.map(\.playerClass)) == [1, 2, 3, 4], "demo1 in every class")
        let missionPack = CampaignCheckpoints.all.filter(\.isMissionPack).map { "\($0.map) \($0.playerClass)" }
        #expect(missionPack == ["demo1 5", "keep1 5"], "the Demoness at both start levels")
        let programs = Dictionary(grouping: original.filter { $0.playerClass == 1 }) { $0.value("program") ?? "" }
        #expect(programs["progs2.dat"]?.map(\.map).sorted() == ["eidolon", "meso9", "rider1a", "rider2c", "romeric6"])
    }

    @Test("T10.1: each level's checkpoint matches C", arguments: CampaignCheckpoints.runnable)
    func checkpointMatchesC(_ checkpoint: CampaignCheckpoint) throws {
        let row = try ScriptedPlay.campaign(
            assets: try Self.assets(for: checkpoint), map: checkpoint.map, playerClass: checkpoint.playerClass)
        #expect(CampaignCheckpoints.difference(of: row, from: checkpoint) == nil, "\(checkpoint): \(row)")
    }

    /// data1 alone for a `v111` row; data1 under the mission pack's folder for a `v112` row.
    static func assets(for checkpoint: CampaignCheckpoint) throws -> GameAssets {
        let directory = try #require(RetailData.directory)
        guard checkpoint.isMissionPack else { return try GameAssets(directory: directory) }
        let missionPack = try #require(RetailData.missionPackDirectory)
        return try GameAssets(files: GameFileSystem(directory: directory, game: missionPack.lastPathComponent))
    }
}
