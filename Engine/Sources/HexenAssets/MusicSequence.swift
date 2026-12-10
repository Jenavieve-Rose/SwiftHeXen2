// SPDX-License-Identifier: GPL-2.0-or-later
// The Standard MIDI File header, which Raven's HeXen II midi.c and mstrconv.c read before streaming a track.
import Foundation
import HexenFoundation

/// A `midi/*.mid` file's header and track layout. The notes are left to `AVMIDIPlayer` (Phase 8); this
/// checks that the file is a Standard MIDI File whose tracks all lie inside it.
public struct MusicSequence: Sendable, Equatable {
    /// How the tracks relate, from the `MThd` chunk.
    public enum Format: UInt16, Sendable {
        case singleTrack = 0
        case simultaneousTracks = 1
        case independentTracks = 2
    }

    public let format: Format
    public let trackCount: Int
    /// The `MThd` division word: ticks per quarter note, or a time code when the top bit is set.
    public let division: UInt16
    /// The byte length of each `MTrk` chunk's events.
    public let trackLengths: [Int]

    public init(data: Data, file: String) throws {
        var reader = BinaryReader(data, file: file, section: "MThd")
        try reader.expectSignature("MThd")
        let headerLength = Int(try reader.read(UInt32.self).byteSwapped)
        let formatCode = try reader.read(UInt16.self).byteSwapped
        trackCount = Int(try reader.read(UInt16.self).byteSwapped)
        division = try reader.read(UInt16.self).byteSwapped
        guard let format = Format(rawValue: formatCode) else { throw reader.error("unknown MIDI format \(formatCode)") }
        try reader.require(headerLength >= 6 && trackCount > 0, "invalid MIDI header")
        try reader.require(format != .singleTrack || trackCount == 1, "a format 0 file has one track")
        self.format = format
        try reader.seek(to: 8 + headerLength)
        trackLengths = try Self.readTrackLengths(count: trackCount, from: &reader)
    }

    /// Walks the `MTrk` chunks, skipping any other chunk type as the specification allows.
    private static func readTrackLengths(count: Int, from reader: inout BinaryReader) throws -> [Int] {
        var lengths: [Int] = []
        while lengths.count < count {
            let chunk = reader
            let type = String(decoding: try reader.readBytes(4), as: UTF8.self)
            let length = Int(try reader.read(UInt32.self).byteSwapped)
            try chunk.require(length <= reader.remainingCount, "\(type) chunk runs past the end")
            try reader.skip(length)
            if type == "MTrk" { lengths.append(length) }
        }
        return lengths
    }
}
