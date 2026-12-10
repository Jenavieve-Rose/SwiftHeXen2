// SPDX-License-Identifier: GPL-2.0-or-later
import CryptoKit
import Foundation
import HexenAssets
import HexenClient
import HexenHost
import HexenTestSupport
import Testing

@Suite("Retail demos", .tags(.retailData), .enabled(if: ReferenceDemos.isAvailable))
struct RetailDemoTests {
    struct Expectation: Sendable, CustomTestStringConvertible {
        let demo: String
        let map: String
        let hostFrames: Int
        let timedemoFrames: Int

        var testDescription: String { demo }
    }

    /// Host frames at 60 a second match the C engine's replay of the same files (`Reference/verify_replay.py`
    /// compares every record's host frame). A timedemo reads one record a frame.
    static let expectations = [
        Expectation(demo: "paladin-demo1", map: "maps/demo1.bsp", hostFrames: 1285, timedemoFrames: 494),
        Expectation(demo: "crusader-village1", map: "maps/village1.bsp", hostFrames: 1807, timedemoFrames: 740),
        Expectation(demo: "paladin-rider1a", map: "maps/rider1a.bsp", hostFrames: 1285, timedemoFrames: 599),
    ]

    private let assets: GameAssets

    init() throws {
        assets = try GameAssets(directory: try #require(RetailData.directory))
    }

    @Test("T4.8: each demo is the pinned recording, and plays to its disconnect in both paces", arguments: expectations)
    func playsThrough(expected: Expectation) throws {
        let data = try Data(contentsOf: ReferenceDemos.folder.appending(path: "\(expected.demo).dem"))
        let pin = try #require(ReferenceDemos.pins[expected.demo])
        #expect(SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() == pin.digest)
        for isTimedemo in [false, true] {
            let recording = try DemoRecording(data: data, name: expected.demo + ".dem")
            var player = DemoPlayer(assets: assets, recording: recording, isTimedemo: isTimedemo)
            var clock = HostClock()
            var maps: Set<String> = []
            while player.ending == nil {
                _ = clock.advance(by: 1 / 60, isTimedemo: isTimedemo)
                guard let frame = try player.advance(delta: clock.frameDuration) else { continue }
                maps.insert(frame.world.modelNames[1])
            }
            #expect(player.ending == .disconnected)
            #expect(player.recording.recordsRead == pin.records)
            #expect(maps == [expected.map])
            #expect(player.client.frameNumber == (isTimedemo ? expected.timedemoFrames : expected.hostFrames))
        }
    }
}
