// SPDX-License-Identifier: GPL-2.0-or-later
import HexenFoundation

/// The music a map's world entity names: its `MIDI` and `CD` keys (`sv.midi_name`, `sv.cd_track`).
public struct LevelMusic: Sendable, Equatable {
    public var midiName = ""
    public var cdTrack: UInt8 = 0

    public init() {}
}

/// A level after its entities spawned and before its first physics frame: what Raven's
/// `SV_SpawnServer` has built when `ED_LoadFromFile` returns.
public struct SpawnedLevel: Sendable {
    /// One entity whose spawn function ran, in the order they ran.
    public struct Entity: Equatable, Sendable {
        public let id: EntityID
        public let className: String
    }

    public var machine: VirtualMachine
    public let entities: [Entity]
    /// Index 0 is the empty name, 1 the map, then its submodels and the precached models.
    public let modelPrecache: [String]
    /// Index 0 is the empty name.
    public let soundPrecache: [String]
    /// The light style strings HexenC set, by style number.
    public let lightStyles: [Int: String]
    /// Static entities and ambient sounds for the sign-on message.
    public let signon: [UInt8]
    /// Builtin calls and pointer stores, when the spawner recorded them.
    public let trace: [String]?
    public let consoleVariables: [String: String]
    public let music: LevelMusic

    init(machine: VirtualMachine, entities: [Entity], music: LevelMusic, builtins: LevelBuiltins) {
        self.machine = machine
        self.entities = entities
        self.music = music
        modelPrecache = builtins.modelPrecache
        soundPrecache = builtins.soundPrecache
        lightStyles = builtins.lightStyles.compactMapValues { try? machine.strings.string($0) }
        signon = builtins.signon.bytes
        trace = builtins.trace
        consoleVariables = builtins.consoleVariables
    }
}
