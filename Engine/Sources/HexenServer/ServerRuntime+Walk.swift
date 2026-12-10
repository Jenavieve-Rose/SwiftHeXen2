// SPDX-License-Identifier: GPL-2.0-or-later
// Follows Raven's SV_PHYS.C (SV_Physics_Client, SV_FlyExtras, SV_CheckStuck, SV_CheckWater,
// SV_WallFriction, SV_TryUnstick).
import HexenAssets
import HexenFoundation
import HexenVM

extension ServerRuntime {
    /// `SV_Physics_Client`: `PlayerPreThink`, the player's movement, then `PlayerPostThink`.
    mutating func runClientPhysics(_ entity: EntityID, machine: inout VirtualMachine) throws(VirtualMachineError.Fault)
    {
        guard clients[entity.index - 1].isActive else { return }  // Unconnected slot.
        setTime(&machine)
        machine.globals[globals.selfEntity] = entity
        try run(machine.globals[globals.playerPreThink], machine: &machine)
        checkVelocity(entity, machine: &machine)
        switch machine.entities.moveType(entity, fields) {
        case MoveType.none?:
            guard try runThink(entity, machine: &machine) else { return }
        case .walk:
            guard try runThink(entity, machine: &machine) else { return }
            if !checkWater(entity, machine: &machine)
                && !machine.entities.flags(entity, fields).contains(.waterJump)
            {
                addGravity(entity, machine: &machine)
            }
            try checkStuck(entity, machine: &machine)
            try walkMove(entity, machine: &machine)
        case .toss, .bounce:
            try runToss(entity, machine: &machine)
        case .fly, .swim:
            guard try runThink(entity, machine: &machine) else { return }
            _ = checkWater(entity, machine: &machine)
            try flyMove(entity, time: Float(frameTime), machine: &machine)
            flyExtras(entity, entities: &machine.entities)
        case .noClip:
            guard try runThink(entity, machine: &machine) else { return }
            machine.entities[entity, fields.origin] = CMath.multiplyAdd(
                machine.entities[entity, fields.origin], Float(frameTime), machine.entities[entity, fields.velocity])
        default:
            throw .programError(
                "SV_Physics_client: bad movetype \(machine.entities[entity, fields.moveType].truncatedToInt32)")
        }
        try link(entity, touchingTriggers: true, machine: &machine)  // Call standard client pre-think.
        setTime(&machine)
        machine.globals[globals.selfEntity] = entity
        try run(machine.globals[globals.playerPostThink], machine: &machine)
    }

    /// `SV_FlyExtras`: a flying player stays on the ground for jumping and bobs gently while it holds its
    /// height; climbing or sinking slows by a tenth each frame. Raven reads that tenth from `sv_player`, the
    /// client whose move ran last, not from the entity flying.
    private func flyExtras(_ entity: EntityID, entities: inout EntityStore) {
        let hoverStep: Float = 0.4
        var flags = entities.flags(entity, fields)
        flags.insert(.onGround)
        entities.setFlags(flags, of: entity, fields)
        var climb = entities[entity, fields.velocity].z
        if climb <= 6 && climb >= -6 {
            climb += entities[entity, fields.hoverHeight]
            if climb >= 6 {
                entities[entity, fields.hoverHeight] = -hoverStep
                climb += entities[entity, fields.hoverHeight]
            } else if climb <= -6 {
                entities[entity, fields.hoverHeight] = hoverStep
                climb += entities[entity, fields.hoverHeight]
            }
        } else {
            climb = Float(Double(climb) - Double(entities[currentPlayer, fields.velocity].z) * 0.1)
        }
        entities[entity, fields.velocity].z = climb
    }

