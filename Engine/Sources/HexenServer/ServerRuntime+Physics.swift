// SPDX-License-Identifier: GPL-2.0-or-later
// Follows Raven's SV_PHYS.C (SV_Physics, SV_CheckVelocity, SV_RunThink, ClipVelocity, SV_AddGravity,
// SV_PushEntity), which keeps WinQuake's sv_phys.c but for move chains, phasing and the new move types. `host_frametime` and `sv.time` are doubles in C, and
// STOP_EPSILON and the 0.7 floor slope are double constants, so those expressions use Double.
import HexenFoundation
import HexenVM

extension ServerRuntime {
    /// `MAX_CLIP_PLANES`: the most surfaces one fly move slides along.
    static let maximumClipPlanes = 5
    /// `STEPSIZE`: the tallest step walking climbs.
    static let stepHeight: Float = 18
    /// A surface steeper than this is a wall; flatter is a floor.
    static let floorNormal = 0.7

    /// `SV_Physics`: `StartFrame`, then every entity's movement in number order, each followed by the
    /// entities chained to it, then the clock.
    mutating func runPhysics(machine: inout VirtualMachine) throws(VirtualMachineError.Fault) {
        machine.globals[globals.selfEntity] = .world
        machine.globals[globals.other] = .world
        setTime(&machine)
        try run(machine.globals[globals.startFrame], machine: &machine)
        var index = 0
        while index < machine.entities.count {
            let entity = EntityID(index)
            index += 1
            guard !machine.entities.isFree(entity) else { continue }
            let chain = machine.entities[entity, fields.moveChain]
            let before = (machine.entities[entity, fields.origin], machine.entities[entity, fields.angles])
            if machine.globals[globals.forceRetouch] != 0 {
                try link(entity, touchingTriggers: true, machine: &machine)
            }
            try runPhysics(of: entity, machine: &machine)
            if chain != .world { try moveChain(of: entity, from: before, first: chain, machine: &machine) }
        }
        if machine.globals[globals.forceRetouch] != 0 { machine.globals[globals.forceRetouch] -= 1 }
        time += frameTime
    }

    /// The move chain of `SV_Physics`: up to ten entities chained from a moved one move by as much, and turn
    /// with it when they ask to. They are not relinked; `chainmoved` runs without the time being set. C reads
    /// the mover even when it freed itself, and `ED_Free` zeroed its origin.
    private mutating func moveChain(
        of entity: EntityID, from before: (origin: SIMD3<Float>, angles: SIMD3<Float>), first: EntityID,
        machine: inout VirtualMachine
    ) throws(VirtualMachineError.Fault) {
        let origin = machine.entities[entity, fields.origin]
        let angles = machine.entities[entity, fields.angles]
        let originMoved = origin != before.origin
        guard originMoved || angles != before.angles else { return }
        let move = origin - before.origin
        let turn = angles - before.angles
        var link = first
        for _ in 0..<10 {
            guard !machine.entities.isFree(link) else { break }
            machine.entities[link, fields.origin] = move + machine.entities[link, fields.origin]
            if machine.entities.flags(link, fields).contains(.moveChainAngle) {
                machine.entities[link, fields.angles] = turn + machine.entities[link, fields.angles]
            }
            let callback = machine.entities[link, fields.chainMoved]
            if originMoved && !callback.isNone {
                machine.globals[globals.selfEntity] = link
                machine.globals[globals.other] = entity
                try run(callback, machine: &machine)
            }
            link = machine.entities[link, fields.moveChain]
            if link == .world { break }
        }
    }

    private mutating func runPhysics(of entity: EntityID, machine: inout VirtualMachine)
        throws(VirtualMachineError.Fault)
    {
        if entity.index > 0 && entity.index <= maxClients {
            return try runClientPhysics(entity, machine: &machine)
        }
        switch machine.entities.moveType(entity, fields) {
        case .push: try runPusher(entity, machine: &machine)
        case MoveType.none?: _ = try runThink(entity, machine: &machine)
        case .noClip: try runNoClip(entity, machine: &machine)
        case .step, .pushPull: try runStep(entity, machine: &machine)
        case .toss, .bounce, .bounceMissile, .fly, .flyMissile, .swim: try runToss(entity, machine: &machine)
        default:
            throw .programError(
                "SV_Physics: bad movetype \(machine.entities[entity, fields.moveType].truncatedToInt32)")
        }
    }

    /// `SV_CheckVelocity`: clear NaNs and clamp each axis to `sv_maxvelocity`.
    mutating func checkVelocity(_ entity: EntityID, machine: inout VirtualMachine) {
        var velocity = machine.entities[entity, fields.velocity]
        var origin = machine.entities[entity, fields.origin]
        let limit = settings[.maximumVelocity]
        for axis in 0..<3 {
            if velocity[axis].isNaN {
                print("Got a NaN velocity on \(className(of: entity, machine: machine))\n")
                velocity[axis] = 0
            }
            if origin[axis].isNaN {
                print("Got a NaN origin on \(className(of: entity, machine: machine))\n")
                origin[axis] = 0
            }
            if velocity[axis] > limit {
                velocity[axis] = limit
            } else if velocity[axis] < -limit {
                velocity[axis] = -limit
            }
        }
        machine.entities[entity, fields.velocity] = velocity
        machine.entities[entity, fields.origin] = origin
    }

