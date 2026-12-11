// SPDX-License-Identifier: GPL-2.0-or-later
// Entity and level handling follows Raven's Cl_parse.c (CL_ParseServerInfo, CL_EntityNum, CL_ParseUpdate,
// CL_ParseBaseline, CL_ParseStatic, CL_ParseClientdata, svc_reference, svc_clear_edicts), CL_MAIN.C
// (CL_ClearState) and VIEW.C (V_ParseDamage).
import HexenAssets
import HexenFoundation

extension GameClient {
    mutating func startLevel(_ info: ServerInfo) throws {
        levelCount += 1
        let world = try ClientWorld(info: info, assets: assets, generation: levelCount)
        loading.precache(modelCount: info.modelNames.count, soundCount: info.soundNames.count)
        state = ClientState()
        lights.removeAll()
        streams.removeAll()
        clientEffects.removeAll()
        particles.removeAll()  // R_NewMap's R_ClearParticles.
        state.world = world
        state.maximumClients = info.maximumClients
        state.gameType = info.gameType
        if let king = info.kingOfHill { kingOfHill = king }
        state.scores = Array(repeating: PlayerScore(), count: info.maximumClients)
        state.entities[0].pose.model = 1
        // The console's level banner: a divider in the console font, then the name in gold.
        appendPrinted("\n\n\u{1d}" + String(repeating: "\u{1e}", count: 35) + "\u{1f}\n\n")
        appendPrinted("\u{2}\(info.levelName)\n")
    }

    /// `CL_EntityNum`: makes sure entity `number` is counted, raising `cl.num_entities` past it.
    mutating func ensureEntity(_ number: Int) throws {
        guard number >= state.entityCount else { return }
        guard number < Self.maximumEntities else {
            throw ProtocolViolation("CL_EntityNum: \(number) is an invalid number")
        }
        state.entityCount = number + 1
    }

    mutating func setBaseline(_ baseline: EntityState, of number: Int) throws {
        try ensureEntity(number)
        state.entities[number].baseline = baseline
    }

    mutating func spawnStatic(_ baseline: EntityState) throws {
        guard state.staticEntities.count < ClientState.maximumStaticEntities else {
            throw ProtocolViolation("Too many static entities")
        }
        let pose = EntityPose(id: Self.staticEntityBase + state.staticEntities.count, state: baseline)
        state.staticEntities.append(StaticEntity(pose: pose, leaves: staticLeaves(of: pose)))
    }

    /// The world leaves a static entity's model bounds reach (`R_AddEfrags`).
    private func staticLeaves(of pose: EntityPose) -> [Int] {
        guard let world = state.world, world.models.indices.contains(pose.model),
            let model = world.models[pose.model]
        else { return [] }
        let bounds: BSPBounds
        switch model {
        case .alias:
            bounds = BSPBounds(minimum: SIMD3(repeating: -16), maximum: SIMD3(repeating: 16))
        case .sprite(let sprite):
            let half = SIMD3(
                Float(sprite.maximumWidth / 2), Float(sprite.maximumWidth / 2), Float(sprite.maximumHeight / 2))
            bounds = BSPBounds(minimum: -half, maximum: half)
        case .worldBrush(let submodel):
            bounds = world.map.submodels[submodel].cullingBounds
        case .brush(let map):
            bounds = map.world.cullingBounds
        }
        let placed = BSPBounds(minimum: pose.origin + bounds.minimum, maximum: pose.origin + bounds.maximum)
        return world.map.leaves(touching: placed)
    }

    /// `svc_reference`: starts or continues a sequence, then marks which entities the merged reference holds.
    mutating func receiveReference(frame: Int, sequence: Int) throws {
        state.references.receiveReference(frame: frame, sequence: sequence, entityCount: state.entityCount)
        for number in 1..<max(1, state.entityCount) { state.entities[number].isInReferenceFrame = false }
        for entry in state.references.base {
            try ensureEntity(entry.entity)
            state.entities[entry.entity].pose.model = entry.state.model
            state.entities[entry.entity].isInReferenceFrame = true
        }
    }

    /// `svc_clear_edicts`: entities that leave the reference at the next sequence, and leave the view now.
    mutating func clearEdicts(_ entities: [Int]) throws {
        state.references.receiveRemovals(entities)
        for number in entities {
            try ensureEntity(number)
            state.entities[number].isInReferenceFrame = false
        }
    }

    /// The model a precache slot names, as `cl.model_precache[index]` compares: `nil` for an empty slot.
    private func precachedModelName(_ index: Int) -> String? {
        guard let world = state.world, index > 0, index < world.precachedModelCount else { return nil }
        return world.modelNames[index]
    }