    /// `SV_CheckStuck`: a player stuck in something goes back to its last good origin, or to
    /// the first free spot up to 17 units above.
    private mutating func checkStuck(_ entity: EntityID, machine: inout VirtualMachine) throws(VirtualMachineError
        .Fault)
    {
        guard try world.isStuck(entity, in: machine.entities) else {
            machine.entities[entity, fields.oldOrigin] = machine.entities[entity, fields.origin]
            return
        }
        let origin = machine.entities[entity, fields.origin]
        machine.entities[entity, fields.origin] = machine.entities[entity, fields.oldOrigin]
        if try !world.isStuck(entity, in: machine.entities) {
            try link(entity, touchingTriggers: true, machine: &machine)
            return
        }
        for rise in 0..<18 {
            for x in -1...1 {
                for y in -1...1 {
                    machine.entities[entity, fields.origin] = origin + SIMD3(Float(x), Float(y), Float(rise))
                    if try !world.isStuck(entity, in: machine.entities) {
                        try link(entity, touchingTriggers: true, machine: &machine)
                        return
                    }
                }
            }
        }
        machine.entities[entity, fields.origin] = origin
        print("player is stuck.\n")
    }

    /// `SV_CheckWater`: sets `waterlevel` from how much of the entity is under water: 1 for the
    /// feet, 2 for the waist and 3 for the eyes. Returns whether the waist is under.
    mutating func checkWater(_ entity: EntityID, machine: inout VirtualMachine) -> Bool {
        let origin = machine.entities[entity, fields.origin]
        let minimum = machine.entities[entity, fields.minimum]
        let maximum = machine.entities[entity, fields.maximum]
        var level: Float = 0
        var type = BSPContents.empty
        let feet = world.pointContents(at: SIMD3(origin.x, origin.y, origin.z + minimum.z + 1))
        if feet.rawValue <= BSPContents.water.rawValue {
            type = feet
            level = 1
            let waist = Float(Double(origin.z) + Double(minimum.z + maximum.z) * 0.5)
            if world.pointContents(at: SIMD3(origin.x, origin.y, waist)).rawValue <= BSPContents.water.rawValue {
                level = 2
                let eyes = origin.z + machine.entities[entity, fields.viewOffset].z
                if world.pointContents(at: SIMD3(origin.x, origin.y, eyes)).rawValue <= BSPContents.water.rawValue {
                    level = 3
                }
            }
        }
        machine.entities[entity, fields.waterLevel] = level
        machine.entities[entity, fields.waterType] = Float(type.rawValue)
        return level > 1
    }

    /// `SV_WallFriction`: running into a wall head-on slows the slide along it.
    func wallFriction(_ entity: EntityID, trace: TraceResult, entities: inout EntityStore) {
        let forward = CMath.angleVectors(entities[entity, fields.viewAngle]).forward
        let facing = Float(Double(CMath.dot(trace.planeNormal, forward)) + 0.5)
        guard facing < 0 else { return }
        let velocity = entities[entity, fields.velocity]
        let side = velocity - trace.planeNormal * CMath.dot(trace.planeNormal, velocity)
        entities[entity, fields.velocity].x = side.x * (1 + facing)
        entities[entity, fields.velocity].y = side.y * (1 + facing)
    }

    /// `SV_TryUnstick`: nudges a player caught on an edge 2 units each way until a move gets
    /// more than 4 units away.
    mutating func tryUnstick(
        _ entity: EntityID, oldVelocity: SIMD3<Float>, machine: inout VirtualMachine
    ) throws(VirtualMachineError.Fault) -> FlyMoveResult {
        let origin = machine.entities[entity, fields.origin]
        let nudges: [SIMD2<Float>] = [[2, 0], [0, 2], [-2, 0], [0, -2], [2, 2], [-2, 2], [2, -2], [-2, -2]]
        for nudge in nudges {
            _ = try pushEntity(entity, by: SIMD3(nudge.x, nudge.y, 0), machine: &machine)
            machine.entities[entity, fields.velocity] = SIMD3(oldVelocity.x, oldVelocity.y, 0)
            let result = try flyMove(entity, time: 0.1, machine: &machine)
            let moved = machine.entities[entity, fields.origin]
            if abs(origin.y - moved.y) > 4 || abs(origin.x - moved.x) > 4 { return result }
            machine.entities[entity, fields.origin] = origin  // Go back to the original position.
        }
        machine.entities[entity, fields.velocity] = .zero
        return FlyMoveResult(blocked: .cornered)
    }
}
