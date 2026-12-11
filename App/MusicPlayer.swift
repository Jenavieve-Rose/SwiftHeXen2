// SPDX-License-Identifier: GPL-2.0-or-later
// Plays what `MusicDirector` asks for, standing in for Raven's HeXen II midi.c (a Windows MIDI stream) and cd_win.c
// (CDAudio_Play, CDAudio_Pause, CDAudio_Update with bgmvolume). Songs play through `AVMIDIPlayer` and the system's
// sound bank (design doc D-8), or from a recording of the song when the data holds one; tracks from recordings.
import AVFoundation
import HexenAssets

/// The music device. A missing or unreadable piece is silence, never an error.
@MainActor
final class MusicPlayer {
    /// How the music should sound this frame.
    struct Playback: Equatable {
        /// `bgmvolume`, times `midi_volume` for songs: 0 to 1. At 0 the music pauses, as CDAudio_Update does.
        var volume: Float = 1
        var isPaused = false
        var isLooped = true
    }

    private let library: MusicLibrary
    /// What is cued, and what it plays from (`nil` when nothing could be found).
    private(set) var cue: MusicCue?
    private(set) var source: MusicSource?
    private var recording: AVAudioPlayer?
    private var sequence: AVMIDIPlayer?
    private var playback = Playback()
    /// The window is in the background or the Mac is asleep (SND_WIN.C's Snd_ReleaseBuffer, CDAudio_Pause).
    private var isSuspended = false
    /// Whether the player was told to play and has not been paused since.
    private(set) var isSounding = false
    /// A piece that is not looped played to its end; it stays silent until the cue changes.
    private var hasFinished = false

    init(files: GameFileSystem) {
        library = MusicLibrary(files: files)
    }

    /// Cues `newCue` and applies `newPlayback`. Returns what the console prints when a song starts, as MIDI_Play does.
    @discardableResult
    func update(cue newCue: MusicCue?, playback newPlayback: Playback) -> String {
        let output = newCue == cue ? "" : start(newCue)
        playback = newPlayback
        apply()
        return output
    }

    /// Focus or sleep: the music stops sounding until `resume`.
    func suspend() {
        isSuspended = true
        apply()
    }

    func resume() {
        isSuspended = false
        apply()
    }

    func stop() {
        _ = start(nil)
    }

    private func start(_ newCue: MusicCue?) -> String {
        recording?.stop()
        sequence?.stop()
        recording = nil
        sequence = nil
        isSounding = false
        hasFinished = false
        cue = newCue
        source = newCue.flatMap(resolve)
        switch source {
        case .recording(let url): recording = try? AVAudioPlayer(contentsOf: url)
        case .sequence(_, let data): sequence = try? AVMIDIPlayer(data: data, soundBankURL: nil)
        case nil: break
        }
        recording?.prepareToPlay()
        sequence?.prepareToPlay()
        if recording == nil, sequence == nil { source = nil }
        guard case .song(let name) = newCue else { return "" }
        return source.map { "Playing midi file \($0.displayPath)\n" } ?? "Couldn't load midi file midi/\(name).mid\n"
    }

    private func resolve(_ cue: MusicCue) -> MusicSource? {
        switch cue {
        case .song(let name): library.sequence(named: name)
        case .track(let number, let song, let fallsBackToMIDI):
            library.track(number) ?? library.recording(ofSong: song)
                ?? (fallsBackToMIDI ? library.sequence(named: song) : nil)
        }
    }

    /// Starts, pauses or rewinds the player to match the playback settings.
    /// `AVMIDIPlayer` has no volume of its own, so a song from MIDI plays at full volume until the volume reaches 0.
    private func apply() {
        recording?.volume = min(max(playback.volume, 0), 1)
        recording?.numberOfLoops = playback.isLooped ? -1 : 0
        let isPlaying = recording?.isPlaying ?? sequence?.isPlaying ?? false
        if isSounding, !isPlaying {
            // It reached its end by itself: `AVMIDIPlayer` has no loop count, so a looped song starts over.
            isSounding = false
            if playback.isLooped { sequence?.currentPosition = 0 } else { hasFinished = true }
        }
        let wantsSound = !isSuspended && !playback.isPaused && playback.volume > 0 && !hasFinished
        if wantsSound, !isSounding, recording != nil || sequence != nil {
            recording?.play()
            sequence?.play(nil)
            isSounding = true
        } else if !wantsSound, isSounding {
            recording?.pause()
            // `AVMIDIPlayer` has no pause; stopping keeps the place, which is set back to be sure.
            if let sequence {
                let position = sequence.currentPosition
                sequence.stop()
                sequence.currentPosition = position
            }
            isSounding = false
        }
    }
}
