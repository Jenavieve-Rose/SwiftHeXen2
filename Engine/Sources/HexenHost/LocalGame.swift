// SPDX-License-Identifier: GPL-2.0-or-later
// Follows id Software's WinQuake host.c (_Host_Frame, Host_ServerFrame), cl_main.c (CL_SendCmd,
// CL_ReadFromServer, CL_GetMessage), screen.c (SCR_UpdateScreen) and the cvars of cl_main.c,
// cl_input.c, view.c and host_cmd.c.
import Foundation
import HexenAssets
import HexenClient
import HexenCommands
import HexenFoundation
import HexenNetworking
import HexenServer
import HexenVM

/// The work of a host frame that belongs to the game: its commands, the client's move, the
/// server frame and the client reading the server.
struct LocalGame: HostFrameRunner, Sendable {
    let assets: GameAssets
    /// The game's programs, each level running the one `maplist.txt` names for it (design doc D-17).
    var programs: ProgramLibrary
    var client: GameClient
    var server: GameServer?
    /// The server's connection: the loopback channel to this client. No network play (design doc D-51).
    var network = ServerNetwork()
    /// The client's connection, present while it is connected (`cls.state == ca_connected`).
    var connection: ClientConnection?
    /// Which video menu Options opens, as the app's renderer asks.
    var videoMenu = VideoMenuKind.software
    /// `maxplayers` and its limit.
    var multiplayer = MultiplayerSettings()
    /// `in_impulse`, sent with the next move.
    var impulse: UInt8 = 0
    /// Mouse look was held last frame (for `lookspring`).
    var wasMouseLooking = false
    /// `host_frametime` when a level spawned this frame: `SV_SpawnServer` sets it to 0.1. The host
    /// takes it after the stage that set it.
    var replacedFrameDuration: Double?
    var isMenuOpen = false
    var recordsPlayerTouches = false
    /// The levels of the current hub and the carried players: the `.gip` files of Raven's temporary
    /// folder, held in memory.
    var hub = HubState()
    /// The wall clock the save comments are stamped with (`time (NULL)` in Host_SavegameComment);
    /// tests and the parity checks pin it.
    var saveClock: @Sendable () -> Date = { Date() }
    /// `cls.mapstring`: the last `map` command's words, each followed by a space, then a newline.
    var mapString = ""
    var latestRenderFrame: RenderFrame?
    var lastError: String?
    var consoleOutput = ""
    /// Where `save` writes and `load` reads; without one, saving reports it cannot open the file.
    var saves: SaveDirectory?
    /// The mission pack's first level is installed, so NEW MISSION can start it (design doc D-33).
    let hasMissionPack: Bool
    /// The demo being played (`cls.demoplayback`), such as the mission pack's introduction.
    var demo: DemoPlayer?
    /// The frames and wall time of a `timedemo` (`cls.timedemo`, `td_startframe`, `td_starttime`), or nil.
    var timedemo: TimedemoCount?
    /// The introduction ended, so the main menu comes up (`M_ToggleMenu_f` in CL_StopPlayback).
    var togglesMenu = false

    init(assets: GameAssets, programs: ProgramLibrary) {
        self.assets = assets
        self.programs = programs
        client = GameClient(assets: assets, source: .localServer)
        let firstLevel = "maps/keep1.bsp"
        hasMissionPack =
            assets.files.packedPaths.contains { $0.lowercased() == firstLevel }
            || assets.files.looseFileURL(firstLevel) != nil
    }

    /// What the menus and console need to know of the game.
    var menuContext: MenuContext {
        MenuContext(
            isConnected: connection != nil, isServerActive: server != nil,
            // M_Menu_Save_f: an active server, no intermission, and a single-player game.
            canSave: server?.maximumClients == 1 && !client.isAtIntermission, saves: saves,
            isConsoleForcedUp: !client.isSignedOn,
            videoMenu: videoMenu, hasMissionPack: hasMissionPack,
            isShowingMissionPackIntro: client.intermissionScreen == GameClient.missionPackIntroScreen,
            isPlayingDemo: demo != nil)
    }

    // MARK: Stages

    mutating func perform(_ stage: HostStage, controls: inout HostControls) {
        switch stage {
        case .input:
            // Single player stops while the keys go to a menu or the console (Host_ServerFrame).
            isMenuOpen = controls.keyDestination != .game
            client.isConsoleOpen = controls.keyDestination == .console
            network.time = controls.realTime
            // rand() at the top of `_Host_Frame`; a demo's frame draws it as it starts (DemoPlayer).
            if demo == nil { client.startFrame() }
        case .sendClientCommand: sendCommand(controls: &controls)
        case .server: runServer(controls: &controls)
        case .readServer: readServer(controls: &controls)
        case .screen: updateScreen(controls: controls)
        default: break
        }
    }

    private func frameTime(_ controls: HostControls) -> Double {
        controls.frameDuration
    }

    mutating func takeReplacedFrameDuration() -> Double? {
        defer { replacedFrameDuration = nil }
        return replacedFrameDuration
    }

