// SPDX-License-Identifier: GPL-2.0-or-later
// The frame follows id Software's WinQuake host.c (_Host_Frame: input, commands, server, client, then
// SCR_UpdateScreen, S_Update and CDAudio_Update) and sys_win.c's main loop, driven by the display instead of a
// busy loop. Host_Shutdown writes config.cfg as the game quits.
import AppKit
import HexenAssets
import HexenClient
import HexenCommands
import HexenFoundation
import HexenHost
import HexenMetalRenderer
import HexenSoftwareRenderer

/// One running game: the session, the display, the sound device and the music, advanced once per screen refresh.
@MainActor
final class GameController {
    let choice: LaunchChoice
    var session: GameSession
    let display: GameDisplay
    private let profile: GameProfile
    private var audio: GameAudio
    private let output = AudioOutput()
    let music: GameMusic
    /// `host_basepal`, which screenshots carry (SCR_ScreenShot_f).
    private let basePalette: [UInt8]
    private let gamepad = ControllerInput()
    /// Whether the controller's starting bindings have been given to its free keys this run.
    private var hasBoundController = false
    private var lastTimestamp: CFTimeInterval?
    /// Counts the frames drawn, for `scr_showfps`.
    private var frameRate = FrameRateCounter()
    /// The software video mode last applied, so a new `vid_mode` is seen once.
    var appliedVideoMode: Int?
    /// The `vid_fullscreen` value last written from the window, so a change from the menu stands out.
    var writtenFullScreen: String?
    var writtenDrawable: (Int, Int) = (0, 0)
    /// What the window should do next: set by the video menu, carried out by the view.
    var windowRequest: WindowRequest?
    /// The screen's shown size in device pixels: a windowed game is sized in whole multiples of it, so the
    /// picture fills the window. Nil when the screen follows the window's own shape.
    var windowUnit: (width: Int, height: Int)?
    /// Called when the player quits from the game's menu or console.
    var onQuit: () -> Void = {}

    /// `supportDirectory` holds each game's `config.cfg` and saves; by default `~/Library/Application Support/SwiftHeXen2`.
    init(choice: LaunchChoice, supportDirectory: URL? = nil) throws {
        self.choice = choice
        let files = try GameFileSystem(directory: choice.folder, game: choice.game)
        let assets = try GameAssets(files: files)
        let support =
            try supportDirectory
            ?? FileManager.default.url(
                for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
            ).appending(path: "SwiftHeXen2", directoryHint: .isDirectory)
        profile = GameProfile(
            gameDirectory: files.directory, supportDirectory: support, gameFiles: PackedScripts(files: files))
        session = try GameSession(assets: assets)
        session.saveDirectory = SaveDirectory(profile: profile)
        display = try GameDisplay(assets: assets, backend: GameDisplay.Backend(rawValue: choice.renderer) ?? .software)
        // The software renderer draws the chosen video mode; the Metal renderer's resolution is `r_resolution`.
        display.metal.resolution = .native
        session.videoMenu = display.backend == .software ? .software : .metal
        audio = GameAudio(assets: assets)
        music = GameMusic(files: files)
        basePalette = (0..<256).flatMap { index in
            let color = assets.palette.colors[index]
            return [color.x, color.y, color.z]
        }
        session.registerDriverCommands(MusicDirector.commandNames + ["screenshot", "commands"])
        let launchArguments = choice.game == GameFileSystem.baseGame ? [] : ["-game", choice.game]
        session.start(scripts: profile, launchArguments: launchArguments)
        // WinQuake plays the start-up demos here; SwiftHeXen2 opens the main menu instead.
        session.openMainMenu()
    }

    /// Where typed keys go, so the view knows whether to capture the mouse.
    var keyDestination: KeyDestination { session.keyDestination }

    /// While a `timedemo` plays, the view runs frames back to back instead of once per refresh.
    var isTimedemoPlaying: Bool { session.isTimedemoPlaying }

    func enqueue(_ event: InputEvent) {
        session.enqueue(event)
    }

    // MARK: Frames

    /// One display refresh: a host frame when the clock allows it, then the picture and the sound.
    func tick(timestamp: CFTimeInterval, target: LayerPresentationTarget, isFullScreen: Bool) {
        let elapsed = lastTimestamp.map { max(0, min(timestamp - $0, 0.25)) } ?? 0
        lastTimestamp = timestamp
        for event in gamepad.poll(destination: session.keyDestination, frameTime: elapsed) { session.enqueue(event) }
        let frame = session.advance(by: Float(elapsed))
        if frame != nil { bindControllerIfConnected() }
        for name in session.takeConfigurationSaveRequests() { saveConfiguration(named: name) }
        runDriverCommands()
        if session.isQuitRequested {
            quit()
            return
        }
        applySettings(to: target)
        applyVideo(to: target, isFullScreen: isFullScreen)
        session.framesPerSecond = number("scr_showfps", 0) != 0 ? frameRate.countFrame(at: timestamp) : nil
        draw(on: target)
        updateSound(frameTime: frame?.duration ?? elapsed)
    }

