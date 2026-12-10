// SPDX-License-Identifier: GPL-2.0-or-later
// Follows Raven's SV_PHYS.C (SV_PushRotate, live under QUAKE2RJ): a pusher that turns as well as
// moves. Every rider is pushed by the same vector up to twelve times while the origin is wound
// back by a different one each try; the port keeps that, and the yaw-only turn, exactly.
import HexenFoundation
import HexenVM

extension ServerRuntime {
    /// What a rotating push moves on every rider: the translation, the turn and the turn's axes.
    private struct RotatingMove {
        var move: SIMD3<Float>
        var turn: SIMD3<Float>
        var axes: (forward: SIMD3<Float>, right: SIMD3<Float>, up: SIMD3<Float>)
        var moveTime: Float
    }

    /// `SV_PushRotate`: moves and turns the pusher, carries what rides it or is in its way, and
    /// undoes everything when a rider is stuck, as `SV_PushMove` does.
    mutating func pushRotate(_ pusher: EntityID, for moveTime: Float, machine: inout VirtualMachine)
        throws(VirtualMachineError.Fault)
    {
        let turn = machine.entities[pusher, fields.angularVelocity] * moveTime
        let move = machine.entities[pusher, fields.velocity] * moveTime
        let minimum = machine.entities[pusher, fields.absoluteMinimum] + move
        let maximum = machine.entities[pusher, fields.absoluteMaximum] + move
        // C builds the axes from `vec3_origin - amove`, which gives +0 where `-amove` would give -0.
        let rotating = RotatingMove(
            move: move, turn: turn, axes: CMath.angleVectors(SIMD3<Float>.zero - turn), moveTime: moveTime)
        let pusherOrigin = machine.entities[pusher, fields.origin]
        let pusherAngles = machine.entities[pusher, fields.angles]
        machine.entities[pusher, fields.origin] = pusherOrigin + move
        machine.entities[pusher, fields.angles] = pusherAngles + turn
        machine.entities[pusher, fields.localTime] += moveTime
        try link(pusher, touchingTriggers: false, machine: &machine)

        var moved: [(entity: EntityID, origin: SIMD3<Float>)] = []
        var index = 1
        while index < machine.entities.count {
            let check = EntityID(index)
            index += 1
            guard try isPushed(check, by: pusher, within: minimum, maximum, rotating: true, machine: machine) else {
                continue
            }
            if machine.entities.moveType(check, fields) != .walk { liftOffGround(check, entities: &machine.entities) }
            let checkOrigin = machine.entities[check, fields.origin]
            moved.append((check, checkOrigin))
            guard try turnBlocks(check, with: rotating, pusher: pusher, machine: &machine) else { continue }
            machine.entities[check, fields.origin] = checkOrigin
            try link(check, touchingTriggers: true, machine: &machine)
            machine.entities[pusher, fields.origin] = pusherOrigin
            machine.entities[pusher, fields.angles] = pusherAngles
            try undoRotation(
                of: pusher, to: pusherOrigin, with: rotating, blockedBy: check, moved: moved, machine: &machine)
            return
        }
    }

    /// Clears `FL_ONGROUND`: a rider that does not walk is carried off whatever it stood on.
    private func liftOffGround(_ check: EntityID, entities: inout EntityStore) {
        var flags = entities.flags(check, fields)
        flags.remove(.onGround)
        entities.setFlags(flags, of: check, fields)
    }

    /// Tells the pusher it was blocked and puts every rider it already moved back where it was,
    /// turned back by the yaw it was given.
    private mutating func undoRotation(
        of pusher: EntityID, to pusherOrigin: SIMD3<Float>, with rotating: RotatingMove, blockedBy check: EntityID,
        moved: [(entity: EntityID, origin: SIMD3<Float>)], machine: inout VirtualMachine
    ) throws(VirtualMachineError.Fault) {
        try undoPush(
            pusher, to: pusherOrigin, for: rotating.moveTime, blockedBy: check, moved: [], machine: &machine)
        for entry in moved {
            machine.entities[entry.entity, fields.origin] = entry.origin
            machine.entities[entry.entity, fields.angles].y -= rotating.turn.y
            try link(entry.entity, touchingTriggers: false, machine: &machine)
        }
    }

