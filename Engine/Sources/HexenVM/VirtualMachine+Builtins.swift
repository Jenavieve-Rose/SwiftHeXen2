// SPDX-License-Identifier: GPL-2.0-or-later
// Builtins follow Raven's PR_CMDS.C (PF_*) and PR_EDICT.C (ED_Alloc, ED_Alloc_Temp, ED_Free).
// C promotes float arguments of sin, atan2, sqrt and floor to double; the casts keep that.
import Foundation
import HexenFoundation

extension VirtualMachine {
    /// Runs a builtin the virtual machine implements itself: math, text and entity bookkeeping.
    /// Any other builtin throws `builtinUnavailable`.
    public mutating func performOwnBuiltin(_ builtin: Builtin) throws(VirtualMachineError.Fault) {
        switch builtin {
        case .spawn: globals.setReturnValue(try spawnEntity())
        case .spawnTemporary: globals.setReturnValue(try spawnTemporaryEntity())
        case .remove: try remove(entities.validated(globals.argument(0)))
        case .find: globals.setReturnValue(try find())
        case .nextEntity: globals.setReturnValue(try nextEntity(after: globals.argument(0)))
        case .changeYaw: globals.setReturnValue(try changeYaw())
        case .advanceFrame, .rewindFrame, .advanceWeaponFrame: try performFrameStep(builtin)
        case .floatToString:
            globals.setReturnValue(strings.setTemporary(Self.text(of: globals.argument(0, as: Float.self))))
        case .vectorToString:
            globals.setReturnValue(strings.setTemporary(Self.text(of: globals.argument(0, as: SIMD3<Float>.self))))
        case .localizedString: globals.setReturnValue(try localizedString(number: globals.argument(0)))
        case .traceOn, .traceOff: isTracing = builtin == .traceOn
        case .error: throw .programError(try variableString(from: 0))
        case .breakpoint: throw .programError("break statement")
        case .coreDump, .entityPrint: break
        default: try performMathBuiltin(builtin)
        }
    }

    /// WinQuake's `PF_VarString`: the string arguments from `first` onward, joined.
    public func variableString(from first: Int) throws(VirtualMachineError.Fault) -> String {
        var text = ""
        for index in first..<max(first, argumentCount) {
            text += try strings.string(globals.argument(index))
        }
        return text
    }

    // MARK: Entities

    /// `ED_Alloc` at the current time.
    public mutating func spawnEntity() throws(VirtualMachineError.Fault) -> EntityID {
        try entities.allocate(at: entityTime)
    }

    /// `ED_Alloc_Temp`: a temporary edict, taking the oldest one back if none is free.
    public mutating func spawnTemporaryEntity() throws(VirtualMachineError.Fault) -> EntityID {
        let choice = try entities.temporaryChoice(at: entityTime)
        if choice.isInUse { freeEntity(choice.entity) }
        entities.claimTemporary(choice.entity, at: entityTime)
        return choice.entity
    }

    /// `ED_Free`: mark the entity free and reset the fields clients see. Unlinking from the
    /// world is the server's part.
    public mutating func freeEntity(_ entity: EntityID) {
        let fields = systemFields
        if let model = fields.model { entities[entity, model] = .empty }
        for scalar in [fields.takeDamage, fields.modelIndex, fields.colormap, fields.skin, fields.frame] {
            if let scalar { entities[entity, scalar] = 0 }
        }
        if let origin = fields.origin { entities[entity, origin] = .zero }
        if let angles = fields.angles { entities[entity, angles] = .zero }
        if let nextThink = fields.nextThink { entities[entity, nextThink] = -1 }
        if let solid = fields.solid { entities[entity, solid] = 0 }
        entities.markFree(entity, at: Float(entityTime))  // `freetime` is a float.
    }

    /// PF_Remove: Raven's version refuses the world and the client slots (with a developer
    /// message) instead of freeing them.
    private mutating func remove(_ entity: EntityID) {
        guard entity.index >= entities.reservedCount else { return }
        freeEntity(entity)
    }

    /// PF_Find without QUAKE2's chain: the first entity after `start` whose string field matches.
    private func find() throws(VirtualMachineError.Fault) -> EntityID {
        let start = try entities.validated(globals.argument(0))
        let field = globals.argument(1, as: FieldReference.self)
        let match = globals.argument(2, as: StringReference.self)
        for index in (start.index + 1)..<entities.count {
            let candidate = EntityID(index)
            guard !entities.isFree(candidate) else { continue }
            let value = try entities.loadWords(of: candidate, fieldOffset: field.offset, count: 1)[0]
            if try strings.compare(StringReference(offset: Int(value)), match) == 0 { return candidate }
        }
        return .world
    }

    private func nextEntity(after entity: EntityID) throws(VirtualMachineError.Fault) -> EntityID {
        let start = try entities.validated(entity)
        let next = ((start.index + 1)..<entities.count).first { !entities.isFree(EntityID($0)) }
        return next.map(EntityID.init) ?? .world
    }

    /// PF_changeyaw: turn `self` toward `ideal_yaw` by at most `yaw_speed` degrees. Raven's
    /// version returns the whole turn still wanted, before the speed limit.
    private mutating func changeYaw() throws(VirtualMachineError.Fault) -> Float {
        let entity = try selfEntity()
        let anglesField = try require(systemFields.angles, "angles")
        var angles = entities[entity, anglesField]
        let current = Self.angleModulo(angles.y)
        let ideal = entities[entity, try require(systemFields.idealYaw, "ideal_yaw")]
        let speed = entities[entity, try require(systemFields.yawSpeed, "yaw_speed")]
        guard current != ideal else { return 0 }
        var move = ideal - current
        if ideal > current {
            if move >= 180 { move -= 360 }
        } else if move <= -180 {
            move += 360
        }
        let wanted = move
        move = move > 0 ? min(move, speed) : max(move, -speed)
        angles.y = Self.angleModulo(current + move)
        entities[entity, anglesField] = angles
        return wanted
    }

    // MARK: Text

    /// PF_GetString: line `number` (counted from 1) of `strings.txt`.
    private func localizedString(number: Float) throws(VirtualMachineError.Fault) -> StringReference {
        let index = Int(number.truncatedToInt32) - 1
        guard index >= 0 else { throw .programError("PF_GetString: index(\(index + 1)) < 1") }
        guard index < localizedStrings.count else {
            throw .programError("PF_GetString: index(\(index)) >= pr_string_count(\(localizedStrings.count))")
        }
        return localizedStrings[index]
    }

    /// Stores the lines of `strings.txt` so `getstring` can hand them out, as `PR_LoadStrings`
    /// keeps `pr_global_strings`.
    public mutating func loadLocalizedStrings(_ lines: [String]) {
        localizedStrings = lines.map { strings.allocate($0) }
    }

    /// PF_ftos: whole numbers print as integers, others with one decimal in a field of five.
    static func text(of value: Float) -> String {
        let whole = value.truncatedToInt32
        return Float(whole) == value ? String(whole) : String(format: "%5.1f", Double(value))
    }

    static func text(of vector: SIMD3<Float>) -> String {
        String(format: "'%5.1f %5.1f %5.1f'", Double(vector.x), Double(vector.y), Double(vector.z))
    }
}
