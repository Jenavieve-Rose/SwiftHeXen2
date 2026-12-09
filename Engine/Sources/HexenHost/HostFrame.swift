// SPDX-License-Identifier: GPL-2.0-or-later
import HexenCommands

/// The steps of one host frame, in the order HeXen II's `_Host_Frame` runs them (HOST.C).
public enum HostStage: String, Sendable, CaseIterable {
    case input
    case commands
    case networkPoll
    case sendClientCommand
    case consoleInput
    case server
    case readServer
    /// `R_UpdateParticles` and `CL_UpdateEffects`, which end every tick.
    case clientEffects
    case screen
    case audio
}

/// Whether this host runs the game itself and whether it has a server to listen to.
public struct HostRole: Sendable, Equatable {
    public var runsLocalServer: Bool
    public var isConnected: Bool

    public init(runsLocalServer: Bool = true, isConnected: Bool = true) {
        self.runsLocalServer = runsLocalServer
        self.isConnected = isConnected
    }

    /// The stages before the ticks. A local server's client sends its command before console input.
    public var stagesBeforeTicks: [HostStage] {
        runsLocalServer
            ? [.input, .commands, .networkPoll, .sendClientCommand, .consoleInput]
            : [.input, .commands, .networkPoll, .consoleInput]
    }

    /// The stages of one tick. A remote client sends its command in each tick, where the server would run.
    public var tickStages: [HostStage] {
        [runsLocalServer ? .server : .sendClientCommand] + (isConnected ? [.readServer] : []) + [.clientEffects]
    }

    public static let stagesAfterTicks: [HostStage] = [.screen, .audio]

    /// Every stage of a frame of `tickCount` ticks, in order.
    public func stages(tickCount: Int) -> [HostStage] {
        stagesBeforeTicks + Array(repeating: tickStages, count: tickCount).joined() + Self.stagesAfterTicks
    }
}

/// What one accepted host frame did, for the renderer, the client and tests.
public struct HostFrame: Sendable, Equatable {
    /// Counts accepted frames from 1.
    public let number: Int
    /// Game time at the end of this frame, in seconds.
    public let time: Double
    /// `host_frametime` after the ticks: wall time covered, less any remainder carried to the next frame.
    public let duration: Double
    /// The game time each tick covered, and how many ticks ran.
    public let tickDuration: Double
    public let tickCount: Int
    /// Accumulated relative pointer movement in points since the previous frame.
    public let pointerMotion: SIMD2<Double>
    public let buttons: ButtonStates
    /// Registered commands the host does not handle itself, such as `map`, in the order they ran.
    public let forwardedCommands: [ConsoleCommand]
    /// Console text printed during the frame, as HeXen II prints it.
    public let consoleOutput: String
    public let stages: [HostStage]

    public var heldActions: Set<ButtonAction> { buttons.heldActions }
}
