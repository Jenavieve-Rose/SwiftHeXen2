// SPDX-License-Identifier: GPL-2.0-or-later
// Follows Raven's PR_CMDS.C (PF_traceline, PF_droptofloor, PF_pointcontents, PF_Remove,
// PF_makestatic, PF_Spawn_temp) and WORLD.C (SV_LinkEdict, SV_UnlinkEdict).
import HexenAssets
import HexenFoundation
import HexenVM

/// Runs a level's spawn functions with the level builtins and HeXen II's collision, and nothing
/// else of the server: what `ED_LoadFromFile` can reach before the first frame.
///
/// Spawn functions link entities, trace lines, drop items to the floor and test what is under a
/// point, so the world they see must be the one Raven's engine builds. Messages to clients cannot
/// happen yet; `sound` is checked and otherwise has no effect on the level. Builtins that only
/// run once the level does (walking, aiming, finding clients) report `builtinUnavailable`.
public struct SpawnHost: LevelBuiltinHost {
    public var levelBuiltins: LevelBuiltins
    var world: CollisionWorld
    private let traces: TraceGlobals
    private let groundEntity: EntityField<EntityID>
    private let selfEntity: GlobalVariable<EntityID>

    /// The `trace_*` globals PF_traceline fills.
    private struct TraceGlobals {
        let allSolid: GlobalVariable<Float>, startSolid: GlobalVariable<Float>, fraction: GlobalVariable<Float>
        let inWater: GlobalVariable<Float>, inOpen: GlobalVariable<Float>, end: GlobalVariable<SIMD3<Float>>
        let normal: GlobalVariable<SIMD3<Float>>, distance: GlobalVariable<Float>, entity: GlobalVariable<EntityID>

        init(_ program: HexenProgram) throws(VirtualMachineError.Fault) {
            allSolid = try program.global("trace_allsolid")
            startSolid = try program.global("trace_startsolid")
            fraction = try program.global("trace_fraction")
            inWater = try program.global("trace_inwater")
            inOpen = try program.global("trace_inopen")
            end = try program.global("trace_endpos")
            normal = try program.global("trace_plane_normal")
            distance = try program.global("trace_plane_dist")
            entity = try program.global("trace_ent")
        }
    }

    public init(levelBuiltins: LevelBuiltins, map: BSPMap, program: HexenProgram) throws(VirtualMachineError.Fault) {
        self.levelBuiltins = levelBuiltins
        world = CollisionWorld(map: map, fields: try CollisionFields(program))
        traces = try TraceGlobals(program)
        groundEntity = try program.field("groundentity")
        selfEntity = try program.global("self")
    }

    public mutating func call(_ builtin: Builtin, machine: inout VirtualMachine) throws(VirtualMachineError.Fault) {
        levelBuiltins.recordCall(builtin)
        switch builtin {
        case .setOrigin, .setModel, .setSize, .setPuzzleModel:
            let entity = try machine.entities.validated(machine.globals.argument(0))
            try levelBuiltins.perform(builtin, machine: &machine)
            world.link(entity, in: &machine.entities)
        case .remove:
            // PF_Remove refuses the world and the clients; ED_Free unlinks what it frees.
            let entity = try machine.entities.validated(machine.globals.argument(0))
            try machine.performOwnBuiltin(builtin)
            if machine.entities.isFree(entity) { world.unlink(entity) }
        case .spawnTemporary:
            // ED_Alloc_Temp may take back a temporary edict still in use, through ED_Free.
            try machine.performOwnBuiltin(builtin)
            world.unlink(try machine.entities.validated(machine.globals.returnValue(as: EntityID.self)))
        case .makeStatic:
            let entity = try machine.entities.validated(machine.globals.argument(0))
            try levelBuiltins.perform(builtin, machine: &machine)
            world.unlink(entity)
        case .traceLine: try traceLine(machine: &machine)
        case .dropToFloor: try dropToFloor(machine: &machine)
        case .pointContents:
            let contents = world.pointContents(at: machine.globals.argument(0))
            machine.globals.setReturnValue(Float(contents.rawValue))
        default:
            try levelBuiltins.perform(builtin, machine: &machine)
        }
    }

    public mutating func didStore(_ opcode: Opcode, entity: EntityID, fieldOffset: Int, machine: VirtualMachine) {
        levelBuiltins.didStore(opcode, entity: entity, fieldOffset: fieldOffset, machine: machine)
    }

    /// PF_traceline. HeXen II clears the passing entity's `hull` for the trace, so a line always
    /// uses the point hull even for an entity that chose a bigger one, then puts it back.
    private mutating func traceLine(machine: inout VirtualMachine) throws(VirtualMachineError.Fault) {
        let kind = MoveKind(rawValue: machine.globals.argument(2, as: Float.self).truncatedToInt32) ?? .normal
        let passing = try machine.entities.validated(machine.globals.argument(3))
        let savedHull = world.fields.hull.map { machine.entities[passing, $0] }
        if let hull = world.fields.hull { machine.entities[passing, hull] = 0 }
        let trace = try world.move(
            from: machine.globals.argument(0), minimum: .zero, maximum: .zero, to: machine.globals.argument(1),
            kind: kind, passing: passing, in: machine.entities)
        if let hull = world.fields.hull, let savedHull { machine.entities[passing, hull] = savedHull }
        machine.globals[traces.allSolid] = trace.allSolid ? 1 : 0
        machine.globals[traces.startSolid] = trace.startSolid ? 1 : 0
        machine.globals[traces.fraction] = trace.fraction
        machine.globals[traces.inWater] = trace.inWater ? 1 : 0
        machine.globals[traces.inOpen] = trace.inOpen ? 1 : 0
        machine.globals[traces.end] = trace.endPosition
        machine.globals[traces.normal] = trace.planeNormal
        machine.globals[traces.distance] = trace.planeDistance
        machine.globals[traces.entity] = trace.entity ?? .world
    }

    /// PF_droptofloor: moves `self` down up to 256 units onto whatever is below. Returns 0 when
    /// nothing is in reach or `self` starts inside something.
    private mutating func dropToFloor(machine: inout VirtualMachine) throws(VirtualMachineError.Fault) {
        let fields = world.fields
        let entity = try machine.entities.validated(machine.globals[selfEntity])
        let origin = machine.entities[entity, fields.origin]
        let trace = try world.move(
            from: origin, minimum: machine.entities[entity, fields.minimum],
            maximum: machine.entities[entity, fields.maximum], to: origin - SIMD3(0, 0, 256), kind: .normal,
            passing: entity, in: machine.entities)
        guard trace.fraction != 1, !trace.allSolid else { return machine.globals.setReturnValue(Float(0)) }
        machine.entities[entity, fields.origin] = trace.endPosition
        world.link(entity, in: &machine.entities)
        var flags = machine.entities.flags(entity, fields)
        flags.insert(.onGround)
        machine.entities[entity, fields.flags] = Float(flags.rawValue)
        machine.entities[entity, groundEntity] = trace.entity ?? .world
        machine.globals.setReturnValue(Float(1))
    }
}
