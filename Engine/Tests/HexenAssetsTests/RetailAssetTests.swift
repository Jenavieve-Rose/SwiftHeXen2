// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import HexenAssets
import HexenTestSupport
import Testing

/// T2.8: every packed file of the retail game decodes with the decoder its name calls for.
@Suite("T2.8 Retail game data", .tags(.retailData), .enabled(if: RetailData.isAvailable))
struct RetailAssetTests {
    /// How many unique packed paths of each extension the v1.11 `pak0` and `pak1` hold.
    private static let expectedCounts = [
        "bsp": 42, "mdl": 367, "spr": 50, "wav": 431, "lmp": 297, "mid": 16, "wad": 1,
    ]

    private let assets: GameAssets

    init() throws {
        assets = try GameAssets(directory: try #require(RetailData.directory))
    }

    private func paths(withExtension fileExtension: String) -> [String] {
        assets.files.packedPaths.filter { ($0 as NSString).pathExtension.lowercased() == fileExtension }
    }

    @Test("Each kind of file has the retail count")
    func counts() {
        for (fileExtension, count) in Self.expectedCounts {
            #expect(paths(withExtension: fileExtension).count == count, "\(fileExtension)")
        }
    }

    @Test("Every packed file decodes", arguments: ["bsp", "mdl", "spr", "wav", "lmp", "mid", "wad", "txt"])
    func decodes(fileExtension: String) throws {
        for path in paths(withExtension: fileExtension) {
            let asset = try assets.decodeAsset(at: path)
            if case .uninterpreted = asset, fileExtension != "txt" {
                Issue.record("\(path) has no decoder")
            }
            if case .sound(let sound) = asset {
                #expect(sound.sampleRate == 11025 || sound.sampleRate == 22050, "\(path)")
            }
        }
    }

    @Test("Every WAD picture decodes")
    func wadPictures() throws {
        let wad = try assets.wad()
        let pictures = wad.lumps.filter { $0.kind == .picture }
        #expect(!pictures.isEmpty)
        for lump in pictures { _ = try wad.picture(named: lump.name) }
    }

    @Test("Every file of the mission pack decodes", .enabled(if: RetailData.hasMissionPack))
    func missionPack() throws {
        let directory = try #require(RetailData.directory)
        let files = try GameFileSystem(directory: directory, game: "portals")
        let portals = try GameAssets(files: files)
        let packed = try #require(files.packs.first { $0.name.lowercased() == "pak3.pak" })
        for path in packed.paths where !path.hasSuffix(".dat") && !path.hasSuffix(".cfg") {
            _ = try portals.decodeAsset(at: path)
        }
    }
}
