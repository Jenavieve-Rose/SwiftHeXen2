// SPDX-License-Identifier: GPL-2.0-or-later
// The client's music each frame, as Raven's HeXen II Cl_parse.c starts it (svc_midi_name, svc_cdtrack,
// svc_setpause) and cd_win.c's CDAudio_Update follows `bgmvolume`.
import HexenAssets
import HexenClient
import HexenCommands
import HexenFoundation

/// Joins the level's music, `bgmtype`, `bgmvolume` and the `midi_*` commands to the music device.
@MainActor
final class GameMusic {
    private(set) var director = MusicDirector()
    let player: MusicPlayer

    init(files: GameFileSystem) {
        player = MusicPlayer(files: files)
    }

    /// A `midi_*` command from the console; returns what it prints.
    func run(_ command: ConsoleCommand) -> String {
        director.run(command)
    }

    /// Follows the client for one frame; returns what the console prints as a song starts.
    func update(client: GameClient, variables: ConsoleVariables) -> String {
        director.enter(
            client.isSignedOn
                ? MusicDirector.LevelMusic(songName: client.midiName, track: client.musicTrack.track) : nil)
        let type = MusicType(variable: variables.value(named: "bgmtype") ?? "cd")
        let cue = director.cue(for: type)
        let volume = variables.value(named: "bgmvolume").map(HexenNumber.value(of:)) ?? 1
        var playback = MusicPlayer.Playback(volume: volume)
        switch cue {
        case .song:
            // midi.c's own volume and pause; svc_setpause pauses only the CD, so a song plays on.
            playback.volume *= director.songVolume
            playback.isPaused = director.isSongPaused
            playback.isLooped = director.isLooped
        case .track:
            // CDAudio_Play (cl.cdtrack, true) loops, a menu's track plays once; svc_setpause pauses it.
            playback.isPaused = client.isPaused
            playback.isLooped = director.menuTrack == nil
        case nil:
            break
        }
        return player.update(cue: cue, playback: playback)
    }

    /// A CD track the menus asked for (the quit credits' track 12).
    func playMenuTrack(_ track: Int) {
        director.playMenuTrack(track)
    }

    func suspend() { player.suspend() }
    func resume() { player.resume() }
    func stop() { player.stop() }
}
