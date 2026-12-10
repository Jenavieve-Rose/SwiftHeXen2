// SPDX-License-Identifier: GPL-2.0-or-later
// What the host reads from and gives to a running level, after id Software's WinQuake host.c,
// host_cmd.c and cvar.c, where the host and server share these globals.
import HexenFoundation
import HexenVM

extension GameServer {
    /// `sv.name`.
    public var levelName: String { runtime.levelName }
    /// `sv.startspot`: the spot a level change named, kept for `restart`.
    public var startSpot: String { runtime.startSpot }
    /// `sv.time`.
    public var time: Double { runtime.time }
    public var isPaused: Bool { runtime.isPaused }

    /// Whether the client in this slot has spawned (`client->spawned`).
    public func isClientSpawned(_ index: Int) -> Bool {
        runtime.clients.indices.contains(index) && runtime.clients[index].isSpawned
    }

    /// WinQuake's one `rand()`, which the host, client and server share. The host lends it to
    /// the server for each frame.
    public var random: HexenRandomGenerator {
        get { machine.random }
        set { machine.random = newValue }
    }

    /// The console variables as the level sees them, including changes made by HexenC's `cvar_set`.
    public var consoleVariables: [String: String] { runtime.levelBuiltins.consoleVariables }

    /// Takes the host's console variables: every name the level knows gets the host's value.
    public mutating func updateConsoleVariables(_ assignments: [String: String]) {
        var changed = false
        for (name, value) in assignments where runtime.levelBuiltins.consoleVariables[name].map({ $0 != value }) == true
        {
            runtime.levelBuiltins.consoleVariables[name] = value
            changed = true
        }
        if changed { runtime.settings = ServerSettings(runtime.levelBuiltins.consoleVariables) }
    }

    /// Console text HexenC queued for the host (`localcmd`, and the `changelevel` builtin), once.
    public mutating func takeHostCommands() -> String {
        defer { runtime.hostCommands = "" }
        return runtime.hostCommands
    }

    /// What the server printed to the console since the last call.
    public mutating func takeConsoleOutput() -> String {
        defer { runtime.consoleOutput = "" }
        return runtime.consoleOutput
    }

    /// Whether to record the entities the first player touches, for route checks.
    public var recordsPlayerTouches: Bool {
        get { runtime.recordsPlayerTouches }
        set { runtime.recordsPlayerTouches = newValue }
    }

    /// The entities the first player touched this level, first touch only, in order.
    public var playerTouches: [EntityID] { runtime.playerTouches }
}

/// What the scripted checks read of a player: where it stands and every numeric field that
/// `svc_update_inv` sends (health, mana, level, inventory counts and the rest).
public struct PlayerStatus: Sendable, Equatable {
    public var origin: SIMD3<Float>
    public var values: [StatusField: Float]

    public var health: Float { values[.health] ?? 0 }
}

extension GameServer {
    public func status(of entity: EntityID) -> PlayerStatus {
        let fields = runtime.fields
        let entities = machine.entities
        return PlayerStatus(
            origin: entities[entity, fields.origin],
            values: runtime.statusFields.numbers.mapValues { entities[entity, $0] })
    }

    /// The entity's `classname`, or the empty string when it has none.
    public func className(of entity: EntityID) -> String {
        (try? machine.strings.string(machine.entities[entity, runtime.fields.className])) ?? ""
    }
}
