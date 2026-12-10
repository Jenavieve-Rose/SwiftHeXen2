// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import HexenAssets
import HexenFoundation
import HexenServer
import HexenTestSupport
import HexenVM
import Testing

@testable import HexenHost

/// T8.2, the Swift half: the retail sample saves in the player's `data1` load from the game folder,
/// which is never written, to a playing, signed-on game that goes on as the C engine's did. The C rows
/// after loading them are pinned in `Reference/Fixtures/save/` by `Reference/verify_save.py`, which also
/// compares the two engines' save folders byte for byte in both directions.
@Suite("Retail saves", .tags(.retailData, .parity), .enabled(if: RetailData.isAvailable))
struct SavedGameRetailTests {
    static let fixtures = ReferenceDemos.reference.appending(path: "Fixtures/save")
    static let loadSteps = ReferenceDemos.reference.appending(path: "save/load.txt")

    /// Copies the retail sample into a fresh game folder as `x`, as verify_save.py stages it, and plays
    /// `save/load.txt` with saves going to a separate folder.
    static func playLoad(of sample: String) throws -> (record: ScriptedPlay.Record, saves: URL, game: URL) {
        let data = try #require(RetailData.directory)
        let root = FileManager.default.temporaryDirectory.appending(path: "RetailSaves-\(UUID().uuidString)")
        let game = root.appending(path: "game")
        try FileManager.default.createDirectory(at: game, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: data.appending(path: sample), to: game.appending(path: "x"))
        let saves = SaveDirectory(directory: root.appending(path: "saves"), importDirectory: game)
        let record = try ScriptedPlay.play(
            steps: String(contentsOf: loadSteps, encoding: .utf8), routes: { _ in "" },
            assets: GameAssets(directory: data), saves: saves, saveClock: { ScriptedSave.referenceClock })
        return (record, root.appending(path: "saves"), game)
    }

    @Test("T8.2: the retail saves load to a signed-on game and play on as in C", arguments: ["s0", "quick"])
    func retailSampleLoads(sample: String) throws {
        let (record, saves, game) = try Self.playLoad(of: sample)
        defer { try? FileManager.default.removeItem(at: saves.deletingLastPathComponent()) }
        let pinned = try String(contentsOf: Self.fixtures.appending(path: "\(sample).play.tsv"), encoding: .utf8)
        // The s0 player carries artifacts: the client picks the first as it signs on (SB_InvChanged, Sbar.c)
        // and sends `clc_inv_select`, whose answer delays the pitch drift by a frame, as in C.
        ScriptedPlayTests.expectMatching(record.table, pinned)
        let rows = record.table.split(separator: "\n").dropFirst().map { $0.split(separator: "\t") }
        #expect(rows.count > 20)
        #expect(HexenNumber.value(of: try #require(rows.last)[2]) > HexenNumber.value(of: rows[0][2]))
        // The save written after the load went to the settings folder; the game folder is as it was.
        #expect(FileManager.default.fileExists(atPath: saves.appending(path: "y/info.dat").path))
        let original = try #require(RetailData.directory).appending(path: sample)
        for file in try FileManager.default.contentsOfDirectory(atPath: original.path) {
            #expect(
                try Data(contentsOf: game.appending(path: "x/\(file)"))
                    == Data(contentsOf: original.appending(path: file)))
        }
    }

    @Test("The retail .gip files read as the difference document counts them")
    func retailLevelFilesRead() throws {
        let data = try #require(RetailData.directory)
        let counts = [("s0/demo1.gip", 292, 74), ("s0/demo2.gip", 344, 42), ("quick/demo1.gip", 309, 44)]
        for (file, edicts, free) in counts {
            let level = try SavedLevel(bytes: Array(Data(contentsOf: data.appending(path: file))), file: file)
            let entities = level.blocks.filter { if case .entity = $0 { true } else { false } }
            #expect(entities.count == edicts)
            #expect(entities.count { $0.text.filter { $0 > 32 } == Array("{}".utf8) } == free)
            #expect(level.lightStyles.count == 64)
        }
        let info = try SavedGameInfo(bytes: Array(Data(contentsOf: data.appending(path: "s0/info.dat"))))
        #expect(info.levelName == "demo2" && info.skill == 1 && info.playerClass == 1)
        #expect(String(decoding: info.comment, as: UTF8.self) == "Barbican_____________08/12/2020_09:00__")
    }
}
