// SPDX-License-Identifier: GPL-2.0-or-later
// Follows Raven's SV_MAIN.C (SV_PrepareClientEntities, the live RJNET writer). The WinQuake-style
// SV_WriteEntitiesToClient beside it is commented out in Raven's source.
import HexenFoundation
import HexenVM

extension ServerRuntime {
    /// `EF_NODRAW`: an entity with exactly these effects is removed from the client.
    private static let hiddenEffects: Float = 128
    /// `FL_CLIENT` and `FL_MONSTER`, which choose an entity's update category.
    private static let clientFlag: Int32 = 8
    private static let monsterFlag: Int32 = 32
    /// `FL_CLASS_DEPENDENT`: the model's name names the class, so each player sees their own.
    private static let classDependentFlag: Int32 = 2_097_152

    /// `SV_PrepareClientEntities`: `svc_reference`, an update for every entity the client might see
    /// with the fields that differ from its reference state, then `svc_clear_edicts` for the ones
    /// it should drop. The frame built here is kept for the client's next acknowledgement.
    mutating func writeEntities(
        forClient index: Int, to message: inout NetworkMessageWriter, machine: VirtualMachine
    ) throws(VirtualMachineError.Fault) {
        let entities = machine.entities
        forgetReallocatedBaselines(entities)
        var build = FrameBuild(frames: clients[index].frames)
        build.frames.advance(clearCounts: &clearCounts, client: index)
        message.write(ServerCommand.reference.rawValue)
        message.write(build.frames.currentFrame)
        message.write(build.frames.currentSequence)
        let visible = try fatVisibility(from: viewPoint(of: EntityID(index + 1), entities: entities))
        for number in 1..<entities.count {
            let isFull = try prepare(
                number, client: index, visible: visible, build: &build, message: &message, machine: machine)
            if isFull { break }
        }
        message.write(ServerCommand.clearEdicts.rawValue)
        message.write(UInt8(truncatingIfNeeded: build.removals.count))
        for number in build.removals { message.write(Int16(truncatingIfNeeded: number)) }
        build.frames.frames[Int(build.frames.currentFrame)] = build.built
        clients[index].frames = build.frames
    }

    /// `ED_ClearEdict` zeroes `ent->baseline` with the fields (PR_EDICT.C, RJNET): an edict handed out afresh since
    /// the last frame has no baseline and a `ClearCount` of 0, so it is sent with `U_CLEAR_ENT` again.
    private mutating func forgetReallocatedBaselines(_ entities: EntityStore) {
        for number in 1..<entities.count {
            let clearings = entities.clearings(of: EntityID(number))
            guard clearings != baselineClearings[number, default: 0] else { continue }
            baselines[EntityID(number)] = nil
            clearCounts.reset(number)
            baselineClearings[number] = clearings
        }
    }

    /// The frame `SV_PrepareClientEntities` builds for one client, and its walk through the
    /// reference frame.
    private struct FrameBuild {
        var frames: ClientReferenceFrames
        var built: [SentEntity] = []
        var removals: [Int] = []
        var position = 0

        /// Advances through the reference frame to `number`, returning its entry if it has one.
        mutating func referenceEntry(of number: Int) -> SentEntity? {
            let reference = frames.frames[0]
            while position < reference.count && number > reference[position].entity { position += 1 }
            return position < reference.count && reference[position].entity == number ? reference[position] : nil
        }
    }

    /// The point the client sees from: its camera entity's origin, or its own eye position.
    private func viewPoint(of client: EntityID, entities: EntityStore) -> SIMD3<Float> {
        let camera = entities[client, fields.cameraMode]
        return camera != .world
            ? entities[camera, fields.origin] : entities[client, fields.origin] + entities[client, fields.viewOffset]
    }

    /// One entity's pass through `SV_PrepareClientEntities`. Returns `true` once the frame is full.
    private mutating func prepare(
        _ number: Int, client index: Int, visible: [UInt8], build: inout FrameBuild,
        message: inout NetworkMessageWriter, machine: VirtualMachine
    ) throws(VirtualMachineError.Fault) -> Bool {
        let entity = EntityID(number)
        let removes = try isHidden(entity, from: EntityID(index + 1), visible: visible, machine: machine)
        let ignores = !removes && !isDue(entity, sequence: build.frames.currentSequence, entities: machine.entities)
        let entry = build.referenceEntry(of: number)
        if removes {
            if entry != nil { build.removals.append(number) }
            return false
        }
        let isReferenced = entry != nil
        guard var reference = entry ?? (ignores ? nil : baselineEntry(of: number)) else { return false }
        if isClearing(number, client: index) {
            // C zeroes the reference entry itself, so a live reference entry stays zeroed.
            reference = SentEntity(entity: number)
            if isReferenced { build.frames.frames[0][build.position] = reference }
        }
        var sent = reference
        if ignores {
            build.built.append(sent)
            return false
        }
        let bits = try changes(of: entity, from: reference.state, into: &sent, client: index, machine: machine)
        let flags = isClearing(number, client: index) ? bits.union(.clearEntity) : bits
        if flags.contains(.clearEntity) { sent.isCleared = true }
        build.built.append(sent)
        if !(flags.isEmpty && isReferenced) {
            writeUpdate(of: number, flags: flags, state: sent.state, to: &message)
        }
        return build.built.count >= ClientReferenceFrames.stateLimit
    }

