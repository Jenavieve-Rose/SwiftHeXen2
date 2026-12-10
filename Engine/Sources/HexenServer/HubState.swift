// SPDX-License-Identifier: GPL-2.0-or-later
// What Raven's Host_cmd.c (SaveGamestate, LoadGamestate) keeps in the temporary folder as
// `<level>.gip` and `clients.gip`. Phase 6 holds it in memory; Phase 8 gives it files.
import HexenVM

/// The levels of the current hub as they were left, and the players carried between them.
/// The edicts are kept as the text ED_Write gives (floats as `%f`), so a level comes back with
/// the same rounding Raven's files give it.
public struct HubState: Sendable, Equatable {
    /// One edict's `ED_Write` block and its number.
    public struct SavedEntity: Sendable, Equatable {
        public var number: Int
        public var text: [UInt8]
    }

    /// `<level>.gip`: a level as `changelevel2` left it.
    public struct Level: Sendable, Equatable {
        /// `skill`, read back as a float (`%f` then `fscanf`).
        public var skill: Float
        public var levelName: String
        /// `sv.time`, written with `%f` and read into a float.
        public var time: Float
        /// The 64 light styles; a style without a pattern is saved as `m`.
        public var lightStyles: [[UInt8]]
        /// SV_SaveEffects: the effect slots.
        public var effects: [EffectSlot?]
        public var globalsText: [UInt8]
        public var entities: [SavedEntity]
    }

    /// The levels left by `changelevel2`, by name.
    public var levels: [String: Level] = [:]
    /// `clients.gip`: each active player's edict, written when a level is entered.
    public var clients: [SavedEntity]?
    /// `old_time`: `sv.time` when the last `changelevel2` left its level.
    public var previousTime: Double = 0

    public init() {}

    /// CL_RemoveGIPFiles: a new game, or a disconnect, forgets the hub.
    public mutating func removeAll() {
        levels = [:]
        clients = nil
    }
}
