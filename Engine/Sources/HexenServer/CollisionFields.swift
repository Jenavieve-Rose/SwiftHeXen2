// SPDX-License-Identifier: GPL-2.0-or-later
// Names follow Raven's PROGDEFS.H (entvars_t); WORLD.C reads these fields.
import HexenFoundation
import HexenVM

/// The entity fields collision reads and writes, resolved by name when a level starts.
///
/// Spawning a level needs collision before the rest of the server exists, so these are kept
/// apart from `ServerFields`.
struct CollisionFields: Sendable {
    typealias Number = EntityField<Float>
    typealias Vector = EntityField<SIMD3<Float>>

    let modelIndex: Number, absoluteMinimum: Vector, absoluteMaximum: Vector, moveType: Number, solid: Number
    let origin: Vector, angles: Vector, minimum: Vector, maximum: Vector, size: Vector, flags: Number
    let owner: EntityField<EntityID>, spawnFlags: Number
    /// The clip hull an entity asks for, plus one (`hull`); zero chooses by size. Optional only for
    /// the Quake-shaped programs the seeded server tests still build.
    let hull: Number?

    init(_ program: HexenProgram) throws(VirtualMachineError.Fault) {
        modelIndex = try program.field("modelindex")
        absoluteMinimum = try program.field("absmin")
        absoluteMaximum = try program.field("absmax")
        moveType = try program.field("movetype")
        solid = try program.field("solid")
        origin = try program.field("origin")
        angles = try program.field("angles")
        minimum = try program.field("mins")
        maximum = try program.field("maxs")
        size = try program.field("size")
        flags = try program.field("flags")
        owner = try program.field("owner")
        spawnFlags = try program.field("spawnflags")
        hull = try? program.field("hull")
    }
}

extension EntityStore {
    func solid(_ entity: EntityID, _ fields: CollisionFields) -> SolidKind? {
        Int32(exactly: self[entity, fields.solid]).flatMap(SolidKind.init(rawValue:))
    }

    func moveType(_ entity: EntityID, _ fields: CollisionFields) -> MoveType? {
        Int32(exactly: self[entity, fields.moveType]).flatMap(MoveType.init(rawValue:))
    }

    func flags(_ entity: EntityID, _ fields: CollisionFields) -> EntityFlags {
        EntityFlags(rawValue: self[entity, fields.flags].truncatedToInt32)
    }
}