    /// The reference for an entity the client has no entry for: its baseline.
    private func baselineEntry(of number: Int) -> SentEntity {
        SentEntity(entity: number, state: baselines[EntityID(number)] ?? NetworkEntityState())
    }

    /// Whether `U_CLEAR_ENT` goes with the entity: the client has not yet acknowledged it twice.
    private func isClearing(_ number: Int, client: Int) -> Bool {
        clearCounts[number, client] < ClientReferenceFrames.clearLimit
    }

    /// The `DoRemove` test: hidden with `EF_NODRAW`, or, for any entity but the client's own,
    /// without a model or outside every visible leaf.
    private func isHidden(
        _ entity: EntityID, from client: EntityID, visible: [UInt8], machine: VirtualMachine
    ) throws(VirtualMachineError.Fault) -> Bool {
        let entities = machine.entities
        if entities[entity, fields.effects] == Self.hiddenEffects { return true }
        guard entity != client else { return false }
        if entities[entity, fields.modelIndex] == 0 { return true }
        if try machine.strings.isEmpty(entities[entity, fields.model]) { return true }
        let leaves = world.touchedLeaves[entity] ?? []
        return !leaves.contains { visible[$0 >> 3] & (1 << ($0 & 7)) != 0 }
    }

    /// The `sv_update_*` throttles: players, monsters, missiles and everything else are each sent
    /// on every n-th sequence, and never when the variable is 0.
    private func isDue(_ entity: EntityID, sequence: UInt8, entities: EntityStore) -> Bool {
        let flags = entities[entity, fields.flags].truncatedToInt32
        let variable: ServerVariable
        if flags & Self.clientFlag != 0 {
            variable = .updatePlayers
        } else if flags & Self.monsterFlag != 0 {
            variable = .updateMonsters
        } else if [.flyMissile, .bounceMissile, .bounce].contains(entities.moveType(entity, fields)) {
            variable = .updateMissiles
        } else {
            variable = .updateOthers
        }
        let period = settings[variable].truncatedToInt32
        return period != 0 && Int32(sequence) % period == 0
    }

    /// The fields of `entity` that differ from `reference`, written into `sent` as C writes them
    /// into the frame being built.
    private mutating func changes(
        of entity: EntityID, from reference: NetworkEntityState, into sent: inout SentEntity, client: Int,
        machine: VirtualMachine
    ) throws(VirtualMachineError.Fault) -> UpdateFlags {
        let entities = machine.entities
        var bits = placementChanges(of: entity, from: reference, into: &sent.state, entities: entities)
        if entities.moveType(entity, fields) == .step { bits.insert(.noInterpolation) }  // Keep the step animation.
        bits.formUnion(appearanceChanges(of: entity, from: reference, into: &sent.state, entities: entities))
        let modelIndex = try sentModelIndex(of: entity, client: client, machine: machine)
        if Int32(reference.modelIndex) != modelIndex {
            bits.insert(.model)
            sent.state.modelIndex = Int16(truncatingIfNeeded: modelIndex)
        }
        let scale = NetworkEntityState.scaleByte(entities[entity, fields.scale])
        let light = NetworkEntityState.lightByte(entities[entity, fields.absoluteLight])
        if reference.scale != scale || reference.absoluteLight != light {
            bits.insert(.scale)
            sent.state.scale = scale
            sent.state.absoluteLight = light
        }
        return bits
    }

    /// The origin axes that moved more than 0.1 and the angles that changed.
    private func placementChanges(
        of entity: EntityID, from reference: NetworkEntityState, into state: inout NetworkEntityState,
        entities: EntityStore
    ) -> UpdateFlags {
        var bits: UpdateFlags = []
        let origin = entities[entity, fields.origin]
        let angles = entities[entity, fields.angles]
        for axis in 0..<3 {
            let miss = origin[axis] - reference.origin[axis]
            if Double(miss) < -0.1 || Double(miss) > 0.1 {
                bits.insert(UpdateFlags.originAxes[axis])
                state.origin[axis] = origin[axis]
            }
            if angles[axis] != reference.angles[axis] {
                bits.insert(UpdateFlags.angleAxes[axis])
                state.angles[axis] = angles[axis]
            }
        }
        return bits
    }

