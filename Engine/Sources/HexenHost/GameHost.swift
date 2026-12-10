// SPDX-License-Identifier: GPL-2.0-or-later
// Frame flow follows Raven Software's HeXen II HOST.C (_Host_Frame and its ticks), KEYS.C (Key_Event) and
// CL_INPUT.C.
import HexenClient
import HexenCommands
import HexenFoundation

/// Runs the host loop: filters wall time into game frames, turns key presses into bound
/// commands, executes console text, tracks held buttons, and reports what each frame did.
///
/// The host has no knowledge of the server, client or renderer. The caller runs those from
/// the stage handler passed to `advance`, which sees the stages in HeXen II's order.
public struct GameHost: Sendable {
    /// Game time when the first frame starts. `Host_Init` starts `host_time` at 1.
    public static let startTime = 1.0

    /// The console. The host registers the `+button` and `-button` commands on it.
    public var interpreter: CommandInterpreter {
        // Changing the property inside its own observer does not call the observer again.
        didSet { Self.registerButtonCommands(on: &interpreter) }
    }
    public var role = HostRole()
    public var isTimedemo = false

    public private(set) var clock = HostClock()
    public private(set) var latestFrame: HostFrame?
    public private(set) var buttons = ButtonStates()

    private var gameTime = Self.startTime
    private var lastWallTime: Double?
    private var pendingEvents: [InputEvent] = []
    private var keyboard = KeyboardState()
    private var configurationSaveRequests: [String] = []
    var screen = HostScreen()

    public init(interpreter: CommandInterpreter = CommandInterpreter()) {
        var interpreter = interpreter
        Self.registerButtonCommands(on: &interpreter)
        self.interpreter = interpreter
    }

    /// Queues `exec hexen.rc` ahead of everything else, the way `Host_Init` starts the game (HOST.C).
    public mutating func start(scripts: any ScriptSource, launchArguments: [String] = []) {
        interpreter.scripts = scripts
        interpreter.launchArguments = launchArguments
        interpreter.enqueueFirst("exec hexen.rc\n")
    }

    /// `Host_WriteConfiguration`: bindings, archived variables, and `+mlook` while mouse look is held, so
    /// it stays held on the next start.
    public var configuration: String {
        interpreter.archivedConfiguration + (buttons[.mouseLook].isHeld ? "+mlook\n" : "")
    }

    /// The file names `saveconfig` asked for since the last call, oldest first. The caller writes
    /// `configuration` to each.
    public mutating func takeConfigurationSaveRequests() -> [String] {
        defer { configurationSaveRequests = [] }
        return configurationSaveRequests
    }

    public mutating func enqueue(_ event: InputEvent) {
        pendingEvents.append(event)
    }

    /// Releases every key that is down as the window loses focus, so no movement sticks on return.
    ///
    /// Queued input is dropped, and each key that is down sends the commands its release would.
    /// HeXen II's `Key_ClearStates`, like WinQuake's, forgot the keys without releasing their buttons.
    public mutating func loseFocus() {
        pendingEvents.removeAll()
        for command in keyboard.releaseAll(bindings: interpreter.bindings) {
            interpreter.enqueue(command)
        }
    }

    /// Where typed keys go: the game, the console, the chat line or a menu.
    public var keyDestination: KeyDestination { screen.destination }
    /// The player chose to quit, from the quit menu or with `quit` at the console.
    public var isQuitRequested: Bool { screen.isQuitRequested }

    /// The menu sounds asked for since the last call.
    public mutating func takeScreenSounds() -> [String] {
        screen.takeSounds()
    }

    /// The console line, chat line and menu to draw over the game this frame.
    public func screenInput(consoleIsDown: Bool, isConsoleForcedUp: Bool) -> ScreenInput {
        screen.screenInput(
            consoleIsDown: consoleIsDown, isConsoleForcedUp: isConsoleForcedUp, time: gameTime,
            variables: interpreter.variables, bindings: interpreter.bindings)
    }

