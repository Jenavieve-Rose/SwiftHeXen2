// SPDX-License-Identifier: GPL-2.0-or-later
// Version 50 models follow Raven's HeXen II MODEL.C (Mod_LoadAliasModelNew, ALIAS_NEWVERSION).
import Foundation
import HexenAssets
import HexenTestSupport
import Testing

/// T10.3: every file of the mission pack's `pak3.pak` decodes with the decoder its name calls for, and every
/// version 50 (`RAPO`) model among them.
@Suite("T10.3 Mission pack data", .tags(.retailData, .missionPackData), .enabled(if: RetailData.hasMissionPack))
struct MissionPackAssetTests {
    /// What `pak3.pak` holds, by extension: 245 entries.
    private static let expectedCounts = [
        "mdl": 108, "wav": 63, "lmp": 29, "bsp": 17, "spr": 16, "mid": 10, "cfg": 1, "dem": 1,
    ]

    private let assets: GameAssets
    private let pack: PackFile

    init() throws {
        let files = try GameFileSystem(directory: try #require(RetailData.directory), game: "portals")
        assets = try GameAssets(files: files)
        pack = try #require(files.packs.first { $0.name.lowercased() == "pak3.pak" })
    }

    private func paths(withExtension fileExtension: String) -> [String] {
        pack.paths.filter { ($0 as NSString).pathExtension.lowercased() == fileExtension }
    }

    @Test("pak3.pak holds 245 files: 108 models, 63 sounds, 29 pictures, 17 maps, 16 sprites and 10 songs")
    func counts() {
        #expect(pack.paths.count == 245)
        for (fileExtension, count) in Self.expectedCounts {
            #expect(paths(withExtension: fileExtension).count == count, "\(fileExtension)")
        }
    }

    @Test("Every version 50 model decodes: 100 of the pack's 108 models are RAPO")
    func versionFiftyModels() throws {
        var formats: [AliasModel.Format: Int] = [:]
        for path in paths(withExtension: "mdl") {
            let model = try AliasModel(data: assets.files.file(path).contents, file: path)
            formats[model.format, default: 0] += 1
            #expect(!model.frames.isEmpty, "\(path)")
            #expect(!model.triangles.isEmpty, "\(path)")
        }
        #expect(formats[.expanded] == 100)
        #expect(formats[.original] == 8)
    }

    @Test("Every packed file decodes", arguments: ["bsp", "mdl", "spr", "wav", "lmp", "mid"])
    func decodes(fileExtension: String) throws {
        for path in paths(withExtension: fileExtension) {
            let asset = try assets.decodeAsset(at: path)
            if case .uninterpreted = asset { Issue.record("\(path) has no decoder") }
            // One sound, sound/pent/jump.wav, is 44,100 Hz; the mixer resamples every rate (SND_MEM.C).
            if case .sound(let sound) = asset {
                #expect([11025, 22050, 44100].contains(sound.sampleRate), "\(path)")
            }
        }
    }
}