    func className(of entity: EntityID, machine: VirtualMachine) -> String {
        (try? machine.strings.string(machine.entities[entity, fields.className])) ?? ""
    }

    /// `SV_RunThink`: runs the think function if it is due by the end of this frame. Returns
    /// whether the entity still exists.
    mutating func runThink(_ entity: EntityID, machine: inout VirtualMachine) throws(VirtualMachineError.Fault) -> Bool
    {
        var thinkTime = machine.entities[entity, fields.nextThink]
        if thinkTime <= 0 || Double(thinkTime) > time + frameTime { return true }
        if Double(thinkTime) < time { thinkTime = Float(time) }  // Never think in the past.
        machine.entities[entity, fields.nextThink] = 0
        machine.globals[globals.time] = thinkTime
        machine.globals[globals.selfEntity] = entity
        machine.globals[globals.other] = .world
        try run(machine.entities[entity, fields.think], machine: &machine)
        return !machine.entities.isFree(entity)
    }

    /// `ClipVelocity`: slides a velocity along a plane. (C also returns whether the plane was
    /// a floor or a wall; every caller ignores it.)
    static func clipVelocity(_ velocity: SIMD3<Float>, normal: SIMD3<Float>, overbounce: Float) -> SIMD3<Float> {
        let backoff = CMath.dot(velocity, normal) * overbounce
        var result = SIMD3<Float>.zero
        for axis in 0..<3 {
            result[axis] = velocity[axis] - normal[axis] * backoff
            if Double(result[axis]) > -0.1 && Double(result[axis]) < 0.1 { result[axis] = 0 }
        }
        return result
    }

    /// `SV_AddGravity`, scaled by the entity's own `gravity` field when it has a nonzero one.
    mutating func addGravity(_ entity: EntityID, machine: inout VirtualMachine) {
        var scale: Float = 1
        if let gravity = fields.gravity, machine.entities[entity, gravity] != 0 {
            scale = machine.entities[entity, gravity]
        }
        let fall = Double(scale * settings[.gravity]) * frameTime
        machine.entities[entity, fields.velocity].z = Float(Double(machine.entities[entity, fields.velocity].z) - fall)
    }

    /// `SV_PushEntity`: moves an entity by `push` without sliding, links it with touches and
    /// runs the impact with whatever stopped it. A bouncing entity stuck in something does not move
    /// at all. A phased entity passes through monsters and walking players, touching each on the way.
    mutating func pushEntity(
        _ entity: EntityID, by push: SIMD3<Float>, machine: inout VirtualMachine
    ) throws(VirtualMachineError.Fault) -> TraceResult {
        let entities = machine.entities
        let origin = entities[entity, fields.origin]
        let moveType = entities.moveType(entity, fields)
        let kind = moveKind(of: entity, moveType: moveType, entities: entities)
        let minimum = entities[entity, fields.minimum]
        let maximum = entities[entity, fields.maximum]
        var trace = try world.move(
            from: origin, minimum: minimum, maximum: maximum, to: origin + push, kind: kind, passing: entity,
            in: entities)
        if entities.solid(entity, fields) != .phase {
            if moveType == .bounce && (trace.allSolid || trace.startSolid) {
                trace.fraction = 0
                return trace
            }
            machine.entities[entity, fields.origin] = trace.endPosition
        } else if let hit = trace.entity,
            entities.flags(hit, fields).contains(.monster) || entities.moveType(hit, fields) == .walk
        {
            let impactPoint = trace.endPosition
            trace = try world.move(
                from: origin, minimum: minimum, maximum: maximum, to: origin + push, kind: .phase, passing: entity,
                in: entities)
            machine.entities[entity, fields.origin] = impactPoint
            try impact(entity, hit, machine: &machine)
            machine.entities[entity, fields.origin] = trace.endPosition
        } else {
            machine.entities[entity, fields.origin] = trace.endPosition
        }
        try link(entity, touchingTriggers: true, machine: &machine)
        if let other = trace.entity { try impact(entity, other, machine: &machine) }
        return trace
    }

    /// The trace kind `SV_PushEntity` moves an entity with: missiles, non-solids, swimmers and the rest.
    private func moveKind(of entity: EntityID, moveType: MoveType?, entities: EntityStore) -> MoveKind {
        if moveType == .flyMissile || moveType == .bounceMissile { return .missile }
        if [.trigger, .notSolid].contains(entities.solid(entity, fields)) { return .noMonsters }
        return moveType == .swim ? .water : .normal
    }
}
