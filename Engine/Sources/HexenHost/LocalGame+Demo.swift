// SPDX-License-Identifier: GPL-2.0-or-later
// Demo playback in the game follows Raven's CL_DEMO.C (CL_PlayDemo_f, CL_StopPlayback, CL_GetMessage),
// CL_MAIN.C (CL_Disconnect) and Host_cmd.c (Host_Stopdemo_f). The single-player menu's VIEW INTRO plays the
// mission pack's introduction, `t9.dem`, this way (Menu.c, M_SinglePlayer_Key).
import Foundation
import HexenAssets
import HexenClient
import HexenCommands

extension LocalGame {
    /// The demo whose name makes it the mission pack's introduction (`intro_playing`).
    static let introDemoName = "t9"

    /// `CL_PlayDemo_f`: ends any game and starts reading `<name>.dem` from the game files.
    /// `CL_PlayDemo_f`, and `CL_TimeDemo_f` when `isTimedemo`: one record per frame, as fast as frames come,
    /// and the frame rate printed at the end.
    mutating func playDemo(_ command: ConsoleCommand, isTimedemo: Bool = false) -> String {
        guard command.arguments.count == 1 else {
            return isTimedemo ? "timedemo <demoname> : gets demo speeds\n" : "play <demoname> : plays a demo\n"
        }
        disconnect()  // `CL_Disconnect`.
        let name = command.arguments[0]
        let path = Self.withDefaultExtension(name, ".dem")
        let output = "Playing demo from \(path).\n"
        guard let file = try? assets.files.file(path),
            let recording = try? DemoRecording(data: file.contents, name: path)
        else { return output + "ERROR: couldn't open.\n" }
        // The game's own client plays the demo, keeping what lives outside `cl` (the console, the status bar's
        // settings); readDemo lends it to the player each frame.
        client.connect(to: .demo)
        // C sets `intro_playing` before it opens the file, so a missing t9.dem would leave it set and hide the
        // status bar from then on; here it is set only once the demo plays.
        client.isIntroPlaying = name.lowercased() == Self.introDemoName
        demo = DemoPlayer(assets: assets, recording: recording, isTimedemo: isTimedemo)
        timedemo = isTimedemo ? TimedemoCount() : nil
        latestRenderFrame = nil
        return output
    }

    /// `Host_Stopdemo_f`: `CL_StopPlayback`, then `CL_Disconnect`.
    mutating func stopDemo() {
        guard demo != nil else { return }
        disconnect()
    }

    /// `CL_StopPlayback`: the file closes and the client is disconnected; when the introduction ends, the
    /// main menu comes up (`M_ToggleMenu_f`).
    mutating func stopPlayback() {
        guard demo != nil else { return }
        demo = nil
        if let timedemo { consoleOutput += timedemo.summary }  // CL_FinishTimeDemo.
        timedemo = nil
        if client.isIntroPlaying { togglesMenu = true }
        client.isIntroPlaying = false
        client.connect()
        latestRenderFrame = nil
    }

    /// `CL_ReadFromServer` while a demo plays: `CL_GetMessage` reads the records the client's clock has
    /// reached, and the frame is drawn from them. The demo's client is this game's client, so the console,
    /// the music and the sound see it as they see a level.
    mutating func readDemo(controls: inout HostControls) {
        guard var player = demo else { return }
        client.viewModelSettings = Self.viewModelSettings(controls.variables)
        let current = client
        player.changeClient { $0 = current }
        do {
            let frame = try player.advance(delta: controls.frameDuration)
            client = player.client
            demo = player
            if let frame {
                latestRenderFrame = frame
                if client.isSignedOn { timedemo?.count(at: controls.realTime) }
            } else {
                stopPlayback()  // The file ran out, or the recording's own `svc_disconnect`.
            }
        } catch {
            client = player.client
            demo = player
            fail("CL_ParseServerMessage: \(error)")  // `Host_Error`, whose `CL_Disconnect` stops playback.
        }
    }

    /// `COM_DefaultExtension`: adds `fileExtension` when the last path component has none.
    static func withDefaultExtension(_ name: String, _ fileExtension: String) -> String {
        let last = name.split(separator: "/", omittingEmptySubsequences: false).last ?? ""
        return last.contains(".") ? name : name + fileExtension
    }

    /// The menu toggle the introduction's end asked for, once.
    mutating func takeMenuToggleRequest() -> Bool {
        defer { togglesMenu = false }
        return togglesMenu
    }
}