    /// `CL_ParseUpdate`: decodes against the entity's reference state, or its baseline when it has none.
    mutating func applyUpdate(_ update: EntityUpdate) throws {
        if signOn == Self.signedOn - 1 {  // The first update completes sign-on.
            signOn = Self.signedOn
            replyToSignOn()
        }
        let number = update.entity
        try ensureEntity(number)
        var entity = state.entities[number]
        entity.isInReferenceFrame = true
        var reference = state.references.referenceState(of: number) ?? entity.baseline
        if update.flags.contains(.clearEntity) {  // memset clears the reference flag set above too.
            entity = ClientEntity(id: number)
            state.references.clearBase(of: number)
            reference = EntityState()
        }
        let next = update.applied(to: reference)
        try state.references.record(next, of: number)
        var forcesLink = entity.messageTime != state.previousServerTime
        entity.messageTime = state.serverTime
        if precachedModelName(next.model) != precachedModelName(entity.pose.model) {
            if precachedModelName(next.model) == nil {
                forcesLink = true  // "Hack to make null model players work."
            } else if state.world?.models[next.model]?.hasRandomSync == true {
                entity.pose.syncBase = Float(Double(random.next()) * (1.0 / Double(HexenRandomGenerator.maximum)))
            } else {
                entity.pose.syncBase = 0
            }
        }
        entity.pose.model = precachedModelName(next.model) == nil ? 0 : next.model
        entity.pose.playerSlot = (1...state.maximumClients).contains(number) ? number - 1 : nil
        entity.pose.frame = next.frame
        entity.pose.colorShade = next.colormap
        entity.pose.skin = next.skin
        entity.pose.drawFlags = next.drawFlags
        entity.pose.effects = next.effects
        entity.pose.scale = next.scale
        entity.pose.absoluteLight = next.absoluteLight
        entity.previousOrigin = entity.latestOrigin
        entity.previousAngles = entity.latestAngles
        entity.latestOrigin = next.origin
        entity.latestAngles = next.angles
        if update.flags.contains(.noInterpolation) { entity.forcesLink = true }
        if forcesLink {  // No update last message: nothing to interpolate from.
            entity.previousOrigin = entity.latestOrigin
            entity.pose.origin = entity.latestOrigin
            entity.previousAngles = entity.latestAngles
            entity.pose.angles = entity.latestAngles
            entity.forcesLink = true
        }
        state.entities[number] = entity
    }

    /// `CL_ParseClientdata`. Fields the message leaves out keep their values: Raven commented out Quake's
    /// defaults.
    mutating func applyClientData(_ data: ClientData) {
        if let viewHeight = data.viewHeight { state.viewHeight = viewHeight }
        if let idealPitch = data.idealPitch { state.idealPitch = idealPitch }
        if let idealRoll = data.idealRoll { state.idealRoll = idealRoll }
        state.previousVelocity = state.latestVelocity
        for axis in 0..<3 {
            if let punch = data.punchAngles[axis] { state.punchAngles[axis] = punch }
            if let velocity = data.velocity[axis] { state.latestVelocity[axis] = velocity }
        }
        // The item word is assigned from the axis loop's counter, which ends at 3.
        let items = ItemFlags(rawValue: 3)
        if state.items != items {
            let gained = items.subtracting(state.items)
            for bit in 0..<ItemFlags.bitCount where gained.contains(ItemFlags(rawValue: 1 << bit)) {
                state.itemPickupTimes[bit] = state.time
            }
            state.items = items
        }
        state.isOnGround = data.isOnGround
        state.isInWater = data.isInWater
        if let weaponFrame = data.weaponFrame { state.stats[.weaponFrame] = weaponFrame }
        if let armor = data.armor { state.stats[.armor] = armor }
        if let weapon = data.weaponModel { state.stats[.weapon] = weapon }
    }

    /// `V_ParseDamage`: the face flinches, the screen flashes red and the view is kicked away from the source.
    mutating func applyDamage(armor: Int, blood: Int, from source: SIMD3<Float>) {
        let strength = max(10, Float(Double(blood) * 0.5 + Double(armor) * 0.5))
        state.faceFlinchTime = Float(state.time + 0.2)
        var flash = state[shift: .damage]
        flash.percent = min(150, max(0, Int(Float(flash.percent) + 3 * strength)))
        flash.color =
            if armor > blood { SIMD3(200, 100, 100) } else if armor > 0 { SIMD3(220, 50, 50) } else { SIMD3(255, 0, 0) }
        state[shift: .damage] = flash
        view.kick(strength: strength, from: source, viewer: state.entities[state.viewEntity].pose)
    }
}
