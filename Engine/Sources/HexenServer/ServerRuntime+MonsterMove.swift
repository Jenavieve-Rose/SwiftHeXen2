// SPDX-License-Identifier: GPL-2.0-or-later
// Follows Raven's SV_MOVE.C (SV_CheckBottom, set_move_trace, SV_movestep).
import Foundation
import HexenAssets
import HexenFoundation
import HexenVM

/// How `SV_movestep` is asked to move a monster.
struct MonsterStep: Sendable {
    /// Link the monster where it ends, touching triggers.
    var relinks: Bool
    /// `noenemy`: a flier keeps its height instead of rising or sinking toward its enemy, and tries once.
    var ignoresEnemy: Bool
    /// `set_trace`: every trace of the move is written to the `trace_*` globals, for HexenC to read.
    var setsTraceGlobals: Bool
}

extension ServerRuntime {
    /// `SV_CheckBottom`: whether the ground under the box is solid and level enough to stand on:
    /// solid at all four corners, or no corner more than a step below the middle. Raven clears the
    /// monster's `hull` around the point traces, so they always use the point hull (`SV_MOVE.C`).
    func hasGroundBelow(_ entity: EntityID, machine: inout VirtualMachine) throws(VirtualMachineError.Fault) -> Bool {
        let savedHull = world.fields.hull.map { machine.entities[entity, $0] }
        if let hull = world.fields.hull { machine.entities[entity, hull] = 0 }
        defer { if let hull = world.fields.hull, let savedHull { machine.entities[entity, hull] = savedHull } }
        return try hasGroundBelow(entity, entities: machine.entities)
    }

    private func hasGroundBelow(_ entity: EntityID, entities: EntityStore) throws(VirtualMachineError.Fault) -> Bool {
        let origin = entities[entity, fields.origin]
        let minimum = origin + entities[entity, fields.minimum]
        let maximum = origin + entities[entity, fields.maximum]
        // If all of the points under the corners are solid world, don't bother with the tougher checks.
        let corners = [(false, false), (false, true), (true, false), (true, true)].map { useX, useY in
            SIMD2(useX ? maximum.x : minimum.x, useY ? maximum.y : minimum.y)
        }
        let isAllSolid = corners.allSatisfy { corner in
            world.pointContents(at: SIMD3(corner.x, corner.y, minimum.z - 1)) == .solid
        }
        if isAllSolid { return true }
        // Check it for real: the middle must reach ground within two steps.
        let middleX = Float(Double(minimum.x + maximum.x) * 0.5)
        let middleY = Float(Double(minimum.y + maximum.y) * 0.5)
        let bottom = minimum.z - 2 * Self.stepHeight
        func trace(_ x: Float, _ y: Float) throws(VirtualMachineError.Fault) -> TraceResult {
            try world.move(
                from: SIMD3(x, y, minimum.z), minimum: .zero, maximum: .zero, to: SIMD3(x, y, bottom),
                kind: .noMonsters, passing: entity, in: entities)
        }
        let middleTrace = try trace(middleX, middleY)
        guard middleTrace.fraction != 1 else { return false }
        let middle = middleTrace.endPosition.z
        // The corners must be within a step of the middle.
        for corner in corners {
            let cornerTrace = try trace(corner.x, corner.y)
            if cornerTrace.fraction == 1 || middle - cornerTrace.endPosition.z > Self.stepHeight { return false }
        }
        return true
    }

    /// `set_move_trace` and the end of PF_traceline: a trace's result in the `trace_*` globals.
    func setTraceGlobals(_ trace: TraceResult, machine: inout VirtualMachine) {
        machine.globals[globals.traceAllSolid] = trace.allSolid ? 1 : 0
        machine.globals[globals.traceStartSolid] = trace.startSolid ? 1 : 0
        machine.globals[globals.traceFraction] = trace.fraction
        machine.globals[globals.traceInWater] = trace.inWater ? 1 : 0
        machine.globals[globals.traceInOpen] = trace.inOpen ? 1 : 0
        machine.globals[globals.traceEnd] = trace.endPosition
        machine.globals[globals.traceNormal] = trace.planeNormal
        machine.globals[globals.traceDistance] = trace.planeDistance
        machine.globals[globals.traceEntity] = trace.entity ?? .world
    }

