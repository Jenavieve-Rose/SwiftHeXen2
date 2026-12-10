// SPDX-License-Identifier: GPL-2.0-or-later
// Writes the same observations as the C reference's `replay` capture mode (Reference/capture_demo.c), so
// Reference/verify_replay.py can compare the two engines.
import Foundation
import HexenAssets
import HexenClient
import HexenHost

/// Plays a demo headlessly at 60 host frames a second, logging every record and message and writing the
/// client's reference checkpoint after chosen frames.
struct ReplayCapture {
    struct Options {
        var demo: String
        var isTimedemo: Bool
        var checkpoints: Set<Int>
        var output: URL
    }

    struct MissingCheckpoints: Error, CustomStringConvertible {
        let frames: [Int]
        var description: String { "playback ended before frames \(frames)" }
    }

    let options: Options

    /// Plays the demo to its end and returns a one-line summary.
    func run(assets: GameAssets) throws -> String {
        try FileManager.default.createDirectory(at: options.output, withIntermediateDirectories: true)
        var player = try DemoPlayer(assets: assets, demoNamed: options.demo, isTimedemo: options.isTimedemo)
        let trace = TraceLog()
        let observer = DemoPlayer.Observer(
            record: { record, frame in trace.append("P \(record.number) \(frame) \(record.datagram.count)\n") },
            message: { start, end, command in trace.append("\(start) \(end) \(command)\n") })
        var clock = HostClock()
        var saved: Set<Int> = []
        while player.ending == nil {
            _ = clock.advance(by: 1 / 60, isTimedemo: options.isTimedemo)
            _ = try player.advance(delta: clock.frameDuration, observer: observer)
            let frame = player.client.frameNumber
            guard player.ending == nil, options.checkpoints.contains(frame) else { continue }
            try Data(player.client.referenceCheckpoint().utf8).write(
                to: options.output.appending(path: String(format: "checkpoint-%06d.tsv", frame)))
            saved.insert(frame)
        }
        try Data(trace.text.utf8).write(to: options.output.appending(path: "opcodes.txt"))
        guard saved == options.checkpoints else {
            throw MissingCheckpoints(frames: options.checkpoints.subtracting(saved).sorted())
        }
        return "\(options.demo): \(player.recording.recordsRead) records, \(player.client.frameNumber) host frames, "
            + "ended by \(player.ending.map { "\($0)" } ?? "nothing")\n"
    }
}

/// Collects trace lines from the player's observer callbacks.
private final class TraceLog {
    private(set) var text = ""
    func append(_ line: String) { text += line }
}
