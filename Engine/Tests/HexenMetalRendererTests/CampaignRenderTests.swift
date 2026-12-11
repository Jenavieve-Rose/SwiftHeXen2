// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import HexenAssets
import HexenClient
import HexenHost
import HexenMetalRenderer
import HexenTestSupport
import Testing

/// T10.1: every level of data1, and the mission pack's start levels when it is present, plays from its campaign
/// checkpoint (`HexenHostTests/Fixtures/campaign-checkpoints-v1.tsv`, pinned from the C reference) and its last
/// frame draws in both renderers. CampaignTests compares the checkpoint rows with C; this draws them.
@Suite(
    "Campaign checkpoints in both renderers", .tags(.retailData),
    .enabled(if: MetalTestSupport.isAvailable))
struct CampaignRenderTests {
    /// A drawn level has many colours, and none of them covers most of the screen; a blank, cleared or
    /// one-colour target fails both.
    static let fewestColours = 16
    static let largestColourShare = 0.6

    @Test(
        "T10.1: every level's checkpoint draws in Metal and software", arguments: CampaignCheckpoints.runnable)
    func checkpointDraws(_ checkpoint: CampaignCheckpoint) async throws {
        let assets = try Self.assets(for: checkpoint)
        var last: RenderFrame?
        _ = try ScriptedPlay.campaign(assets: assets, map: checkpoint.map, playerClass: checkpoint.playerClass) {
            last = $0
        }
        let frame = try #require(last, "\(checkpoint) made no frame")
        let problems = try await MainActor.run { try Self.draw(frame, assets: assets) }
        #expect(problems.isEmpty, "\(checkpoint): \(problems)")
    }

    /// Draws `frame` with each backend on a 640 by 480 target and lists what looks wrong.
    @MainActor
    static func draw(_ frame: RenderFrame, assets: GameAssets) throws -> [String] {
        let display = try GameDisplay(assets: assets)
        let target = try OffscreenPresentationTarget(device: display.metal.device, width: 640, height: 480)
        var problems: [String] = []
        for backend in GameDisplay.Backend.allCases {
            display.backend = backend
            guard try display.show(frame, on: target) == .rendered else {
                problems.append("\(backend) did not draw")
                continue
            }
            display.metal.waitUntilIdle()
            let pixels = target.pixels()
            var counts: [UInt32: Int] = [:]
            for pixel in pixels { counts[pixel, default: 0] += 1 }
            if counts.count < fewestColours { problems.append("\(backend) drew \(counts.count) colours") }
            let largest = Double(counts.values.max() ?? 0) / Double(max(pixels.count, 1))
            if largest > largestColourShare { problems.append("\(backend) drew one colour over \(largest)") }
        }
        return problems
    }

    /// data1 alone for a `v111` row; data1 under the mission pack's folder for a `v112` row.
    static func assets(for checkpoint: CampaignCheckpoint) throws -> GameAssets {
        let directory = try #require(RetailData.directory)
        guard checkpoint.isMissionPack else { return try GameAssets(directory: directory) }
        let missionPack = try #require(RetailData.missionPackDirectory)
        return try GameAssets(files: GameFileSystem(directory: directory, game: missionPack.lastPathComponent))
    }
}
