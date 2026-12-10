// SPDX-License-Identifier: GPL-2.0-or-later
// Raven's cl_effect.c, CL_UpdateEffects: the effects that move models (teleporter puffs and body, bone shards,
// chunks).
import HexenAssets

extension GameClient {
    /// The model effects' frame. Returns `false` when the effect has finished.
    mutating func advanceModels(_ effect: inout ClientEffect, elapsed: Float) -> Bool {
        switch effect {
        case .teleporterPuffs(var puffs):
            defer { effect = .teleporterPuffs(puffs) }
            return advanceTeleporterPuffs(&puffs, elapsed: elapsed)
        case .teleporterBody(var body):
            defer { effect = .teleporterBody(body) }
            return advanceTeleporterBody(&body, elapsed: elapsed)
        case .missile(let missile):
            advanceMissile(missile, elapsed: elapsed)
            return true
        case .chunks(var chunks):
            defer { effect = .chunks(chunks) }
            return advanceChunks(&chunks, elapsed: elapsed)
        default:
            return true
        }
    }

    /// `CE_TELEPORTERPUFFS`: the first puff keeps the frame count for all eight, which drift outward.
    private mutating func advanceTeleporterPuffs(_ puffs: inout ClientEffect.TeleporterPuffs, elapsed: Float) -> Bool {
        puffs.elapsed += elapsed
        // The C reads entity -1 when the first puff found no room; here the effect ends instead.
        guard let lead = puffs.entities.first ?? nil else { return false }
        var frame = clientEffects.entities[lead].frame
        while Double(puffs.elapsed) >= ClientEffects.animationFrameTime {
            frame += 1
            puffs.elapsed = Float(Double(puffs.elapsed) - ClientEffects.animationFrameTime)
        }
        clientEffects.entities[lead].frame = frame
        guard frame < frameCount(ofModel: clientEffects.entities[lead].model) else { return false }
        for (number, entity) in puffs.entities.enumerated() {
            // The C would move entity -1 for a puff that found no room.
            guard let entity else { continue }
            var pose = clientEffects.entities[entity]
            pose.origin += (elapsed / puffs.frameLength) * puffs.velocities[number]
            pose.frame = frame
            clientEffects.entities[entity] = pose
            link(pose)
        }
        return true
    }

    /// `CE_TELEPORTERBODY`: shrinks by 15 every `HX_FRAME_TIME` and turns 45 degrees every frame.
    private mutating func advanceTeleporterBody(_ body: inout ClientEffect.TeleporterBody, elapsed: Float) -> Bool {
        body.elapsed += elapsed
        // The C reads entity -1 when the body found no room; here the effect ends instead.
        guard let entity = body.entity else { return false }
        var pose = clientEffects.entities[entity]
        while Double(body.elapsed) >= ClientEffects.animationFrameTime {
            pose.scale -= 15
            body.elapsed = Float(Double(body.elapsed) - ClientEffects.animationFrameTime)
        }
        pose.angles.y += 45
        clientEffects.entities[entity] = pose
        guard pose.scale > 10 else { return false }
        link(pose)
        return true
    }

    /// `CE_BONESHARD`, `CE_BONESHRAPNEL`: flies and spins until the server ends it.
    private mutating func advanceMissile(_ missile: ClientEffect.Missile, elapsed: Float) {
        var pose = clientEffects.entities[missile.entity]
        pose.angles += elapsed * missile.angularVelocity
        pose.origin += elapsed * missile.velocity
        clientEffects.entities[missile.entity] = pose
        link(pose)
    }

    /// `CE_CHUNK`: pieces fall under gravity 500 and stop dead in anything but empty space; they shrink over
    /// their last three frames.
    private mutating func advanceChunks(_ chunks: inout ClientEffect.Chunks, elapsed: Float) -> Bool {
        chunks.remaining -= elapsed
        guard chunks.remaining >= 0 else { return false }
        for number in chunks.pieces.indices {
            // The C would move entity -1 for a piece that found no room.
            guard let entity = chunks.pieces[number].entity else { continue }
            var pose = clientEffects.entities[entity]
            let oldOrigin = pose.origin
            pose.origin += elapsed * chunks.pieces[number].velocity
            let isMoving = contents(at: pose.origin) == .empty
            if isMoving {
                pose.angles += elapsed * chunks.angularVelocities[number % 3]
            } else {
                pose.origin = oldOrigin
                chunks.pieces[number].velocity = .zero
            }
            if chunks.remaining < elapsed * 3 {
                // `ent->scale *= .7`: an `int` scaled in `double`.
                pose.scale = Int(Double(pose.scale) * 0.7)
            }
            clientEffects.entities[entity] = pose
            link(pose)
            chunks.pieces[number].velocity.z -= elapsed * 500
            if let trail = chunks.material.trail(isMoving: isMoving) {
                leaveTrail(from: oldOrigin, to: pose.origin, kind: trail)
            }
        }
        return true
    }
}