    /// The colormap, skin and draw flags, frame and effects that changed.
    private func appearanceChanges(
        of entity: EntityID, from reference: NetworkEntityState, into state: inout NetworkEntityState,
        entities: EntityStore
    ) -> UpdateFlags {
        var bits: UpdateFlags = []
        let colormap = entities[entity, fields.colormap]
        if Float(reference.colormap) != colormap {
            bits.insert(.colormap)
            state.colormap = NetworkEntityState.byte(colormap)
        }
        let skin = entities[entity, fields.skin]
        let drawFlags = entities[entity, fields.drawFlags]
        if Float(reference.skin) != skin || Float(reference.drawFlags) != drawFlags {
            bits.insert(.skin)
            state.skin = NetworkEntityState.byte(skin)
            state.drawFlags = NetworkEntityState.byte(drawFlags)
        }
        let frame = entities[entity, fields.frame]
        if Float(reference.frame) != frame {
            bits.insert(.frame)
            state.frame = NetworkEntityState.byte(frame)
        }
        let effects = entities[entity, fields.effects]
        if Float(reference.effects) != effects {
            bits.insert(.effects)
            state.effects = NetworkEntityState.byte(effects)
        }
        return bits
    }

    /// The model index the client sees. A `FL_CLASS_DEPENDENT` entity's model name has the
    /// client's class as its fifth character from the end, as in `models/foo1.mdl`.
    private mutating func sentModelIndex(
        of entity: EntityID, client: Int, machine: VirtualMachine
    ) throws(VirtualMachineError.Fault) -> Int32 {
        let entities = machine.entities
        let flags = entities[entity, fields.flags].truncatedToInt32
        if flags & ~0x00FF_FFFF != 0 {
            let name = try machine.strings.string(entities[entity, fields.className])
            throw .programError("Invalid flags setting for class \(name)")
        }
        let model = entities[entity, fields.model]
        guard flags & Self.classDependentFlag != 0, model != StringReference.empty else {
            return entities[entity, fields.modelIndex].truncatedToInt32
        }
        // An array, not the string table's slice: a slice keeps the table's indices, so counting from 0
        // would reach outside the name.
        var name = Array(try machine.strings.bytes(of: model))
        if name.count >= 5 {
            name[name.count - 5] = UInt8(truncatingIfNeeded: (clients[client].playerClass + 48).truncatedToInt32)
        }
        return Int32(modelIndex(of: String(decoding: name, as: UTF8.self)))
    }

    /// One entity's update record, in Raven's field order.
    private func writeUpdate(
        of number: Int, flags: UpdateFlags, state: NetworkEntityState, to message: inout NetworkMessageWriter
    ) {
        var bits = flags
        if number >= 256 { bits.insert(.longEntity) }
        if bits.rawValue >= 256 { bits.insert(.moreBits) }
        if bits.rawValue >= 65_536 { bits.insert(.moreBits2) }
        message.write(UInt8(truncatingIfNeeded: bits.union(.signal).rawValue))
        if bits.contains(.moreBits) { message.write(UInt8(truncatingIfNeeded: bits.rawValue >> 8)) }
        if bits.contains(.moreBits2) { message.write(UInt8(truncatingIfNeeded: bits.rawValue >> 16)) }
        if bits.contains(.longEntity) {
            message.write(Int16(truncatingIfNeeded: number))
        } else {
            message.write(UInt8(truncatingIfNeeded: number))
        }
        if bits.contains(.model) { message.write(state.modelIndex) }
        if bits.contains(.frame) { message.write(state.frame) }
        if bits.contains(.colormap) { message.write(state.colormap) }
        if bits.contains(.skin) {
            message.write(state.skin)
            message.write(state.drawFlags)
        }
        if bits.contains(.effects) { message.write(state.effects) }
        for axis in 0..<3 {
            if bits.contains(UpdateFlags.originAxes[axis]) { message.writeCoordinate(converting: state.origin[axis]) }
            if bits.contains(UpdateFlags.angleAxes[axis]) { message.writeAngle(converting: state.angles[axis]) }
        }
        if bits.contains(.scale) {
            message.write(state.scale)
            message.write(state.absoluteLight)
        }
    }
}
