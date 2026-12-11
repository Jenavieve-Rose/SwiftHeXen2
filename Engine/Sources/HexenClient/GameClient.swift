// SPDX-License-Identifier: GPL-2.0-or-later
// The client half of a host frame, after Raven's CL_MAIN.C, Cl_parse.c and HOST.C.
import HexenAssets
import HexenCommands
import HexenFoundation

/// A HeXen II protocol 19 client: it applies server messages and turns the result into `RenderFrame`s.
///
/// Each host frame calls `beginFrame(delta:)`, then `receive(_:observer:)` for every message that arrived, then
/// `makeFrame()`. The client owns the random generator that HeXen II's host and client effects share.
public struct GameClient: Sendable {
    /// Entity numbers run below this (`MAX_EDICTS`).
    public static let maximumEntities = HexenProtocol.maximumEntities
    /// The sign-on stage at which the client is in the game (`SIGNONS`).
    public static let signedOn = 4

    /// A message the client could not apply, with where it started in its datagram.
    public struct MessageFailure: Error, Sendable, CustomStringConvertible {
        public let offset: Int
        public let commandName: String
        public let reason: String

        public var description: String { "\(commandName) at byte \(offset): \(reason)" }
    }

    /// Where the client's messages come from, which decides how it paces and smooths them.
    public enum MessageSource: Sendable, Equatable {
        /// A recording played at its own speed.
        case demo
        /// A recording played as fast as possible, one record per frame.
        case timedemo
        /// A server in the same process, which needs no smoothing. There is no remote server: no network play
        /// (design doc D-51).
        case localServer
    }

    let assets: GameAssets
    public internal(set) var source: MessageSource
    var state = ClientState()
    /// `R_PART.C`'s particles.
    var particles = ParticleSystem()
    /// `CL_TENT.C`'s streams.
    var streams = StreamSystem()
    /// `cl_dlights`.
    var lights = DynamicLights()
    /// `cl_effect.c`'s 256 effect slots and their entities.
    var clientEffects = ClientEffects()
    /// Where the camera was when the last frame was drawn (`r_origin`). Particles and effects update before
    /// the view, so they see the previous frame's camera, as in `_Host_Frame`.
    var lastCameraOrigin = SIMD3<Float>.zero
    /// The entities to draw this frame (`cl_visedicts`), filled by the relink, streams and effects.
    var visibleEntities: [EntityPose] = []
    /// `sv_kingofhill`: the king of the hill's entity number in deathmatch, or -1. A global in C, so it
    /// survives level changes.
    public internal(set) var kingOfHill = 0
    /// `scr_disabled_for_loading`: `reconnect` put the loading plaque up, so the screen, and with it the view
    /// and the palette, stop updating until sign-on completes again.
    var isLoadingScreenUp = false
    /// `intro_playing`: the demo being played is the mission pack's introduction, `t9` (CL_DEMO.C,
    /// CL_PlayDemo_f). Its prints are dropped, its view turns by its own messages rather than the recorded
    /// angles, the status bar is hidden and centred text goes to the bottom plaque.
    public var isIntroPlaying = false
    /// Screen.c's loading counters and the screens the loads drew.
    public var loading = LoadingScreen()
    /// What SCR_BeginLoadingPlaque drew when `reconnect` put the plaque up: the counters as they stood.
    var loadingPlaqueProgress = LoadingProgress(stage: 0, current: 0, total: 0)
    var view = ViewCalculator()
    var commands = CommandBuffer()
    var levelCount = 0

    /// The sign-on stage, 0 to `signedOn` (`cls.signon`). It survives level changes, as in HeXen II.
    public internal(set) var signOn = 0
    public internal(set) var isDisconnected = false
    /// Host frames run so far (`host_framecount`).
    public internal(set) var frameNumber = 0
    /// HeXen II's one `rand()`. A host running a local server shares it with the server.
    public var random = HexenRandomGenerator()
    /// The name and color the client signs on with.
    public var identity = PlayerIdentity()
    /// The reliable message being built for the server (`cls.message`).
    var outgoing = NetworkMessageWriter()
    /// How far down the console reaches, in 200-line screen units; it slides up once the game starts.
    public internal(set) var consoleHeight: Float = 200
    /// `key_dest == key_console`: the player has the console down.
    public var isConsoleOpen = false
    /// `scr_viewsize`: V_CalcRefdef raises the weapon by an amount that depends on it.
    public var viewSize: Float = 100
    /// `cl.light_level`: the light on the view model, measured as the view is rendered, which each move
    /// reports (the server's `light_level`). It stays 0 until the weapon is first drawn.
    public var lightLevel: UInt8 = 0
    /// The console settings that decide whether the view weapon is drawn and lit.
    public var viewModelSettings = ViewModelSettings()
    /// The status bar's height and overlays, as the player's commands left them (Sbar.c's statics).
    public internal(set) var statusBar = StatusBarControls()
    /// Sounds the status bar's commands asked for (`S_LocalSound`), until the host takes them.
    var localSounds: [String] = []
    /// `host_frametime` of the latest frame, which the status bar and screen animations step by.
    var lastFrameDuration: Double = 0