    /// Opens the console, as `toggleconsole` does when it is up.
    public mutating func openConsole() {
        if screen.destination != .console {
            _ = screen.run(ConsoleCommand(name: "toggleconsole"), context: MenuContext())
        }
    }

    /// Opens the main menu, as `hexen.rc`'s `menu_main` does.
    public mutating func openMainMenu() {
        _ = screen.run(ConsoleCommand(name: "menu_main"), context: MenuContext())
    }

    /// Forgets the last wall time, so a long sleep does not count as elapsed game time.
    public mutating func resetWallClock() {
        lastWallTime = nil
        clock.discardPartialFrame()
    }

    /// Advances to an absolute wall time in seconds. The first call only records the time.
    @discardableResult
    public mutating func advance(
        toWallTime wallTime: Double,
        performing handleStage: (HostStage) -> Void = { _ in }
    ) -> HostFrame? {
        guard wallTime.isFinite else { return nil }
        defer { lastWallTime = wallTime }
        guard let lastWallTime, wallTime >= lastWallTime else { return nil }
        return advance(by: Float(wallTime - lastWallTime), performing: handleStage)
    }

    /// Adds elapsed wall time and runs a host frame if the clock accepts it.
    @discardableResult
    public mutating func advance(
        by delta: Float,
        performing handleStage: (HostStage) -> Void = { _ in }
    ) -> HostFrame? {
        withoutActuallyEscaping(handleStage) { handleStage in
            var runner = StageCallback(handleStage: handleStage)
            return advance(by: delta, running: &runner)
        }
    }

    /// Adds elapsed wall time and runs a host frame if the clock accepts it, with `runner`
    /// running the commands the host does not know as the console reaches them and each stage
    /// in turn: the stages before the ticks once, the tick stages once per tick, then the screen.
    @discardableResult
    public mutating func advance(by delta: Float, running runner: inout some HostFrameRunner) -> HostFrame? {
        let variables = interpreter.variables
        guard
            clock.advance(
                by: delta, isTimedemo: isTimedemo, frameDurationOverride: variables.number(.hostFrameRate),
                isAdaptive: variables.number(.adaptiveTick) != 0)
        else { return nil }

        var work = FrameWork()
        for stage in role.stagesBeforeTicks {
            run(stage, duration: clock.filteredDuration, &work, &runner)
            if let duration = runner.takeReplacedFrameDuration() { clock.replaceFilteredDuration(with: duration) }
        }
        clock.planTicks(isAdaptive: interpreter.variables.number(.adaptiveTick) != 0)
        for _ in 0..<clock.tickCount {
            for stage in role.tickStages { run(stage, duration: clock.tickDuration, &work, &runner) }
        }
        for stage in HostRole.stagesAfterTicks { run(stage, duration: clock.frameDuration, &work, &runner) }

        let frame = HostFrame(
            number: (latestFrame?.number ?? 0) + 1, time: gameTime, duration: clock.frameDuration,
            tickDuration: clock.tickDuration, tickCount: clock.tickCount, pointerMotion: work.pointerMotion,
            buttons: buttons, forwardedCommands: work.forwardedCommands, consoleOutput: work.consoleOutput,
            stages: role.stages(tickCount: clock.tickCount))
        latestFrame = frame
        return frame
    }

    /// What a frame's stages gather for its `HostFrame`.
    private struct FrameWork {
        var pointerMotion = SIMD2<Double>.zero
        var forwardedCommands: [ConsoleCommand] = []
        var consoleOutput = ""
    }

    /// Runs one stage: the host's own part, then the runner's. `duration` is `host_frametime` at that point.
    private mutating func run(
        _ stage: HostStage, duration: Double, _ work: inout FrameWork, _ runner: inout some HostFrameRunner
    ) {
        switch stage {
        case .input:
            work.pointerMotion = processPendingEvents(output: &work.consoleOutput, context: runner.menuContext)
            for command in screen.updateTimers(realTime: clock.realTime) { interpreter.enqueue(command) }
        case .commands:
            work.consoleOutput += runCommands(forwardingTo: &runner, forwarded: &work.forwardedCommands)
        case .server:
            gameTime += duration  // `host_time += host_frametime`, once per tick.
        case .sendClientCommand where !role.runsLocalServer:
            gameTime += duration
        default:
            break
        }
        perform(stage, duration: duration, running: &runner, pointerMotion: work.pointerMotion)
    }

