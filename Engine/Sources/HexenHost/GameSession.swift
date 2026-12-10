// SPDX-License-Identifier: GPL-2.0-or-later
// Follows Raven Software's HeXen II HOST.C (_Host_Frame, Host_ServerFrame): one process running
// the host, a local server and its client, joined by the loopback driver.
import Foundation
import HexenAssets
import HexenClient
import HexenCommands
import HexenFoundation
import HexenNetworking
import HexenServer
import HexenVM

/// A single-player game: the host loop with a Swift server and client in one process.
///
/// `map e1m1` on the console starts a level; from then on each host frame sends the client's
/// move, runs a server frame and reads the server's messages, in HeXen II's order.
public struct GameSession: Sendable {
    public private(set) var host: GameHost
    var game: LocalGame
    /// How much of the game's console output has been passed to the client's console.
    private var consoleOutputShown = 0

    /// Loads `progs.dat` and registers the game's commands and variables on the console.
    /// `transport` opens UDP sockets for network play; pass `nil` to play only locally (`-nolan`).
    public init(
        assets: GameAssets, interpreter: CommandInterpreter = CommandInterpreter(),
        transport: (any DatagramNetwork)? = UDPTransport()
    ) throws {
        let file = try assets.files.file("progs.dat")
        let program = try HexenProgram(data: file.contents, file: file.path)
        var interpreter = interpreter
        LocalGame.register(on: &interpreter)
        // `COM_CheckRegistered`: the registered game has the pop picture.
        let isRegistered = (try? assets.files.file("gfx/pop.lmp")) != nil
        interpreter.setVariable(named: "registered", to: isRegistered ? "1" : "0")
        host = GameHost(interpreter: interpreter)
        // M_BuildBigCharWidth: the menus' big font kerning.
        host.useBigFontKerning(try? BigFontKerning(data: assets.files.file(BigFontKerning.path).contents))
        game = LocalGame(assets: assets, program: program, transport: transport)
    }

    public var client: GameClient { game.client }
    /// The level being played, or `nil` before the first `map`.
    public var server: GameServer? { game.server }
    /// Changes the running level directly, for scripted checks; does nothing before the first `map`.
    public mutating func changeServer(
        _ body: (inout GameServer) throws(VirtualMachineError) -> Void
    ) throws(VirtualMachineError) {
        guard var server = game.server else { return }
        game.server = nil
        defer { game.server = server }
        try body(&server)
    }

    /// The latest snapshot for the renderer.
    public var latestRenderFrame: RenderFrame? { game.latestRenderFrame }
    /// Why the last level stopped, as `Host_Error` would print it.
    public var lastError: String? { game.lastError }

    /// Whether the console or a menu has the keyboard, which stops the world in single player
    /// (`key_dest != key_game`).
    public var isMenuOpen: Bool {
        get { game.isMenuOpen }
        set { game.isMenuOpen = newValue }
    }

    /// The wall clock save comments are stamped with; pinned by tests and the parity checks.
    public var saveClock: @Sendable () -> Date {
        get { game.saveClock }
        set { game.saveClock = newValue }
    }

    /// Where saved games are written and read.
    public var saveDirectory: SaveDirectory? {
        get { game.saves }
        set { game.saves = newValue }
    }

    /// Which video menu Options opens: WinQuake's mode list for the software renderer, display settings for
    /// the Metal renderer.
    public var videoMenu: VideoMenuKind {
        get { game.videoMenu }
        set { game.videoMenu = newValue }
    }

    /// Whether each level records the entities the player touches.
    public var recordsPlayerTouches: Bool {
        get { game.recordsPlayerTouches }
        set { game.recordsPlayerTouches = newValue }
    }

    /// Where the player looks (`cl.viewangles`); a driver may turn it between frames.
    public var viewAngles: SIMD3<Float> {
        get { game.client.viewAngles }
        set { game.client.viewAngles = newValue }
    }

    /// Adds console text after what is pending (`Cbuf_AddText`).
    public mutating func enqueue(_ text: String) {
        host.interpreter.enqueue(text)
    }

    public mutating func enqueue(_ event: InputEvent) {
        host.enqueue(event)
    }

    /// Adds elapsed wall time and runs a host frame if the clock accepts it. What the frame printed also goes
    /// to the console the player sees.
    @discardableResult
    public mutating func advance(by delta: Float) -> HostFrame? {
        host.role = game.hostRole
        game.client.viewSize = viewSize
        let frame = host.advance(by: delta, running: &game)
        if host.takeMissionPackIntroRequest() { game.client.showMissionPackIntro() }
        if host.takeViewSizeChange() { game.client.viewSizeChanged(to: viewSize) }
        let printed = (frame?.consoleOutput ?? "") + game.consoleOutput.dropFirst(consoleOutputShown)
        consoleOutputShown = game.consoleOutput.count
        if !printed.isEmpty { game.client.appendPrinted(printed) }
        return frame
    }

    /// `Host_Shutdown`'s network part: the server (if any) tells its players it is going, the
    /// client tells its server it is leaving, and every socket closes. Call it before quitting.
    public mutating func shutDown() {
        game.disconnect()
        game.network.closeAll()
        game.multiplayer.isListening = false
    }

