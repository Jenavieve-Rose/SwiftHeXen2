// SPDX-License-Identifier: GPL-2.0-or-later
// Raven's cl_effect.c, CL_ParseEffect after the message is read: the effect's state and its entities.
import Foundation
import HexenFoundation

extension GameClient {
    /// `CL_ParseEffect`: starts `start` in its slot, freeing whatever ran there. An effect whose entity found
    /// no room is not started (`ImmediateFree`).
    mutating func startEffect(_ start: EffectStart) {
        guard clientEffects.slots.indices.contains(start.slot) else { return }
        clientEffects.free(slot: start.slot)
        guard let effect = makeEffect(start) else { return }
        clientEffects.start(effect, kind: start.kind, slot: start.slot)
    }

    private mutating func makeEffect(_ start: EffectStart) -> ClientEffect? {
        switch start.payload {
        case .rain(let minimum, let maximum, let size, let direction, let color, let count, let wait):
            return .rain(
                .init(
                    minimum: minimum, maximum: maximum, size: size, direction: direction, color: color, count: count,
                    wait: wait))
        case .snow(let minimum, let maximum, let flags, let direction, let count):
            return .snow(.init(minimum: minimum, maximum: maximum, flags: flags, direction: direction, count: count))
        case .fountain(let position, let angles, let moveDirection, let color, let count):
            return .fountain(
                .init(
                    position: position, moveDirection: moveDirection, axes: AngleMath.axes(of: angles), color: color,
                    count: count))
        case .quake(let origin, let radius):
            return .quake(origin: origin, radius: radius)
        case .smoke(let origin, let velocity, let frameLength, let frame):
            return startSmoke(start.kind, origin: origin, velocity: velocity, frameLength: frameLength, frame: frame)
        case .burst(let origin):
            return startBurst(start.kind, origin: origin)
        case .gravityWell(let origin, let color, let lifetime):
            return .gravityWell(.init(origin: origin, color: color, lifetime: lifetime))
        case .teleporterBody(let origin, _, let skin):
            // The velocity is read but never used.
            return startTeleporterBody(origin: origin, skin: skin)
        case .missile(let origin, let velocity, _, let angularVelocity):
            // The starting angles are read but never given to the entity.
            guard let entity = newEffectEntity(model: start.kind == .boneShard ? "boneshot" : "boneshrd", at: origin)
            else { return nil }
            return .missile(.init(entity: entity, velocity: velocity, angularVelocity: angularVelocity))
        case .chunk(let origin, let material, let sourceVelocity, let count):
            return .chunks(
                startChunks(
                    material: ChunkMaterial(number: material), origin: origin, sourceVelocity: sourceVelocity,
                    count: count))
        }
    }

    /// A new effect entity at `origin` drawing `models/<name>.mdl`.
    private mutating func newEffectEntity(model name: String, at origin: SIMD3<Float>) -> Int? {
        guard let entity = newEffectEntity() else { return nil }
        clientEffects.entities[entity].origin = origin
        clientEffects.entities[entity].model = modelIndex(loading: "models/\(name).mdl")
        return entity
    }

    private mutating func startSmoke(
        _ kind: EffectKind, origin: SIMD3<Float>, velocity: SIMD3<Float>, frameLength: Float, frame: Float
    ) -> ClientEffect? {
        guard let entity = newEffectEntity() else { return nil }
        var pose = clientEffects.entities[entity]
        pose.origin = origin
        if kind == .onFire {
            // `float rdm = rand() & 3`: 0 and 1 pick the first two walls, 2 and 3 the third.
            let pick = min(randomNumber() & 3, 2) + 1
            pose.model = modelIndex(loading: "models/firewal\(pick).spr")
        } else if let path = kind.effectModelPath {
            pose.model = modelIndex(loading: path)
        }
        let look = kind.smokeLook
        pose.drawFlags = look.drawFlags
        pose.absoluteLight = look.absoluteLight
        if look.usesMessageFrame { pose.frame = ClientEffects.truncated(frame) }
        clientEffects.entities[entity] = pose
        return .smoke(.init(entity: entity, velocity: velocity, frameLength: frameLength))
    }

    /// The effects whose message carries only a place.
    private mutating func startBurst(_ kind: EffectKind, origin: SIMD3<Float>) -> ClientEffect? {
        switch kind {
        case .riderDeath:
            return .riderDeath(.init(origin: origin))
        case .teleporterPuffs:
            return .teleporterPuffs(startTeleporterPuffs(origin: origin))
        default:
            break
        }
        guard let entity = newEffectEntity() else { return nil }
        var pose = clientEffects.entities[entity]
        pose.origin = origin
        if let path = kind.effectModelPath { pose.model = modelIndex(loading: path) }
        defer { clientEffects.entities[entity] = pose }
        if EffectKind.flashKinds.contains(kind) {
            pose.drawFlags = ClientEffects.translucent
            return .flash(.init(entity: entity))
        }
        switch kind {
        case .yellowRedFlash:
            pose.drawFlags = ClientEffects.translucent
        case .acidExplosion:
            pose.drawFlags = ClientEffects.absoluteLight
            pose.absoluteLight = 1
        case .lightningShock:
            pose.drawFlags.lightStyle = .torch
            pose.angles.z = 90
            pose.scale = 255
            return .lightningShock(entity: entity)
        default:
            break
        }
        let ticks: Double = kind == .bigCircleExplosion ? 2 : 1
        return .animation(.init(entity: entity, secondsPerFrame: ClientEffects.animationFrameTime * ticks))
    }

    /// Eight puffs of `telesmk2.spr` spreading 45 degrees apart. Only puffs that found room turn the circle.
    private mutating func startTeleporterPuffs(origin: SIMD3<Float>) -> ClientEffect.TeleporterPuffs {
        var puffs = ClientEffect.TeleporterPuffs(entities: [], velocities: [])
        var direction = 0
        for _ in 0..<8 {
            guard let entity = newEffectEntity() else {
                puffs.entities.append(nil)
                puffs.velocities.append(.zero)
                continue
            }
            // `angleval = dir * M_PI*2 / 360` in `double`, stored as `float`; sin and cos likewise.
            let angle = Float(Double(direction) * Double.pi * 2 / 360)
            let sine = Float(sin(Double(angle)))
            let cosine = Float(cos(Double(angle)))
            puffs.velocities.append(SIMD3(10 * cosine, 10 * sine, 0))
            direction += 45
            clientEffects.entities[entity].origin = origin
            clientEffects.entities[entity].model = modelIndex(loading: "models/telesmk2.spr")
            clientEffects.entities[entity].drawFlags = ClientEffects.translucent
            puffs.entities.append(entity)
        }
        return puffs
    }

    /// The teleport model, stretched across the ground, with the skin the message names.
    private mutating func startTeleporterBody(origin: SIMD3<Float>, skin: Float) -> ClientEffect {
        // Unlike the other effects the C keeps this one running without an entity.
        guard let entity = newEffectEntity(model: "teleport", at: origin) else {
            return .teleporterBody(.init(entity: nil))
        }
        // `SCALE_TYPE_XYONLY | DRF_TRANSLUCENT`.
        clientEffects.entities[entity].drawFlags = DrawFlags(rawValue: 8 | ClientEffects.translucent.rawValue)
        clientEffects.entities[entity].scale = 100
        clientEffects.entities[entity].skin = ClientEffects.truncated(skin)
        return .teleporterBody(.init(entity: entity))
    }
}