    /// Hands one stage the buttons, variables and input, then takes back what it changed.
    private mutating func perform(
        _ stage: HostStage, duration: Double, running runner: inout some HostFrameRunner,
        pointerMotion: SIMD2<Double>
    ) {
        var controls = HostControls(buttons: buttons, variables: interpreter.variables, frameDuration: duration)
        controls.keyDestination = screen.destination
        controls.pointerMotion = pointerMotion
        controls.realTime = clock.realTime
        runner.perform(stage, controls: &controls)
        buttons = controls.buttons
        if controls.variables != interpreter.variables { takeAssignments(from: controls.variables) }
        if !controls.queuedText.isEmpty { interpreter.enqueue(controls.queuedText) }
    }

    /// `Cbuf_Execute`: the host runs `+button` and `-button`; every other registered command
    /// goes to the runner when the console reaches it.
    private mutating func runCommands(
        forwardingTo runner: inout some HostFrameRunner, forwarded: inout [ConsoleCommand]
    ) -> String {
        var buttons = self.buttons
        var screen = self.screen
        var saveRequests = configurationSaveRequests
        defer {
            self.buttons = buttons
            self.screen = screen
            configurationSaveRequests = saveRequests
        }
        let menuContext = runner.menuContext
        return interpreter.executeWithContext { command, context in
            if command.name.lowercased() == "saveconfig" { return Self.saveConfiguration(command, to: &saveRequests) }
            if let output = Self.runButtonCommand(command, on: &buttons, keyDestination: screen.destination) {
                return output
            }
            if let output = screen.run(command, context: menuContext) { return output }
            forwarded.append(command)
            return runner.run(command, context: &context)
        }
    }

    /// Copies the values a stage assigned into the console's variables.
    private mutating func takeAssignments(from variables: ConsoleVariables) {
        for (name, value) in variables.assignments where interpreter.variables.value(named: name) != value {
            interpreter.setVariable(named: name, to: value)
        }
    }

    // MARK: Input

    private mutating func processPendingEvents(output: inout String, context: MenuContext) -> SIMD2<Double> {
        var motion = SIMD2<Double>.zero
        for event in pendingEvents {
            switch event {
            case .key(let key):
                let result = keyboard.handle(
                    key, bindings: interpreter.bindings, destination: screen.destination,
                    isConsoleForcedUp: context.isConsoleForcedUp)
                output += result.output
                for command in result.commands { interpreter.enqueue(command) }
                if let command = wheelWeaponCommand(for: key, result: result) { interpreter.enqueue(command) }
                var screen = self.screen
                if result.isEscape { screen.pressEscape(context: context, interpreter: &interpreter) }
                if let typed = result.typed {
                    output += screen.type(typed, context: context, interpreter: &interpreter)
                }
                self.screen = screen
            case .pointerMotion(let delta):
                // Only the game turns with the mouse (IN_Move runs while the keys go to the game).
                if screen.destination == .game { motion += delta }
            }
        }
        pendingEvents.removeAll(keepingCapacity: true)
        return motion
    }

    /// `cl_wheelweapons`: in the game, an unbound wheel turn picks the next weapon (down) or the previous (up).
    /// A binding on the wheel always wins.
    private func wheelWeaponCommand(for event: KeyEvent, result: KeyboardState.Result) -> String? {
        guard event.isPressed, screen.destination == .game, result.commands.isEmpty, result.typed == nil,
            interpreter.bindings[event.key] == nil,
            HexenNumber.value(of: interpreter.variables.value(named: "cl_wheelweapons") ?? "0") != 0
        else { return nil }
        switch event.key {
        case .mouseWheelDown: return "impulse 10\n"
        case .mouseWheelUp: return "impulse 12\n"
        default: return nil
        }
    }
}
