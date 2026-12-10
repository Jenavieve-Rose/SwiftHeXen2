// SPDX-License-Identifier: GPL-2.0-or-later
// Follows Raven's SV_MOVE.C (SV_StepDirection, SV_CloseEnough, SV_MoveToGoal).
import Foundation
import HexenFoundation
import HexenVM

extension ServerRuntime {
    /// `SV_StepDirection`: turns toward a yaw and steps along it. A step taken while still
    /// facing more than 45 degrees away is undone, but still counts as a success. A monster with
    /// `FL_SET_TRACE` leaves each trace of the step in the `trace_*` globals.
    mutating func stepDirection(
        _ entity: EntityID, yaw: Float, distance: Float, machine: inout VirtualMachine
    ) throws(VirtualMachineError.Fault) -> Bool {
        machine.entities[entity, fields.idealYaw] = yaw
        try machine.performOwnBuiltin(.changeYaw)
        let radians = Float(Double(yaw) * Double.pi * 2 / 360)
        let move = SIMD3(
            Float(cos(Double(radians)) * Double(distance)), Float(sin(Double(radians)) * Double(distance)), 0)
        let oldOrigin = machine.entities[entity, fields.origin]
        let step = MonsterStep(
            relinks: false, ignoresEnemy: false,
            setsTraceGlobals: machine.entities.flags(entity, fields).contains(.setTrace))
        let moved = try moveStep(entity, by: move, step, machine: &machine)
        if moved {
            let delta = machine.entities[entity, fields.angles].y - machine.entities[entity, fields.idealYaw]
            if delta > 45 && delta < 315 {  // Not turned far enough, so don't take the step.
                machine.entities[entity, fields.origin] = oldOrigin
            }
        }
        try link(entity, touchingTriggers: true, machine: &machine)
        return moved
    }

    /// PF_movetogoal (`SV_MoveToGoal`): steps `self` toward its goal, picking a new direction when
    /// blocked, and now and then at random after a step. Returns 1 when it stepped. Raven always tries
    /// the step first and draws the random number only after a step succeeds.
    mutating func moveToGoal(machine: inout VirtualMachine) throws(VirtualMachineError.Fault) {
        let entity = try machine.entities.validated(machine.globals[globals.selfEntity])
        let goal = machine.entities[entity, fields.goalEntity]
        let distance: Float = machine.globals.argument(0)
        machine.globals[globals.traceNormal] = .zero
        guard !machine.entities.flags(entity, fields).isDisjoint(with: [.onGround, .fly, .swim]) else {
            return machine.globals.setReturnValue(Float(0))
        }
        // If the next step hits the enemy, return immediately.
        if machine.entities[entity, fields.enemy] != .world && isClose(entity, to: goal, within: distance, machine) {
            return machine.globals.setReturnValue(Float(0))
        }
        let yaw = machine.entities[entity, fields.idealYaw]
        guard try stepDirection(entity, yaw: yaw, distance: distance, machine: &machine) else {
            try newChaseDirection(entity, toward: goal, distance: distance, machine: &machine)
            return machine.globals.setReturnValue(Float(0))
        }
        if machine.random.next() & 3 == 1 {
            try newChaseDirection(entity, toward: goal, distance: distance, machine: &machine)
        }
        machine.globals.setReturnValue(Float(1))
    }

    /// `SV_CloseEnough`: whether the goal's box is within `distance` of the entity's on every axis.
    private func isClose(_ entity: EntityID, to goal: EntityID, within distance: Float, _ machine: VirtualMachine)
        -> Bool
    {
        let entities = machine.entities
        for axis in 0..<3 {
            if entities[goal, fields.absoluteMinimum][axis] > entities[entity, fields.absoluteMaximum][axis] + distance
            {
                return false
            }
            if entities[goal, fields.absoluteMaximum][axis] < entities[entity, fields.absoluteMinimum][axis] - distance
            {
                return false
            }
        }
        return true
    }
}
