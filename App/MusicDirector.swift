// SPDX-License-Identifier: GPL-2.0-or-later
// Decides what music should be playing, following Raven's HeXen II Cl_parse.c (svc_midi_name plays the song when
// `bgmtype` is "midi", svc_cdtrack plays the track when it is "cd", svc_setpause pauses the CD) and midi.c
// (`midi_play`, `midi_stop`, `midi_pause`, `midi_loop`, `midi_volume`). It has no audio of its own, so it is tested
// without a sound device; `MusicPlayer` carries out its answers.
import HexenCommands
import HexenFoundation

/// `bgmtype`: which kind of music the levels play. Compared without regard to case, as `strcmpi` does.
enum MusicType: Equatable {
    /// `midi`: the level's song as MIDI from the packs, through Apple's MIDI synthesizer.
    case midi
    /// `cd`: the CD's music, as recordings in the game folder's `music/`; silence where there is none.
    case cd
    /// `all` (SwiftHeXen2's "All Codecs"): the CD's music where there is a recording, the MIDI song where not.
    case allCodecs
    case none

    init(variable: String) {
        switch variable.lowercased() {
        case "midi": self = .midi
        case "cd": self = .cd
        case "all": self = .allCodecs
        default: self = .none
        }
    }
}

/// A song played as MIDI, or a CD track by number.
enum MusicCue: Hashable {
    /// A song by name, played as MIDI from the packs (`bgmtype midi`, `midi_play`).
    case song(String)
    /// A CD track. A Mac has no CD, so the track plays from `music/trackNN`, else from the recording of the
    /// level's song (`music/<song>`), the same music as the CD's. With `fallsBackToMIDI` a level with neither
    /// plays its song as MIDI; without, it is silent. An empty song means no fallback at all.
    case track(Int, song: String, fallsBackToMIDI: Bool)
}

/// The music state the console commands and the level's messages set.
struct MusicDirector {
    /// The music a level asked for: `cl.midi_name` and `cl.cdtrack`.
    struct LevelMusic: Equatable {
        var songName: String
        var track: Int
    }

    /// The commands midi.c registers.
    static let commandNames = ["midi_play", "midi_stop", "midi_pause", "midi_loop", "midi_volume"]
    /// `dwVolumePercent`'s full scale: midi.c keeps the volume as a 16-bit device level.
    private static let fullVolume = 65535

    /// `bLooped`: songs start again at their end. On by default (MIDI_Init).
    private(set) var isLooped = true
    /// `bPaused`, toggled by `midi_pause`.
    private(set) var isSongPaused = false
    /// `dwVolumePercent`, despite its name a device level from 0 to 65535.
    private var deviceVolume = fullVolume
    private var level: LevelMusic?
    /// A song `midi_play` started, which plays whatever `bgmtype` says until the next level.
    private var requestedSong: String?
    /// `midi_stop` silenced the level's song until the next level.
    private var isSongStopped = false
    /// A CD track a menu asked for, played once (Menu.c's credits: `CDAudio_Play (12, false)`).
    private(set) var menuTrack: Int?

    /// The song's share of `bgmvolume`, from `midi_volume`: 0 to 1.
    var songVolume: Float { Float(min(max(deviceVolume, 0), Self.fullVolume)) / Float(Self.fullVolume) }

    /// The level the client is in, or `nil` when it is not connected. New music from the server, as the
    /// signon messages bring, starts afresh (MIDI_Play calls MIDI_Stop first).
    mutating func enter(_ newLevel: LevelMusic?) {
        guard newLevel != level else { return }
        level = newLevel
        requestedSong = nil
        isSongStopped = false
        isSongPaused = false
        menuTrack = nil
    }

    /// A menu's CD track, which plays once over whatever `bgmtype` says until the level changes.
    mutating func playMenuTrack(_ track: Int) {
        menuTrack = track
    }

    /// What should be playing under `type`; `nil` is silence.
    func cue(for type: MusicType) -> MusicCue? {
        if let menuTrack { return .track(menuTrack, song: "", fallsBackToMIDI: false) }
        if let requestedSong { return .song(requestedSong) }
        guard let level else { return nil }
        switch type {
        case .midi: return isSongStopped || level.songName.isEmpty ? nil : .song(level.songName)
        case .cd, .allCodecs:
            return .track(
                level.track, song: isSongStopped ? "" : level.songName, fallsBackToMIDI: type == .allCodecs)
        case .none: return nil
        }
    }

    /// Runs one of `commandNames` and returns what it prints.
    mutating func run(_ command: ConsoleCommand) -> String {
        let argument = command.arguments.count == 1 ? command.arguments[0] : nil
        switch command.name.lowercased() {
        case "midi_play":
            guard let argument else { return "" }
            requestedSong = argument
            isSongStopped = false
            isSongPaused = false
        case "midi_stop":
            requestedSong = nil
            isSongStopped = true
            isSongPaused = false
        case "midi_pause": isSongPaused.toggle()
        case "midi_loop": return setLooping(argument)
        case "midi_volume": return setVolume(argument)
        default: break
        }
        return ""
    }

    /// `MIDI_Loop_f`: on or 1, off or 0, or toggle; anything else only prints the state.
    private mutating func setLooping(_ argument: String?) -> String {
        switch argument?.lowercased() {
        case "on", "1": isLooped = true
        case "off", "0": isLooped = false
        case "toggle": isLooped.toggle()
        default: break
        }
        return isLooped ? "MIDI music will be looped\n" : "MIDI music will not be looped\n"
    }

    /// `MIDI_Volume_f`: a percentage, kept as a device level and printed back through the same integer steps.
    private mutating func setVolume(_ argument: String?) -> String {
        guard let argument else { return "MIDI volume is \(deviceVolume / (Self.fullVolume / 100))\n" }
        // Clamped so a wild number cannot overflow; anything outside 0...100 plays at the nearer end anyway.
        let percent = min(max(HexenNumber.leadingInteger(of: argument), -1000), 1000)
        deviceVolume = percent * Self.fullVolume / 100
        return ""
    }
}
