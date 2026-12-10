// SPDX-License-Identifier: GPL-2.0-or-later
// Follows Raven's Pr_cmds.c (PF_aim).
import HexenFoundation
import HexenVM

extension ServerRuntime {
    /// PF_aim `(ent, shot_org, speed)`: the direction to fire from `shot_org`. It keeps
    /// `v_forward` when that already hits a target, else it bends toward the target nearest the line
    /// within `sv_aim`, aimed at the middle of its height. The traces run with `ent`'s hull cleared;
    /// the speed is unused.
    mutating func aim(machine: inout VirtualMachine) throws(VirtualMachineError.Fault) {
        let shooter = try machine.entities.validated(machine.globals.argument(0))
        let shotOrigin: SIMD3<Float> = machine.globals.argument(1)
        let forward = machine.globals[globals.forward]
        var start = shotOrigin
        start.z += 20
        let straight = try pointTrace(
            from: start, to: CMath.multiplyAdd(start, 2048, forward), passing: shooter, machine: &machine)
        let entities = machine.entities
        if let hit = straight.entity, entities[hit, fields.takeDamage] == DamageKind.yes.rawValue,
            !isTeammate(shooter, hit, in: entities)
        {
            return machine.globals.setReturnValue(forward)
        }
        var bestDistance = settings[.aim]
        var best: EntityID?
        for index in 1..<entities.count {
            let check = EntityID(index)
            guard entities[check, fields.takeDamage] == DamageKind.yes.rawValue, check != shooter,
                !isTeammate(shooter, check, in: entities)
            else { continue }
            let origin = entities[check, fields.origin]
            let middle = entities[check, fields.minimum] + entities[check, fields.maximum]
            var end = SIMD3<Float>.zero
            for axis in 0..<3 { end[axis] = Float(Double(origin[axis]) + 0.5 * Double(middle[axis])) }
            let distance = CMath.dot(CMath.normalized(end - start), forward)
            guard distance >= bestDistance else { continue }  // Too far to turn.
            if try pointTrace(from: start, to: end, passing: shooter, machine: &machine).entity == check {
                bestDistance = distance
                best = check
            }
        }
        guard let best else { return machine.globals.setReturnValue(forward) }
        var target = machine.entities[best, fields.origin]
        target.z = Float(Double(target.z) + 0.5 * Double(machine.entities[best, fields.maximum].z))
        let direction = target - shotOrigin
        var end = forward * CMath.dot(direction, forward)
        end.z = direction.z
        machine.globals.setReturnValue(CMath.normalized(end))
    }

    /// A point trace with the shooter's `hull` cleared, as PF_aim saves and restores it.
    private func pointTrace(
        from start: SIMD3<Float>, to end: SIMD3<Float>, passing shooter: EntityID, machine: inout VirtualMachine
    ) throws(VirtualMachineError.Fault) -> TraceResult {
        let savedHull = machine.entities[shooter, fields.hull]
        machine.entities[shooter, fields.hull] = 0
        defer { machine.entities[shooter, fields.hull] = savedHull }
        return try world.move(
            from: start, minimum: .zero, maximum: .zero, to: end, kind: .normal, passing: shooter, in: machine.entities)
    }

    /// Whether teamplay keeps `shooter` from aiming at `target`.
    private func isTeammate(_ shooter: EntityID, _ target: EntityID, in entities: EntityStore) -> Bool {
        let team = entities[shooter, fields.team]
        return settings[.teamplay] != 0 && team > 0 && team == entities[target, fields.team]
    }
}
