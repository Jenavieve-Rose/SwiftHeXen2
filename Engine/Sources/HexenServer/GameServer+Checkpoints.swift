// SPDX-License-Identifier: GPL-2.0-or-later
// What the scripted checks read of a level and write into it, as the C reference's captures read `sv`, `progs`
// and `entvars_t` (Reference/capture_campaign.c, capture_play.c, capture_hud.c).
import HexenFoundation
import HexenVM

extension GameServer {
    /// The level-wide facts of a campaign checkpoint (Reference/capture_campaign.c).
    public struct CheckpointFacts: Sendable, Equatable {
        /// `current_skill`.
        public var skill: Int
        /// `progs->numstatements`: which program the level runs.
        public var statements: Int
        /// `sv.num_edicts`.
        public var edicts: Int
        /// The names in `sv.model_precache` and `sv.sound_precache`, the empty first one included.
        public var models: Int
        public var sounds: Int
        /// `sv.signon.cursize`.
        public var signOnBytes: Int
    }

    public var checkpointFacts: CheckpointFacts {
        CheckpointFacts(
            skill: runtime.skill, statements: machine.program.statements.count, edicts: machine.entities.count,
            models: runtime.levelBuiltins.modelPrecache.count, sounds: runtime.levelBuiltins.soundPrecache.count,
            signOnBytes: runtime.levelBuiltins.signon.bytes.count)
    }

    public func isFree(_ entity: EntityID) -> Bool { machine.entities.isFree(entity) }

    /// An entity's number or vector field by name, as the C capture reads `entvars_t`; zero when the
    /// program has no such field.
    public func entityValue(_ name: String, of entity: EntityID) -> SIMD3<Float> {
        guard let definition = machine.program.fieldDefinition(named: name) else { return .zero }
        switch machine.entities.value(of: definition, for: entity) {
        case .float(let value): return SIMD3(value, 0, 0)
        case .vector(let value): return value
        default: return .zero
        }
    }

    /// Sets an entity's number field by name, as the C reference's `hud` capture writes `entvars_t`. Does
    /// nothing when the program has no such number field.
    public mutating func setEntityNumber(_ name: String, of entity: EntityID, to value: Float) {
        guard let definition = machine.program.fieldDefinition(named: name),
            case .float = machine.entities.value(of: definition, for: entity)
        else { return }
        machine.entities.setValue(.float(value), of: definition, for: entity)
    }
}
