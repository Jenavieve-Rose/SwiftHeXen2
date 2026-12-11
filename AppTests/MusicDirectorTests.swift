// SPDX-License-Identifier: GPL-2.0-or-later
// Chunk 8.8: what plays when, from Cl_parse.c's svc_midi_name and svc_cdtrack and midi.c's commands. No audio.
import HexenCommands
import Testing

@testable import SwiftHeXen2

@Suite("Music direction")
struct MusicDirectorTests {
    private static let demo1 = MusicDirector.LevelMusic(songName: "casa1", track: 3)

    private static func command(_ text: String) -> ConsoleCommand {
        let words = text.split(separator: " ").map(String.init)
        return ConsoleCommand(name: words[0], arguments: Array(words.dropFirst()))
    }

    @Test("bgmtype chooses: midi the MIDI song, cd the CD's music, all the CD's music or MIDI, anything else nothing")
    func types() {
        var director = MusicDirector()
        #expect(director.cue(for: .midi) == nil, "No level, no music")
        director.enter(Self.demo1)
        #expect(director.cue(for: MusicType(variable: "MIDI")) == .song("casa1"))
        #expect(director.cue(for: MusicType(variable: "cd")) == .track(3, song: "casa1", fallsBackToMIDI: false))
        #expect(director.cue(for: MusicType(variable: "All")) == .track(3, song: "casa1", fallsBackToMIDI: true))
        #expect(director.cue(for: MusicType(variable: "none")) == nil)
        #expect(MusicType(variable: "anything") == .none)
        director.enter(nil)
        #expect(director.cue(for: .midi) == nil, "Disconnecting stops the music")
    }

    @Test("midi_play plays whatever bgmtype says until the next level; midi_stop silences the level's song")
    func playAndStop() {
        var director = MusicDirector()
        director.enter(Self.demo1)
        #expect(director.run(Self.command("midi_play roma2")) == "")
        #expect(director.cue(for: .none) == .song("roma2"))
        #expect(director.run(Self.command("midi_play")) == "", "Without a name it does nothing")
        _ = director.run(Self.command("midi_stop"))
        #expect(director.cue(for: .midi) == nil)
        #expect(director.cue(for: .cd) == .track(3, song: "", fallsBackToMIDI: false))
        director.enter(.init(songName: "casa2", track: 4))
        #expect(director.cue(for: .midi) == .song("casa2"), "A new level's song plays again")
    }

    @Test("A menu's CD track (the credits' 12) plays over the level's music until the level changes")
    func menuTrack() {
        var director = MusicDirector()
        director.enter(Self.demo1)
        director.playMenuTrack(12)
        #expect(director.cue(for: .midi) == .track(12, song: "", fallsBackToMIDI: false))
        #expect(director.cue(for: .none) == .track(12, song: "", fallsBackToMIDI: false))
        director.enter(nil)
        #expect(director.cue(for: .midi) == nil)
    }

    @Test("midi_loop and midi_volume print as midi.c does; midi_pause toggles")
    func settings() {
        var director = MusicDirector()
        #expect(director.isLooped)
        #expect(director.run(Self.command("midi_loop")) == "MIDI music will be looped\n")
        #expect(director.run(Self.command("midi_loop off")) == "MIDI music will not be looped\n")
        #expect(director.run(Self.command("midi_loop toggle")) == "MIDI music will be looped\n")
        #expect(director.run(Self.command("midi_loop 0")) == "MIDI music will not be looped\n")
        #expect(director.run(Self.command("midi_loop maybe")) == "MIDI music will not be looped\n")
        #expect(director.run(Self.command("midi_volume")) == "MIDI volume is 100\n")
        #expect(director.run(Self.command("midi_volume 50")) == "")
        #expect(director.run(Self.command("midi_volume")) == "MIDI volume is 50\n")
        #expect(abs(director.songVolume - 0.5) < 0.001)
        _ = director.run(Self.command("midi_volume 999999999999"))
        #expect(director.songVolume == 1)
        _ = director.run(Self.command("midi_pause"))
        #expect(director.isSongPaused)
        _ = director.run(Self.command("midi_pause"))
        #expect(!director.isSongPaused)
    }
}
