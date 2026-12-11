// SPDX-License-Identifier: GPL-2.0-or-later
// The mission pack in play (design doc 10.3 and ledger row L-30): the v1.12 engine running the pack's progs.dat
// over data1, with the Demoness, version 50 models and the objectives of TRIGGERS.hc's trigger_objective.
import Foundation
import HexenAssets
import HexenClient
import HexenServer
import HexenTestSupport
import HexenVM
import Testing

@testable import HexenHost

@Suite("Mission-pack play", .tags(.retailData, .missionPackData, .parity), .enabled(if: RetailData.hasMissionPack))
struct MissionPackPlayTests {
    static func assets() throws -> GameAssets {
        try GameAssets(files: GameFileSystem(directory: try #require(RetailData.directory), game: "portals"))
    }

    /// The Demoness on keep1, signed on and played for `frames` host frames of 0.05 s.
    static func demonessOnKeep(frames: Int) throws -> GameSession {
        var session = try ScriptedPlay.retailSession(assets: assets())
        session.enqueue("playerclass 5; map keep1\n")
        for _ in 0..<600 where !session.client.isSignedOn { session.advance(by: ScriptedPlay.frameDuration) }
        try #require(session.client.isSignedOn)
        for _ in 0..<frames { session.advance(by: ScriptedPlay.frameDuration) }
        return session
    }

    @Test("The Demoness plays Keep's first level as the C engine does, frame by frame (Reference/verify_play.py)")
    func matchesReference() throws {
        let script = "keep1-demoness"
        let steps = try String(contentsOf: ScriptedPlayTests.play.appending(path: "\(script).txt"), encoding: .utf8)
        let record = try ScriptedPlay.play(
            steps: steps,
            routes: { try String(contentsOf: ScriptedPlayTests.play.appending(path: $0), encoding: .utf8) },
            assets: Self.assets())
        ScriptedPlayTests.expectMatching(record.table, try ScriptedPlayTests.fixture("\(script).play.tsv"))
        #expect(record.contacts == (try ScriptedPlayTests.fixture("\(script).contacts.tsv")))
        #expect(record.table.split(separator: "\n").dropFirst().allSatisfy { $0.split(separator: "\t")[17] == "5" })
    }

    @Test("Dropping onto keep1's first trigger sets objective 8, which the information plaque lists")
    func objectives() throws {
        let session = try Self.demonessOnKeep(frames: 30)
        let mask = session.client.status.objectiveMasks[0]
        #expect(mask == 1 << 8)
        let objectives = try ObjectiveList(data: session.game.assets.files.file(ObjectiveList.path).contents)
        #expect(objectives.objective(8) == "Find the spring that leads to the village well")
    }

    @Test("Version 50 models are in play: the Demoness and keep1's monsters load and are drawn")
    func versionFiftyModels() throws {
        let session = try Self.demonessOnKeep(frames: 10)
        let world = try #require(session.client.world)
        var expanded: Set<String> = []
        for (index, model) in world.models.enumerated() {
            if case .alias(let alias) = model, alias.format == .expanded { expanded.insert(world.modelNames[index]) }
        }
        #expect(expanded.contains("models/succubus.mdl"))
        #expect(expanded.count > 10)
        let frame = try #require(session.latestRenderFrame)
        let drawn = Set(frame.entities.map(\.model)).compactMap { world.modelNames.indices.contains($0) ? $0 : nil }
        #expect(drawn.contains { expanded.contains(world.modelNames[$0]) })
        #expect(try #require(session.server).entityValue("playerclass", of: EntityID(1)).x == 5)
    }
}
