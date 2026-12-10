// SPDX-License-Identifier: GPL-2.0-or-later
// The client half of Raven's cl_effect.c: CL_ClearEffects, CL_FreeEffect, CL_EndEffect, NewEffectEntity and
// FreeEffectEntity. Starting effects is in GameClient+ClientEffectsStart.swift, running them in
// GameClient+ClientEffectsUpdate.swift.
import HexenAssets
import HexenFoundation

/// The 256 effect slots (`cl.Effects`) and the pool of entities they draw with (`EffectEntities`,
/// `EntityUsed`).
struct ClientEffects: Sendable {
    /// `MAX_EFFECT_ENTITIES`.
    static let entityCapacity = 256
    /// `HX_FRAME_TIME`, a `double` constant in the C, so comparisons against it promote to `double`.
    static let animationFrameTime = 0.05
    /// `DRF_TRANSLUCENT`.
    static let translucent = DrawFlags(rawValue: 128)
    /// `MLS_ABSLIGHT`.
    static let absoluteLight = DrawFlags(rawValue: 7)
    /// `DRF_TRANSLUCENT | MLS_ABSLIGHT`.
    static let translucentAbsoluteLight = DrawFlags(rawValue: 128 | 7)

    /// `nil` where the slot is free (`type == CE_NONE`).
    private(set) var slots = [ClientEffect?](repeating: nil, count: EffectStart.slotCount)
    /// Each running slot's kind (`cl.Effects[slot].type`).
    private(set) var kinds = [EffectKind?](repeating: nil, count: EffectStart.slotCount)
    /// The effect entities' poses. They keep their values after being freed, as `EffectEntities` does.
    var entities = (0..<entityCapacity).map { EntityPose(id: GameClient.effectEntityBase + $0) }
    private var isEntityUsed = [Bool](repeating: false, count: entityCapacity)
    /// `EffectEntityCount`.
    private(set) var usedEntityCount = 0

    /// A `float` stored into an `int`, as arm64 converts it: toward zero, saturating, NaN as 0.
    static func truncated(_ value: Float) -> Int {
        if value.isNaN { return 0 }
        if value >= 2_147_483_648 { return Int(Int32.max) }
        if value <= -2_147_483_648 { return Int(Int32.min) }
        return Int(value)
    }

    /// `CL_ClearEffects`: every slot and entity becomes free.
    mutating func removeAll() {
        slots = [ClientEffect?](repeating: nil, count: EffectStart.slotCount)
        kinds = [EffectKind?](repeating: nil, count: EffectStart.slotCount)
        isEntityUsed = [Bool](repeating: false, count: Self.entityCapacity)
        usedEntityCount = 0
    }

    subscript(slot: Int) -> ClientEffect? {
        get { slots[slot] }
        set { slots[slot] = newValue }
    }

    /// `NewEffectEntity` without its visible-list check: the lowest free entity, cleared, or `nil` when all
    /// 256 are in use.
    mutating func allocateEntity() -> Int? {
        guard usedEntityCount < Self.entityCapacity,
            let index = isEntityUsed.firstIndex(of: false)
        else { return nil }
        isEntityUsed[index] = true
        usedEntityCount += 1
        entities[index] = EntityPose(id: GameClient.effectEntityBase + index)
        return index
    }

    /// `CL_FreeEffect`: returns the slot's entities to the pool and frees the slot.
    mutating func free(slot: Int) {
        for entity in slots[slot]?.entities ?? [] {
            isEntityUsed[entity] = false
            usedEntityCount -= 1
        }
        slots[slot] = nil
        kinds[slot] = nil
    }

    /// Puts a started effect in its slot.
    mutating func start(_ effect: ClientEffect, kind: EffectKind, slot: Int) {
        slots[slot] = effect
        kinds[slot] = kind
    }
}

extension GameClient {
    /// `CL_EndEffect`: the server ends the effect in `slot`.
    mutating func endEffect(slot: Int) {
        guard clientEffects.slots.indices.contains(slot) else { return }
        clientEffects.free(slot: slot)
    }

    /// `NewEffectEntity`: an entity for a new effect, or `nil` when the visible list or the pool is full.
    /// `cl_numvisedicts` still counts the previous frame's list while messages are read.
    mutating func newEffectEntity() -> Int? {
        guard visibleEntities.count < Self.maximumVisibleEntities else { return nil }
        return clientEffects.allocateEntity()
    }

    /// `ent->model->numframes` for an effect entity's model; 0 when it has none, where the C would have
    /// stopped with `Mod_ForName`'s error.
    func frameCount(ofModel index: Int) -> Int {
        guard let models = state.world?.models, models.indices.contains(index), let model = models[index] else {
            return 0
        }
        switch model {
        case .alias(let alias): return alias.frames.count
        case .sprite(let sprite): return sprite.frames.count
        // Mod_LoadBrushModel: "regular and alternate animation".
        case .worldBrush, .brush: return 2
        }
    }

    /// `CL_UpdateEffects`: moves, animates and draws every effect, once per host frame after the particles.
    mutating func updateEffects() {
        guard !isDisconnected else { return }
        let elapsed = frameTime
        guard elapsed != 0 else { return }
        for slot in 0..<EffectStart.slotCount {
            guard var effect = clientEffects[slot] else { continue }
            let isRunning = advance(&effect, elapsed: elapsed)
            clientEffects[slot] = effect
            if !isRunning { clientEffects.free(slot: slot) }
        }
    }

    /// One frame of one effect. Returns `false` when the effect has finished and must be freed.
    private mutating func advance(_ effect: inout ClientEffect, elapsed: Float) -> Bool {
        switch effect {
        case .rain(var rain):
            advanceRain(&rain, elapsed: elapsed)
            effect = .rain(rain)
        case .snow(var snow):
            advanceSnow(&snow, elapsed: elapsed)
            effect = .snow(snow)
        case .fountain(let fountain): runFountain(fountain)
        case .quake(let origin, let radius): quakeEffect(at: origin, distance: radius)
        case .smoke(var smoke):
            defer { effect = .smoke(smoke) }
            return advanceSmoke(&smoke, elapsed: elapsed)
        case .animation(var animation):
            defer { effect = .animation(animation) }
            return advanceAnimation(&animation, elapsed: elapsed)
        case .lightningShock(let entity): return advanceLightningShock(entity: entity)
        case .flash(var flash):
            defer { effect = .flash(flash) }
            return advanceFlash(&flash, elapsed: elapsed)
        case .riderDeath(var death):
            defer { effect = .riderDeath(death) }
            return advanceRiderDeath(&death, elapsed: elapsed)
        case .gravityWell(var well):
            defer { effect = .gravityWell(well) }
            return advanceGravityWell(&well, elapsed: elapsed)
        default: return advanceModels(&effect, elapsed: elapsed)
        }
        return true
    }
}