    public init(assets: GameAssets, source: MessageSource) {
        self.assets = assets
        self.source = source
    }

    /// Whether entities move smoothly between server messages (`CL_LerpPoint`: not in timedemo or local play).
    var interpolatesMotion: Bool { source == .demo }
    /// Whether the view turns as the recording turned (`cls.demoplayback`).
    var usesRecordedAngles: Bool { source == .demo || source == .timedemo }

    public var world: ClientWorld? { state.world }
    public var time: Double { state.time }
    public var serverTime: Double { state.serverTime }
    public var previousServerTime: Double { state.previousServerTime }
    public var isSignedOn: Bool { signOn == Self.signedOn }
    public var viewEntity: Int { state.viewEntity }
    /// The 64 light style patterns, one letter per tenth of a second.
    public var lightStyles: [String] { state.lightStyles }
    /// `cl.stats`.
    public var stats: ClientStats { state.stats }
    /// `svc_cdtrack`: the music track the level asked for, and the one to loop after it (0 for none).
    public var musicTrack: (track: Int, loop: Int) { (state.cdTrack, state.loopTrack) }
    /// `svc_midi_name`: the song the level asked for (`cl.midi_name`), empty for none.
    public var midiName: String { state.midiName }
    /// `svc_setpause`: the server has paused the game (`cl.paused`).
    public var isPaused: Bool { state.isPaused }
    /// `cl.intermission != 0`.
    public var isAtIntermission: Bool { state.intermission != 0 }
    /// The player's status as `svc_update_inv` last set it (`cl.v`).
    public var status: PlayerStatus { state.status }

    /// Starts a host frame: draws the per-frame random number, runs queued console commands and advances time.
    public mutating func beginFrame(delta: Double) {
        startFrame()
        runCommands()
        state.oldTime = state.time
        state.time += delta
        state.sounds.removeAll(keepingCapacity: true)
    }

    /// Records the view angles a demo record carries (`cl.mviewangles`).
    public mutating func receiveRecordedAngles(_ angles: SIMD3<Float>) {
        state.previousRecordedAngles = state.latestRecordedAngles
        state.latestRecordedAngles = angles
    }

    /// Applies every message in one datagram. `observer` sees each message's byte range and command byte.
    ///
    /// Stops early on `svc_disconnect`. Throws `MessageFailure` naming the message that could not be applied.
    public mutating func receive(
        _ datagram: [UInt8],
        observer: (_ start: Int, _ end: Int, _ commandByte: UInt8) -> Void = { _, _, _ in }
    ) throws(MessageFailure) {
        var parser = ServerMessageParser(datagram)
        state.isOnGround = false  // Unless the server says otherwise this frame.
        while !parser.isAtEnd && !isDisconnected {
            let start = parser.offset
            let commandName = Self.name(ofCommandByte: datagram[start])
            do {
                let element = try parser.next()
                try apply(element.message)
                observer(start, parser.offset, element.commandByte)
            } catch let failure as ProtocolViolation {
                throw MessageFailure(offset: start, commandName: commandName, reason: failure.reason)
            } catch {
                throw MessageFailure(offset: start, commandName: commandName, reason: String(describing: error))
            }
        }
    }

    private static func name(ofCommandByte commandByte: UInt8) -> String {
        if commandByte & ServerCommand.entityUpdateMarker != 0 { return "entity update" }
        return ServerCommand(rawValue: commandByte)?.protocolName ?? "command \(commandByte)"
    }

    /// Counts a host frame and draws its random number: `_Host_Frame` calls rand() every frame
    /// "to keep the random time dependent".
    public mutating func startFrame() {
        frameNumber += 1
        _ = random.next()
    }

    private mutating func runCommands() {
        while let line = commands.removeNextLine() {
            // Other console commands belong to the host, not the client.
            runConsoleCommand(CommandTokenizer.words(in: line))
        }
    }

    /// Runs a console command the client owns: `bf`, `df`, `wf`, `v_cshift` or `reconnect`.
    /// Returns `false` for any other command.
    @discardableResult
    public mutating func runConsoleCommand(_ words: [String]) -> Bool {
        switch words.first?.lowercased() {
        case "bf": state[shift: .bonus] = PaletteBlender.bonusFlash
        case "df": state[shift: .bonus] = PaletteBlender.darkFlash
        case "wf": state[shift: .bonus] = PaletteBlender.whiteFlash
        case "v_cshift": view.palette.setEmptyShift(words: words.dropFirst())
        case "reconnect": reconnect()
        default: return false
        }
        return true
    }
}