    /// Carries `check` round with the pusher and says whether it is still stuck, which blocks the
    /// turn. A point entity never blocks, and a corpse is crushed flat instead.
    private mutating func turnBlocks(
        _ check: EntityID, with rotating: RotatingMove, pusher: EntityID, machine: inout VirtualMachine
    ) throws(VirtualMachineError.Fault) -> Bool {
        let stuck = try tryTurns(check, with: rotating, pusher: pusher, machine: &machine)
        guard stuck else { return false }
        if machine.entities[check, fields.minimum].x == machine.entities[check, fields.maximum].x { return false }
        if [.notSolid, .trigger].contains(machine.entities.solid(check, fields)) {
            var minimumBounds = machine.entities[check, fields.minimum]
            minimumBounds.x = 0
            minimumBounds.y = 0
            machine.entities[check, fields.minimum] = minimumBounds
            machine.entities[check, fields.maximum] = minimumBounds
            return false
        }
        return true
    }

    /// The thirteen tries of `SV_PushRotate`, literally: each winds the origin back by the last
    /// try's `testmove` (except before tries 0 and 4) and then pushes by `move3` again, never by
    /// `testmove`. Returns whether the entity is still stuck after the last try.
    private mutating func tryTurns(
        _ check: EntityID, with rotating: RotatingMove, pusher: EntityID, machine: inout VirtualMachine
    ) throws(VirtualMachineError.Fault) -> Bool {
        let move = rotating.move
        // C adds and then subtracts `move` around reading the centre, so the origin's low bits can change.
        machine.entities[check, fields.origin] = (machine.entities[check, fields.origin] + move) - move
        let centre =
            (machine.entities[check, fields.absoluteMinimum] + machine.entities[check, fields.absoluteMaximum]) / 2
        var offset = centre - machine.entities[pusher, fields.origin]
        let (forward, right, up) = rotating.axes
        let turned = SIMD3(CMath.dot(offset, forward), -CMath.dot(offset, right), CMath.dot(offset, up))
        let fullMove = move + (turned - offset)

        var testMove = SIMD3<Float>.zero
        var stuck = false
        for attempt in 0..<13 {
            if attempt != 0 && attempt != 4 { machine.entities[check, fields.origin] -= testMove }
            testMove = Self.testMove(for: attempt, fullMove: fullMove, offset: &offset, moveTime: rotating.moveTime)
            if attempt != 3 {
                machine.entities[pusher, fields.solid] = Float(SolidKind.notSolid.rawValue)
                _ = try pushEntity(check, by: fullMove, machine: &machine)
                machine.entities[check, fields.angles].y += rotating.turn.y
                machine.entities[pusher, fields.solid] = Float(SolidKind.bsp.rawValue)
            }
            stuck = try world.isStuck(check, in: machine.entities)
            if !stuck { break }
        }
        return stuck
    }

    /// The `testmove` each try of `SV_PushRotate` records. Try 8 scales the centre offset in
    /// place by the move time, and tries 9 to 12 read the scaled offset.
    private static func testMove(
        for attempt: Int, fullMove: SIMD3<Float>, offset: inout SIMD3<Float>, moveTime: Float
    ) -> SIMD3<Float> {
        let m = fullMove
        switch attempt {
        case 0: return m
        case 1: return SIMD3(m.x, m.y, 0)
        case 2: return SIMD3(0, 0, m.z)
        case 3: return .zero
        case 4: return SIMD3(m.x * -1, m.y * -1, m.z)
        case 5: return SIMD3(m.x, m.y, m.z * -1)
        case 6: return SIMD3(m.x * -1, m.y * -1, m.z * -1)
        case 7: return m * 2
        case 8:
            offset *= moveTime
            return offset
        case 9: return SIMD3(0, 0, offset.z * 3)
        case 10: return SIMD3(offset.x * 2, offset.y * 2, 0)
        case 11: return SIMD3(offset.x * -2, offset.y * -2, offset.z)
        default: return SIMD3(offset.x, offset.y, offset.z * -3)
        }
    }
}