    /// `CL_SendCmd`: the move once signed on, then any reliable text the far end is ready for.
    private mutating func sendCommand(controls: inout HostControls) {
        guard connection != nil else { return }
        if client.isSignedOn {
            let settings = MoveSettings(controls.variables)
            // IN_MLookUp: letting go of mouse look recentres the view when `lookspring` is on.
            let isLooking = controls.buttons.isHeld(.mouseLook)
            if wasMouseLooking, !isLooking,
                HexenNumber.value(of: controls.variables.value(named: "lookspring") ?? "0") != 0
            {
                client.startPitchDrift(settings: settings)
            }
            wasMouseLooking = isLooking
            let move = client.makeMove(
                controls: &controls.buttons, settings: settings, impulse: impulse,
                frameTime: frameTime(controls), mouse: SIMD2<Float>(controls.pointerMotion))
            impulse = 0
            if let move { sendUnreliable(move) }
        }
        guard !client.pendingMessage.isEmpty, canSendReliable() else { return }
        do {
            try sendReliable(client.pendingMessage)
        } catch {
            return fail("CL_WriteToServer: lost server connection")
        }
        client.clearPendingMessage()
    }

    /// `Host_ServerFrame`, with the shared random generator lent to the server.
    private mutating func runServer(controls: inout HostControls) {
        guard var server else { return }
        server.updateConsoleVariables(controls.variables.assignments)
        server.random = client.random
        do {
            try server.runFrame(frameTime: frameTime(controls), network: &network, runsWorld: runsWorld)
        } catch {
            return fail(error.description)
        }
        client.random = server.random
        controls.queuedText += server.takeHostCommands()
        consoleOutput += server.takeConsoleOutput()
        Self.copy(server.consoleVariables, into: &controls.variables)
        self.server = server
    }

    /// Single player stops while the keys go to a menu or the console; a game with other
    /// players does not (`Host_ServerFrame` with `svs.maxclients > 1`).
    private var runsWorld: Bool { !isMenuOpen || (server?.maximumClients ?? 1) > 1 }

    /// `CL_ReadFromServer`: the client clock advances and every waiting message is parsed; text
    /// the server stuffed into the client goes to the command buffer.
    private mutating func readServer(controls: inout HostControls) {
        if demo != nil { return readDemo(controls: &controls) }
        guard connection != nil else { return }
        client.advanceTime(by: frameTime(controls))
        while true {
            let message: ChannelMessage
            switch receive() {
            case .idle:
                controls.queuedText += client.takeStuffedText()
                return
            case .closed: return fail("CL_ReadFromServer: lost server connection")
            case .message(let received): message = received
            }
            // `CL_GetMessage` skips a lone `svc_nop`, the keepalive.
            if message.bytes == [ServerCommand.nop.rawValue] { continue }
            do {
                try client.receive(message.bytes)
            } catch {
                return fail("CL_ParseServerMessage: \(error)")
            }
            if client.isDisconnected {
                // `Host_EndGame`.
                consoleOutput += "Host_EndGame: Server disconnected\n"
                return disconnect()
            }
        }
    }

    /// `SCR_UpdateScreen`: entities are relinked and the view, with its pitch drift, is placed.
    private mutating func updateScreen(controls: HostControls) {
        guard connection != nil else { return }
        // SCR_UpdateScreen returns at once while the screen is disabled for loading: the plaque's screen stays.
        if let plaque = client.loadingPlaque, var frozen = latestRenderFrame {
            frozen.hud.loadingPlaque = plaque
            latestRenderFrame = frozen
            return
        }
        client.viewModelSettings = Self.viewModelSettings(controls.variables)
        do {
            latestRenderFrame = try client.makeFrame(
                delta: frameTime(controls), pitchDrift: MoveSettings(controls.variables))
        } catch {
            fail("SCR_UpdateScreen: \(error)")
        }
    }

    /// What `R_DrawViewModel` reads from the console.
    static func viewModelSettings(_ variables: ConsoleVariables) -> ViewModelSettings {
        var settings = ViewModelSettings()
        settings.drawsViewModel = variables.number(.drawViewModel) != 0
        settings.isChasing = variables.number(.chaseCamera) != 0
        settings.fieldOfView = variables.number(.fieldOfView)
        settings.ambientLight = Int(variables.number(.ambientLight))
        return settings
    }

    /// `Host_Error`: the game stops, the server shuts down and the console says why.
    mutating func fail(_ message: String) {
        lastError = message
        consoleOutput += "Host_Error: \(message)\n"
        disconnect()
    }

    /// Copies the values the level changed back to the console's variables of the same name.
    static func copy(_ assignments: [String: String], into variables: inout ConsoleVariables) {
        for (name, value) in assignments where variables.value(named: name).map({ $0 != value }) == true {
            variables.set(name, to: value)
        }
    }
}

extension MoveSettings {
    /// The `cl_` and `v_` variables as the console holds them.
    init(_ variables: ConsoleVariables) {
        func number(_ name: String, _ fallback: Float) -> Float {
            variables.value(named: name).map(HexenNumber.value(of:)) ?? fallback
        }
        self.init()
        forwardSpeed = number("cl_forwardspeed", forwardSpeed)
        backSpeed = number("cl_backspeed", backSpeed)
        sideSpeed = number("cl_sidespeed", sideSpeed)
        upSpeed = number("cl_upspeed", upSpeed)
        moveSpeedKey = number("cl_movespeedkey", moveSpeedKey)
        yawSpeed = number("cl_yawspeed", yawSpeed)
        pitchSpeed = number("cl_pitchspeed", pitchSpeed)
        angleSpeedKey = number("cl_anglespeedkey", angleSpeedKey)
        centerMove = number("v_centermove", centerMove)
        centerSpeed = number("v_centerspeed", centerSpeed)
        sensitivity = number("sensitivity", sensitivity)
        mouseYaw = number("m_yaw", mouseYaw)
        mousePitch = number("m_pitch", mousePitch)
        mouseForward = number("m_forward", mouseForward)
        mouseSide = number("m_side", mouseSide)
        looksStrafe = number("lookstrafe", 0) != 0
    }
}
