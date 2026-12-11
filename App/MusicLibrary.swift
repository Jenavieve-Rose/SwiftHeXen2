// SPDX-License-Identifier: GPL-2.0-or-later
// Finds what a song or CD track plays from. Raven's HeXen II midi.c (MIDI_Play) loads `midi/%s.mid` from the paks;
// cd_win.c played the CD itself, which the Mac port replaces with recordings the player's data holds as loose files.
import Foundation
import HexenAssets

/// Where a piece of music comes from.
enum MusicSource: Equatable {
    /// A recording the system decodes, such as `music/casa1.ogg` or `music/track12.wav`.
    case recording(URL)
    /// A Standard MIDI File from the paks, played by the system's General MIDI synthesizer (design doc D-8).
    case sequence(path: String, data: Data)

    /// The path the console names when the music starts.
    var displayPath: String {
        switch self {
        case .recording(let url): url.lastPathComponent
        case .sequence(let path, _): path
        }
    }
}

/// Resolves songs and CD tracks against the game's folders, the mission pack's before `data1`'s.
struct MusicLibrary {
    /// The recording formats looked for, in order of preference.
    static let recordingExtensions = ["ogg", "wav"]

    let files: GameFileSystem

    /// `svc_midi_name` or `midi_play` with `bgmtype midi`: `midi/<name>.mid` from the paks when it is a valid
    /// MIDI file (MIDI_Play). `nil` is silence.
    func sequence(named name: String) -> MusicSource? {
        guard !name.isEmpty else { return nil }
        let path = "midi/\(name).mid"
        guard let file = try? files.file(path), (try? MusicSequence(data: file.contents, file: path)) != nil else {
            return nil
        }
        return .sequence(path: path, data: file.contents)
    }

    /// The CD's recording of a song: `music/<name>.ogg` (or `.wav`), the mission pack's first. `nil` when the
    /// data holds none.
    func recording(ofSong name: String) -> MusicSource? {
        guard !name.isEmpty else { return nil }
        return recording(named: name).map(MusicSource.recording)
    }

    /// `svc_cdtrack` with `bgmtype cd`: `music/trackNN` as a recording. Track 1 was the CD's data track, so it
    /// and 0 are silence, as is a track the data does not hold.
    func track(_ number: Int) -> MusicSource? {
        guard (2...99).contains(number) else { return nil }
        return recording(named: String(format: "track%02d", number)).map(MusicSource.recording)
    }

    private func recording(named name: String) -> URL? {
        Self.recordingExtensions.lazy.compactMap { files.looseFileURL("music/\(name).\($0)") }.first
    }
}