    /// The latest level frame with the console line, chat line and menu added; `nil` before a level is shown.
    public var displayFrame: RenderFrame? {
        guard var frame = game.latestRenderFrame else { return nil }
        frame.hud.screen = screenInput(consoleHeight: frame.hud.consoleHeight)
        addHostSettings(to: &frame.hud)
        frame.palette = GammaTable.apply(gamma: gamma, to: frame.palette)
        return frame
    }

    /// The 2D layer alone, for when there is no level to draw: the console and the menus.
    public var displayHUD: HUDState {
        var hud = game.client.hudState()
        hud.screen = screenInput(consoleHeight: hud.consoleHeight)
        addHostSettings(to: &hud)
        return hud
    }

    /// The game palette with the brightness setting applied, for `displayHUD`.
    public var screenPalette: [UInt8] {
        GammaTable.apply(
            gamma: gamma,
            to: (0..<256).flatMap { index in
                let color = game.assets.palette.colors[index]
                return [color.x, color.y, color.z]
            })
    }

    /// What the status bar and screen read from the host: console variables, where keys go and the held
    /// `+infoplaque`.
    private func addHostSettings(to hud: inout HUDState) {
        func number(_ name: String, _ fallback: Float) -> Float {
            host.interpreter.variables.value(named: name).map(HexenNumber.value(of:)) ?? fallback
        }
        hud.playerClass = number("_cl_playerclass", 5)
        hud.deathmatchMode = number("dm_mode", 1)
        hud.barSpeed = number("barspeed", 5)
        hud.keysGoToGame = host.keyDestination == .game
        hud.showsObjectives = host.buttons[.informationPlaque].isHeld
    }

    /// `viewsize`, 30 to 110 (SCREEN.C, SCR_CalcRefdef); the client raises the weapon by it (V_CalcRefdef).
    public var viewSize: Float {
        min(max(HexenNumber.value(of: host.interpreter.variables.value(named: "viewsize") ?? "100"), 30), 110)
    }

    /// `gamma`, 0.5 to 1; lower is brighter.
    private var gamma: Float {
        min(max(HexenNumber.value(of: host.interpreter.variables.value(named: "gamma") ?? "1"), 0.5), 1)
    }

    /// Where typed keys go.
    public var keyDestination: KeyDestination { host.keyDestination }
    /// The player chose to quit.
    public var isQuitRequested: Bool { host.isQuitRequested }

    /// Menu sounds to play, once each.
    public mutating func takeMenuSounds() -> [String] {
        host.takeScreenSounds() + game.client.takeLocalSounds()
    }

    /// Applies a server message to the client directly, as if the server had sent it: for scripted checks of
    /// what the screen shows, such as a plaque or an intermission, without playing to it.
    public mutating func deliverToClient(_ message: [UInt8]) throws(GameClient.MessageFailure) {
        try game.client.receive(message)
    }

    /// The CD track the quit menu's credits asked for, to play once (HeXen II's `CDAudio_Play (12, false)`).
    public mutating func takeMenuCDTrack() -> Int? {
        host.takeMenuCDTrack()
    }

    /// Opens the save menu with no game running, as `Reference/capture_menu.c` does, for `hexentool menus`.
    package mutating func openSaveMenuWithoutGame() {
        host.openSaveMenuWithoutGame(context: game.menuContext)
    }

    private func screenInput(consoleHeight: Float) -> ScreenInput {
        host.screenInput(consoleIsDown: consoleHeight > 0, isConsoleForcedUp: !game.client.isSignedOn)
    }

    /// The console text printed since the last call: the host's and the server's.
    public mutating func takeConsoleOutput() -> String {
        defer {
            game.consoleOutput = ""
            consoleOutputShown = 0
        }
        return game.consoleOutput
    }
}

extension GameSession {
    /// Queues `exec hexen.rc` and the launch command line, as HeXen II starts.
    public mutating func start(scripts: any ScriptSource, launchArguments: [String] = []) {
        host.start(scripts: scripts, launchArguments: launchArguments)
    }

    /// The file names `saveconfig` asked for since the last call; the caller writes the host's configuration.
    public mutating func takeConfigurationSaveRequests() -> [String] {
        host.takeConfigurationSaveRequests()
    }

    /// Console text from outside the frame, such as a configuration file that could not be written.
    public mutating func appendConsoleOutput(_ text: String) {
        game.consoleOutput += text
    }

    /// Opens the main menu, as `hexen.rc`'s `menu_main` does.
    public mutating func openMainMenu() {
        host.openMainMenu()
    }

    /// Releases every key when the window loses focus, so nothing stays held on return.
    public mutating func loseFocus() {
        host.loseFocus()
    }

    /// After sleep or a long stall: the gap does not count as game time.
    public mutating func resetWallClock() {
        host.resetWallClock()
    }

    /// `Cvar_Set` from outside the console, as a driver script does.
    public mutating func setVariable(named name: String, to value: String) {
        host.interpreter.setVariable(named: name, to: value)
    }
}

extension GameSession {
    /// Registers commands the app carries out itself (`midi_play`, `screenshot` and the like).
    public mutating func registerDriverCommands(_ names: [String]) {
        host.registerDriverCommands(names)
    }

    /// The driver commands the console ran since the last call.
    public mutating func takeDriverCommands() -> [ConsoleCommand] {
        host.takeDriverCommands()
    }
}

extension GameSession {
    /// Whether Options shows SwiftHeXen2's More Options line (off for the comparison with Menu.c).
    public var showsMoreOptions: Bool {
        get { host.showsMoreOptions }
        set { host.showsMoreOptions = newValue }
    }
}
