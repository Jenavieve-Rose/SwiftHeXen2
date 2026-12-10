// SPDX-License-Identifier: GPL-2.0-or-later
// The animation instructions follow Raven's PR_EXEC.C (OP_STATE, OP_CSTATE, OP_CWSTATE, OP_THINKTIME);
// the frame builtins follow PR_CMDS.C (PF_AdvanceFrame, PF_RewindFrame, PF_advanceweaponframe).

extension VirtualMachine {
    /// `HX_FRAME_TIME` (QUAKEDEF.H): one server tick. HeXen II animates at 20 frames a second.
    static let frameInterval = 0.05

    /// Which frame field a cycling instruction steps.
    enum AnimatedFrame {
        case model, weapon
    }

    /// `state`: `self.nextthink = time + 0.05; self.frame = a; self.think = b`.
    mutating func performState(frame: Float, think: FunctionReference) throws(VirtualMachineError.Fault) {
        let entity = try selfEntity()
        try scheduleNextFrame(of: entity)
        let frameField = try require(systemFields.frame, "frame")
        // C assigns only a different frame; the test also leaves a -0.0 frame alone when given 0.
        if frame != entities[entity, frameField] { entities[entity, frameField] = frame }
        entities[entity, try require(systemFields.think, "think")] = think
    }

    /// `cycleState` and `cycleWeaponState`: think again with the running function next tick, and
    /// step the frame one toward `last`, wrapping to `first` and setting `cycle_wrapped` past it.
    /// A frame outside the range starts at `first`.
    mutating func performCycle(
        _ animated: AnimatedFrame, first: Float, last: Float
    ) throws(VirtualMachineError.Fault) {
        let entity = try selfEntity()
        try scheduleNextFrame(of: entity)
        entities[entity, try require(systemFields.think, "think")] = FunctionReference(
            index: runningFunctionIndex ?? 0)
        let wrapped = try require(systemGlobals.cycleWrapped, "cycle_wrapped")
        globals[wrapped] = 0
        let field =
            switch animated {
            case .model: try require(systemFields.frame, "frame")
            case .weapon: try require(systemFields.weaponFrame, "weaponframe")
            }
        // C compares the float frame with the range converted to `int`.
        let start = Float(first.truncatedToInt32)
        let end = Float(last.truncatedToInt32)
        // The comparisons are written out as C's are, so a NaN frame steps (to NaN) instead of resetting.
        let frame = entities[entity, field]
        let isIncreasing = start <= end
        let isOutside = isIncreasing ? frame < start || frame > end : frame > start || frame < end
        guard !isOutside else {
            entities[entity, field] = start
            return
        }
        let stepped = isIncreasing ? frame + 1 : frame - 1
        if isIncreasing ? stepped > end : stepped < end {
            globals[wrapped] = 1
            entities[entity, field] = start
        } else {
            entities[entity, field] = stepped
        }
    }

    /// `thinktime entity : delay`: `entity.nextthink = time + delay`, summed in single precision.
    mutating func performThinkTime(entity: EntityID, delay: Float) throws(VirtualMachineError.Fault) {
        let entity = try entities.validated(entity)
        if entity.isWorld && isLevelActive { throw .assignmentToWorld }
        let time = globals[try require(systemGlobals.time, "time")]
        entities[entity, try require(systemFields.nextThink, "nextthink")] = time + delay
    }

    /// The entity `self` names, checked.
    func selfEntity() throws(VirtualMachineError.Fault) -> EntityID {
        try entities.validated(globals[require(systemGlobals.selfEntity, "self")])
    }

    /// `nextthink = time + HX_FRAME_TIME`: a double sum in C, rounded once to float.
    private mutating func scheduleNextFrame(of entity: EntityID) throws(VirtualMachineError.Fault) {
        let time = globals[try require(systemGlobals.time, "time")]
        entities[entity, try require(systemFields.nextThink, "nextthink")] = Float(Double(time) + Self.frameInterval)
    }

    /// What `AdvanceFrame` and `RewindFrame` return. A frame outside the range restarts and
    /// reports `stepped`, as an ordinary step does.
    enum FrameStep: Float {
        case stepped = 0
        case wrapped = 1
        case reachedLast = 2
    }

    /// What `advanceweaponframe` returns: PR_CMDS.C's `WF_*` values.
    enum WeaponFrameStep: Float {
        case stepped = 0
        case started = 1
        case wrapped = 2
        case reachedLast = 3
    }

    /// PF_AdvanceFrame and PF_RewindFrame step `self.frame` toward the second argument;
    /// PF_advanceweaponframe steps `self.weaponframe` in whichever direction the range runs.
    mutating func performFrameStep(_ builtin: Builtin) throws(VirtualMachineError.Fault) {
        let entity = try selfEntity()
        let start = globals.argument(0, as: Float.self)
        let end = globals.argument(1, as: Float.self)
        if builtin == .advanceWeaponFrame {
            let field = try require(systemFields.weaponFrame, "weaponframe")
            var frame = entities[entity, field]
            let step = Self.stepWeaponFrame(&frame, from: start, to: end)
            entities[entity, field] = frame
            globals.setReturnValue(step.rawValue)
        } else {
            let field = try require(systemFields.frame, "frame")
            var frame = entities[entity, field]
            let step = Self.stepFrame(&frame, from: start, to: end, forward: builtin == .advanceFrame)
            entities[entity, field] = frame
            globals.setReturnValue(step.rawValue)
        }
    }

    private static func stepFrame(_ frame: inout Float, from start: Float, to end: Float, forward: Bool) -> FrameStep {
        let isOutside = forward ? frame < start || frame > end : frame > start || frame < end
        if isOutside {
            frame = start
            return .stepped
        }
        if frame == end {
            frame = start
            return .wrapped
        }
        frame += forward ? 1 : -1
        return frame == end ? .reachedLast : .stepped
    }

    /// A range with equal ends never counts as outside.
    private static func stepWeaponFrame(_ frame: inout Float, from start: Float, to end: Float) -> WeaponFrameStep {
        let isOutside =
            (end > start && (frame > end || frame < start)) || (end < start && (frame < end || frame > start))
        if isOutside {
            frame = start
            return .started
        }
        if frame == end {
            frame = start
            return .wrapped
        }
        if start > end {
            frame -= 1
        } else if start < end {
            frame += 1
        }
        return frame == end ? .reachedLast : .stepped
    }
}
