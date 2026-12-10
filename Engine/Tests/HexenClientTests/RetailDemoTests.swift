// SPDX-License-Identifier: GPL-2.0-or-later
import CryptoKit
import Foundation
import HexenAssets
import HexenClient
import HexenHost
import HexenTestSupport
import Testing

/// The three reference demos the C engine records from scripted input (design doc D-13, T4.8).
///
/// `Reference/verify_replay.py` (run by `Scripts/parity.sh`) records them into `Reference/build/demos` and pins
/// their record counts and digests in `Reference/demos/pins.tsv`; the demos are never committed, since they are
/// made from the retail data. These tests play them through the Swift client.
enum ReferenceDemos {
    static let reference = URL(filePath: #filePath).deletingLastPathComponent()
        .appending(path: "../../../Reference").standardizedFileURL
    static let folder = reference.appending(path: "build/demos")

    /// `demo` → (records, SHA-256) from the pins file.
    static let pins: [String: (records: Int, digest: String)] = {
        guard let text = try? String(contentsOf: reference.appending(path: "demos/pins.tsv"), encoding: .utf8) else {
            return [:]
        }
        var pins: [String: (Int, String)] = [:]
        for line in text.split(separator: "\n").dropFirst() {
            let fields = line.split(separator: "\t").map(String.init)
            guard fields.count == 4, let records = Int(fields[1]) else { continue }
            pins[fields[0]] = (records, fields[3])
        }
        return pins
    }()

    static var isAvailable: Bool {
        RetailData.isAvailable
            && pins.keys.allSatisfy { FileManager.default.fileExists(atPath: folder.appending(path: "\($0).dem").path) }
            && !pins.isEmpty
    }
}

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
        Expectation(demo: "paladin-demo1", map: "maps/demo1.bsp", hostFrames: 1285, timedemoFrames: 500),
        Expectation(demo: "crusader-village1", map: "maps/village1.bsp", hostFrames: 1285, timedemoFrames: 571),
        Expectation(demo: "paladin-rider1a", map: "maps/rider1a.bsp", hostFrames: 1285, timedemoFrames: 579),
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
