// SPDX-License-Identifier: GPL-2.0-or-later
// Decides what music should be playing, following Raven's HeXen II Cl_parse.c (svc_midi_name plays the song when
// `bgmtype` is "midi", svc_cdtrack plays the track when it is "cd", svc_setpause pauses the CD) and midi.c
// (`midi_play`, `midi_stop`, `midi_pause`, `midi_loop`, `midi_volume`). It has no audio of its own, so it is tested
// without a sound device; `MusicPlayer` carries out its answers.
import HexenCommands
import HexenFoundation

/// `bgmtype`: which kind of music the levels play. Compared without regard to case, as `strcmpi` does.
enum MusicType: Equatable {
    case midi, cd, none

    init(variable: String) {
        switch variable.lowercased() {
        case "midi": self = .midi
        case "cd": self = .cd
        default: self = .none
        }
    }
}

/// A song by name (MIDI or its recording) or a CD track by number.
enum MusicCue: Hashable {
    case song(String)
    /// A CD track. A Mac has no CD, so when the data holds no recording of the track the level's song plays
    /// instead, and the retail `bgmtype "cd"` is not silent. An empty name means no fallback.
    case track(Int, fallbackSong: String)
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
        if let menuTrack { return .track(menuTrack, fallbackSong: "") }
        if let requestedSong { return .song(requestedSong) }
        guard let level else { return nil }
        switch type {
        case .midi: return isSongStopped || level.songName.isEmpty ? nil : .song(level.songName)
        case .cd: return .track(level.track, fallbackSong: isSongStopped ? "" : level.songName)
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