    /// `SV_movestep`: tries a monster move. Walkers step up to 18 units and must land on ground;
    /// fliers and swimmers move straight, adjusting height toward their enemy, unless they hunt the
    /// face or keep their height (`FL_HUNTFACE`, `FL_NOZ`), which makes them walk.
    mutating func moveStep(
        _ entity: EntityID, by move: SIMD3<Float>, _ step: MonsterStep, machine: inout VirtualMachine
    ) throws(VirtualMachineError.Fault) -> Bool {
        let oldOrigin = machine.entities[entity, fields.origin]
        let flags = machine.entities.flags(entity, fields)
        if !flags.isDisjoint(with: [.swim, .fly]) && flags.isDisjoint(with: [.noZ, .huntFace]) {
            return try flyStep(entity, by: move, step, machine: &machine)
        }
        guard let trace = try stepDownTrace(entity, to: oldOrigin + move, step, machine: &machine) else {
            return false
        }
        if trace.fraction == 1 {
            // If monster had the ground pulled out, go ahead and fall.
            guard flags.contains(.partialGround) else { return false }  // Walked off an edge.
            machine.entities[entity, fields.origin] = oldOrigin + move
            if step.relinks { try link(entity, touchingTriggers: true, machine: &machine) }
            var updated = machine.entities.flags(entity, fields)
            updated.remove(.onGround)
            machine.entities.setFlags(updated, of: entity, fields)
            return true
        }
        // Check the point is on ground.
        machine.entities[entity, fields.origin] = trace.endPosition
        guard try hasGroundBelow(entity, machine: &machine) else {
            if flags.contains(.partialGround) {
                // Entity had floor mostly pulled out from underneath it and is trying to correct.
                if step.relinks { try link(entity, touchingTriggers: true, machine: &machine) }
                return true
            }
            machine.entities[entity, fields.origin] = oldOrigin
            return false
        }
        var updated = machine.entities.flags(entity, fields)
        updated.remove(.partialGround)
        machine.entities.setFlags(updated, of: entity, fields)
        machine.entities[entity, fields.groundEntity] = trace.entity ?? .world
        if step.relinks { try link(entity, touchingTriggers: true, machine: &machine) }
        return true
    }

    /// The walking half of `SV_movestep`'s trace: pushed down from a step height above `target`.
    /// `nil` when the monster cannot stand there at all.
    private func stepDownTrace(
        _ entity: EntityID, to target: SIMD3<Float>, _ step: MonsterStep, machine: inout VirtualMachine
    ) throws(VirtualMachineError.Fault) -> TraceResult? {
        let minimum = machine.entities[entity, fields.minimum]
        let maximum = machine.entities[entity, fields.maximum]
        var start = target
        start.z += Self.stepHeight
        var end = start
        end.z -= Self.stepHeight * 2
        var trace = try world.move(
            from: start, minimum: minimum, maximum: maximum, to: end, kind: .normal, passing: entity,
            in: machine.entities)
        if step.setsTraceGlobals { setTraceGlobals(trace, machine: &machine) }
        if trace.allSolid { return nil }
        if trace.startSolid {
            start.z -= Self.stepHeight
            trace = try world.move(
                from: start, minimum: minimum, maximum: maximum, to: end, kind: .normal, passing: entity,
                in: machine.entities)
            if step.setsTraceGlobals { setTraceGlobals(trace, machine: &machine) }
            if trace.allSolid || trace.startSolid { return nil }
        }
        return trace
    }

    /// The flying and swimming half of `SV_movestep`: first toward the enemy's height, then level.
    /// A swimmer whose target is out of the water tries the level move only, and fails at once if
    /// that is blocked or ends out of the water.
    private mutating func flyStep(
        _ entity: EntityID, by move: SIMD3<Float>, _ step: MonsterStep, machine: inout VirtualMachine
    ) throws(VirtualMachineError.Fault) -> Bool {
        for attempt in 0..<2 {
            let origin = machine.entities[entity, fields.origin]
            let minimum = machine.entities[entity, fields.minimum]
            let maximum = machine.entities[entity, fields.maximum]
            var target = origin + move
            let enemy = step.ignoresEnemy ? EntityID.world : machine.entities[entity, fields.enemy]
            if attempt == 0 && enemy != .world {
                let height = origin.z - machine.entities[enemy, fields.origin].z
                if height > 40 {
                    target.z -= 8
                } else if height < 30 {
                    target.z += 8
                }
            }
            let isLeavingWater =
                machine.entities.flags(entity, fields).contains(.swim) && world.pointContents(at: target) == .empty
            if isLeavingWater { target.z = origin.z }
            let trace = try world.move(
                from: origin, minimum: minimum, maximum: maximum, to: target, kind: .normal, passing: entity,
                in: machine.entities)
            if step.setsTraceGlobals { setTraceGlobals(trace, machine: &machine) }
            if isLeavingWater && (trace.fraction < 1 || world.pointContents(at: trace.endPosition) == .empty) {
                return false  // A swimmer never leaves the water.
            }
            if trace.fraction == 1 {
                machine.entities[entity, fields.origin] = trace.endPosition
                if step.relinks { try link(entity, touchingTriggers: true, machine: &machine) }
                return true
            }
            if enemy == .world { break }
        }
        return false
    }
}