    private func draw(on target: LayerPresentationTarget) {
        do {
            if let frame = session.displayFrame {
                try display.show(frame, on: target)
            } else {
                try display.showScreen(session.displayHUD, palette: session.screenPalette, on: target)
            }
        } catch {
            // A frame the GPU could not take is dropped; the next one tries again.
        }
    }

    private func updateSound(frameTime: Double) {
        audio.mixer.settings.volume = number("volume", 0.7)
        for sound in session.takeMenuSounds() { audio.playLocalSound(sound) }
        if let frame = session.latestRenderFrame, session.client.isSignedOn {
            _ = audio.hear(frame, frameTime: frameTime)
        } else {
            audio.hearNothing(frameTime: frameTime)
        }
        let isSpatial = number("snd_spatial", 0) != 0
        output.setSpatial(isSpatial)
        audio.mixer.setSpatialVoices(isSpatial ? AudioOutput.spatialVoiceCount : 0)
        audio.paint(into: output.ring, voices: isSpatial ? output.voiceRings : [])
        if isSpatial { output.place(audio.mixer.voiceDirections) }
        // The quit credits ask for CD track 12 (Menu.c).
        if let track = session.takeMenuCDTrack() { music.playMenuTrack(track) }
        let printed = music.update(client: session.client, variables: session.host.interpreter.variables)
        if !printed.isEmpty { session.appendConsoleOutput(printed) }
    }

    /// Once `config.cfg` has run and a controller is connected, its free keys get the starting bindings.
    private func bindControllerIfConnected() {
        guard !hasBoundController, ControllerInput.isConnected else { return }
        hasBoundController = true
        session.enqueue(ControllerLayout.bindCommands(for: session.host.interpreter.bindings))
    }

    /// The commands midi.c and Screen.c register, which the app carries out.
    private func runDriverCommands() {
        for command in session.takeDriverCommands() {
            let printed =
                switch command.name.lowercased() {
                case "screenshot": takeScreenshot()
                case "commands": writeCommandList()
                default: music.run(command)
                }
            if !printed.isEmpty { session.appendConsoleOutput(printed) }
        }
    }

    /// Host_Commands_f: every command and variable, written to `commands.txt` in the settings folder.
    private func writeCommandList() -> String {
        do {
            try profile.writeCommandList(of: session.host)
            return ""
        } catch {
            return "Couldn't write \(GameProfile.commandListFileName).\n"
        }
    }

    /// SCR_ScreenShot_f: the software screen as it was last drawn. The Metal renderer has no 8-bit screen to save.
    private func takeScreenshot() -> String {
        guard display.backend == .software else { return "screenshot needs the software renderer\n" }
        let screen = display.software.framebuffer
        let image = PCXImage(width: screen.width, height: screen.height, pixels: screen.pixels, palette: basePalette)
        return ScreenshotFolder(directory: profile.settingsDirectory).save(image)
    }

    func number(_ name: String, _ fallback: Float) -> Float {
        session.host.interpreter.variables.value(named: name).map(HexenNumber.value(of:)) ?? fallback
    }

    // MARK: Lifecycle

    /// The window lost focus: every held key is released so nothing sticks, and the sound pauses.
    /// SND_WIN.C's Snd_ReleaseBuffer and CDAudio_Pause: the sound device is let go until focus returns.
    func loseFocus() {
        session.loseFocus()
        gamepad.reset()
        output.release()
        music.suspend()
    }

    /// Snd_AcquireBuffer and CDAudio_Resume.
    func regainFocus() {
        lastTimestamp = nil
        output.restart()
        music.resume()
    }

    /// After sleep the gap is not game time; the sound comes back if the game's window is still in front.
    func didWake(isActive: Bool) {
        session.resetWallClock()
        if isActive { regainFocus() }
        lastTimestamp = nil
    }

    /// Host_WriteConfiguration: bindings, archived variables and a held `+mlook` go to this game's
    /// `config.cfg`, or to the file `saveconfig` named. A file that cannot be written is reported as C does.
    func saveConfiguration(named name: String = GameProfile.configurationFileName) {
        do {
            try profile.saveConfiguration(of: session.host, named: name)
        } catch {
            session.appendConsoleOutput("Couldn't write \(name).\n")
        }
    }

    /// `Host_Shutdown`: the configuration is written, a server tells its players it is going, the
    /// client tells its server it is leaving, and every socket closes.
    func shutDown() {
        saveConfiguration()
        session.shutDown()
    }

    private func quit() {
        shutDown()
        music.stop()
        output.release()
        onQuit()
    }
}

/// A window change the video menu asked for.
enum WindowRequest: Equatable {
    case fullScreen(Bool)
    case windowed(width: Int, height: Int)
}
