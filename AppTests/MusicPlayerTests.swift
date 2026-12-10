// SPDX-License-Identifier: GPL-2.0-or-later
// Chunk 8.8 and T8.6: every retail song loads as MIDI and as its recording; a song plays from its recording when
// the data has one and from MIDI when not; a missing song is silence. Ledger row L-23.
import AVFoundation
import Foundation
import HexenAssets
import HexenTestSupport
import Testing

@testable import SwiftHeXen2

@Suite("Music", .tags(.retailData), .enabled(if: RetailData.isAvailable), .serialized)
@MainActor
struct MusicPlayerTests {
    /// The original game's sixteen songs, as the worldspawn `MIDI` keys name them.
    static let songs =
        ["casa1", "casa2", "casa3", "casa4", "casb1", "casb2", "casb3", "egyp1", "egyp2", "egyp3"]
        + ["meso1", "meso2", "meso3", "roma1", "roma2", "roma3"]
    /// The mission pack's ten.
    static let missionPackSongs = (1...10).map { "tulku\($0)" }

    private static func files(game: String? = nil) throws -> GameFileSystem {
        try GameFileSystem(directory: try #require(RetailData.directory), game: game)
    }

    @Test("T8.6: all 16 retail MIDI files load into AVMIDIPlayer with the system sound bank")
    func retailMIDILoads() throws {
        let files = try Self.files()
        for song in Self.songs {
            let file = try files.file("midi/\(song).mid")
            let sequence = try MusicSequence(data: file.contents, file: file.path)
            #expect(sequence.trackCount > 0, "\(song)")
            let player = try AVMIDIPlayer(data: file.contents, soundBankURL: nil)
            #expect(player.duration > 0, "\(song)")
        }
    }

    @Test(
        "The mission pack's ten MIDI files load too", .tags(.missionPackData),
        .enabled(if: RetailData.hasMissionPack))
    func missionPackMIDILoads() throws {
        let files = try Self.files(game: "portals")
        for song in Self.missionPackSongs {
            let file = try files.file("midi/\(song).mid")
            #expect(try AVMIDIPlayer(data: file.contents, soundBankURL: nil).duration > 0, "\(song)")
        }
    }

    @Test("Every retail Ogg Vorbis recording opens and has a length")
    func recordingsOpen() throws {
        var recordings = try Self.songs.map { try #require(RetailData.directory).appending(path: "music/\($0).ogg") }
        if let portals = RetailData.missionPackDirectory {
            recordings += (Self.missionPackSongs + ["track12"]).map { portals.appending(path: "music/\($0).ogg") }
        }
        for url in recordings {
            let name = url.lastPathComponent
            try #require(FileManager.default.fileExists(atPath: url.path), "\(name)")
            let file = try AVAudioFile(forReading: url)
            #expect(file.length > 0 && file.processingFormat.channelCount == 2, "\(name)")
            #expect(try AVAudioPlayer(contentsOf: url).duration > 0, "\(name)")
        }
    }

    @Test("A level's song plays from its recording, and the player says so as MIDI_Play does")
    func songPrefersRecording() throws {
        let music = MusicPlayer(files: try Self.files())
        let printed = music.update(cue: .song("casa1"), playback: .init(volume: 0))
        guard case .recording(let url) = music.source else {
            Issue.record("Expected the recording, got \(String(describing: music.source))")
            return
        }
        #expect(url.lastPathComponent == "casa1.ogg")
        #expect(printed == "Playing midi file casa1.ogg\n")
        #expect(!music.isSounding, "A volume of 0 pauses, as CDAudio_Update does")
        music.stop()
        #expect(music.source == nil && music.cue == nil)
    }

    @Test("A song without a recording plays from MIDI; with neither it is silence and play goes on")
    func songFallsBackToMIDI() throws {
        let folder = try Self.dataWithOneRecording()
        defer { try? FileManager.default.removeItem(at: folder.deletingLastPathComponent()) }
        let library = MusicLibrary(files: try GameFileSystem(directory: folder))
        #expect(library.song(named: "casa1").map(Self.isRecording) == true)
        #expect(
            library.song(named: "casa2")
                == .sequence(path: "midi/casa2.mid", data: try Self.files().file("midi/casa2.mid").contents))
        #expect(library.song(named: "nosuchsong") == nil)
        #expect(library.song(named: "") == nil)

        let music = MusicPlayer(files: try GameFileSystem(directory: folder))
        #expect(
            music.update(cue: .song("nosuchsong"), playback: .init(volume: 0))
                == "Couldn't load midi file midi/nosuchsong.mid\n")
        #expect(music.source == nil && !music.isSounding)
    }

    @Test("The mission pack's recording of a song comes before data1's")
    func missionPackFirst() throws {
        let folder = try Self.dataWithOneRecording()
        defer { try? FileManager.default.removeItem(at: folder.deletingLastPathComponent()) }
        let pack = folder.deletingLastPathComponent().appending(path: "portals/music", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: pack, withIntermediateDirectories: true)
        try FileManager.default.copyItem(
            at: folder.appending(path: "music/casa1.ogg"), to: pack.appending(path: "casa1.ogg"))
        let library = MusicLibrary(files: try GameFileSystem(directory: folder, game: "portals"))
        guard case .recording(let url) = library.song(named: "casa1") else {
            Issue.record("Expected a recording")
            return
        }
        #expect(url.deletingLastPathComponent().deletingLastPathComponent().lastPathComponent == "portals")
    }

    @Test("CD tracks: no track, the data track and a missing track are silence; the level's song stands in")
    func tracks() throws {
        let library = MusicLibrary(files: try Self.files())
        for track in [0, 1, 99] { #expect(library.track(track) == nil) }
        let music = MusicPlayer(files: try Self.files())
        #expect(music.update(cue: .track(5, fallbackSong: ""), playback: .init(volume: 0)) == "")
        #expect(music.source == nil)
        music.update(cue: .track(5, fallbackSong: "egyp1"), playback: .init(volume: 0))
        #expect(music.source.map(Self.isRecording) == true)
    }

    @Test(
        "The mission pack's CD track 12 plays from its recording", .tags(.missionPackData),
        .enabled(if: RetailData.hasMissionPack))
    func missionPackTrack() throws {
        let library = MusicLibrary(files: try Self.files(game: "portals"))
        guard case .recording(let url) = library.track(12) else {
            Issue.record("Expected music/track12.ogg")
            return
        }
        #expect(url.lastPathComponent == "track12.ogg")
    }

    private static func isRecording(_ source: MusicSource) -> Bool {
        if case .recording = source { true } else { false }
    }

    /// A `data1` holding the retail packs (linked) and only `music/casa1.ogg` (copied).
    private static func dataWithOneRecording() throws -> URL {
        let retail = try #require(RetailData.directory)
        let data = FileManager.default.temporaryDirectory.appending(
            path: "SwiftHeXen2Music-\(UUID().uuidString)/data1", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: data.appending(path: "music"), withIntermediateDirectories: true)
        for pack in ["pak0.pak", "pak1.pak"] {
            try FileManager.default.createSymbolicLink(
                at: data.appending(path: pack), withDestinationURL: retail.appending(path: pack))
        }
        try FileManager.default.copyItem(
            at: retail.appending(path: "music/casa1.ogg"), to: data.appending(path: "music/casa1.ogg"))
        return data
    }
}
