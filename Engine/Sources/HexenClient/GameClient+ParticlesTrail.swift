// SPDX-License-Identifier: GPL-2.0-or-later
// Raven's R_PART.C R_RocketTrail: the particles a moving model leaves along the line it moved this frame.
import HexenFoundation

extension GameClient {
    /// `R_RocketTrail`: particles every few units from `start` to `end`.
    mutating func leaveTrail(from start: SIMD3<Float>, to end: SIMD3<Float>, kind: TrailKind) {
        let line = end - start
        var length = CMath.length(line)
        let direction = CMath.normalized(line)
        var step = direction
        var spacing: Float = 1
        var lifetime: Float = 2
        switch kind {
        case .spit: break
        case .ice:
            spacing *= 5 * 3
            step *= 5 * 3
        case .acidBall:
            // The spacing grows but the step does not, so acid trails bunch up.
            spacing = 5
            lifetime = 0.8
        default:
            spacing = 3
            step *= 3
        }
        var position = start
        while length > 0 {
            length -= spacing
            guard let slot = particles.allocate() else { return }
            var particle = particles[slot]
            particle.velocity = .zero
            particle.die = Float(state.time + Double(lifetime))
            if shapeTrailParticle(&particle, kind: kind, at: position, direction: direction) {
                length -= spacing
            }
            particles[slot] = particle
            position += step
        }
    }

    /// One trail particle's kind, colour, position and velocity. Returns true for the kinds that skip a step.
    private mutating func shapeTrailParticle(
        _ particle: inout ParticleSystem.Record, kind: TrailKind, at start: SIMD3<Float>, direction: SIMD3<Float>
    ) -> Bool {
        switch kind {
        case .rocket, .smoke, .blood, .slightBlood:
            smokeOrBlood(&particle, kind: kind, at: start)
            return kind == .slightBlood
        case .tracer, .tracer2:
            tracer(&particle, kind: kind, at: start, direction: direction)
        case .bloodShot:
            particle.kind = .darken
            particle.color = Float(136 + (randomNumber() & 5))
            scatter(&particle, around: start, mask: 3)
            return true
        case .voorTrail:
            particle.color = Float(9 * 16 + 8 + (randomNumber() & 3))
            particle.kind = .plain
            particle.die = Float(state.time + 0.3)
            for axis in 0..<3 { particle.origin[axis] = start[axis] + Float((randomNumber() & 15) - 8) }
        case .fireball, .acidBall, .ice, .spit, .spell:
            spellBall(&particle, kind: kind, at: start, direction: direction)
        case .vorpal, .setStaff, .magicMissile, .boneShard, .scarab:
            weaponTrail(&particle, kind: kind, at: start)
        }
        return false
    }

    /// `origin = start + ((rand()&mask)-(mask+1)/2)` on each axis.
    private mutating func scatter(_ particle: inout ParticleSystem.Record, around start: SIMD3<Float>, mask: Int) {
        for axis in 0..<3 { particle.origin[axis] = start[axis] + Float((randomNumber() & mask) - (mask + 1) / 2) }
    }

    private mutating func smokeOrBlood(_ particle: inout ParticleSystem.Record, kind: TrailKind, at start: SIMD3<Float>)
    {
        switch kind {
        case .rocket, .smoke:
            particle.ramp = Float((randomNumber() & 3) + (kind == .smoke ? 2 : 0))
            particle.color = ParticleSystem.Ramp.color(
                ParticleSystem.Ramp.fire, ParticleSystem.truncated(particle.ramp))
            particle.kind = .fire
        default:
            particle.kind = .slowGravity
            particle.color = Float(134 + (randomNumber() & 7))
        }
        for axis in 0..<3 { particle.origin[axis] = start[axis] + Float(randomNumber() % 6 - 3) }
    }

    /// Tracers alternate sideways, by the shared `tracercount`.
    private mutating func tracer(
        _ particle: inout ParticleSystem.Record, kind: TrailKind, at start: SIMD3<Float>, direction: SIMD3<Float>
    ) {
        particle.die = Float(state.time + 0.5)
        particle.kind = .plain
        if kind == .tracer {
            particle.color = Float(130 + (randomNumber() & 6))
        } else {
            particle.color = Float(230 + ((particles.tracerCount & 4) << 1))
        }
        particles.tracerCount &+= 1
        particle.origin = start
        if particles.tracerCount & 1 != 0 {
            particle.velocity.x = 30 * direction.y
            particle.velocity.y = 30 * -direction.x
        } else {
            particle.velocity.x = 30 * -direction.y
            particle.velocity.y = 30 * direction.x
        }
    }

    /// The glowing balls: fireball, acid, ice, spit and spell.
    private mutating func spellBall(
        _ particle: inout ParticleSystem.Record, kind: TrailKind, at start: SIMD3<Float>, direction: SIMD3<Float>
    ) {
        typealias Ramp = ParticleSystem.Ramp
        particle.ramp = Float(randomNumber() & 3)
        let step = ParticleSystem.truncated(particle.ramp)
        switch kind {
        case .fireball: (particle.color, particle.kind) = (Ramp.color(Ramp.fireball, step), .fireball)
        case .acidBall:
            (particle.color, particle.kind) = (Ramp.color(Ramp.acidBall, step), .acidBall)
            particle.die = Float(state.time + 0.5)
        case .ice: (particle.color, particle.kind) = (Ramp.color(Ramp.ice, step), .ice)
        case .spit: (particle.color, particle.kind) = (Ramp.color(Ramp.spit, step), .spit)
        default: (particle.color, particle.kind) = (Ramp.color(Ramp.spit, step), .spell)
        }
        scatter(&particle, around: start, mask: 3)
        // The spell's trail rises from the model's centre; the others are lifted to match their models.
        if kind != .spell { particle.origin.z += 2 }
        let (spread, sinkBase, sinkSpread): (Int, Int, Int) =
            switch kind {
            case .fireball: (200, 100, 200)
            case .acidBall: (40, 20, 40)
            case .ice: (16, 40, 20)
            default: (10, 0, 10)
            }
        particle.velocity.x = Float(randomNumber() % spread - spread / 2)
        particle.velocity.y = Float(randomNumber() % spread - spread / 2)
        particle.velocity.z = Float(randomNumber() % sinkSpread - sinkBase)
        if kind == .spell {
            // C draws the three velocities above, then replaces them with a drift backwards.
            particle.velocity = SIMD3(direction.x * -10, direction.y * -10, direction.z * -10)
        }
    }

    /// The weapon missiles: vorpal, set staff, magic missile, bone shard and scarab.
    private mutating func weaponTrail(_ particle: inout ParticleSystem.Record, kind: TrailKind, at start: SIMD3<Float>)
    {
        switch kind {
        case .vorpal:
            particle.kind = .vorpal
            particle.color = Float(44 + (randomNumber() & 3) + 256)
            spreadAcross(&particle, around: start, horizontal: 48, vertical: nil)
        case .setStaff:
            particle.kind = .setStaff
            particle.color = Float(ParticleSystem.Ramp.setStaff[0])
            particle.ramp = Float(randomNumber() & 3)
            spreadAcross(&particle, around: start, horizontal: 6, vertical: 10)
            particle.velocity.x = Float((randomNumber() & 7) - 4)
            particle.velocity.y = Float((randomNumber() & 7) - 4)
        case .magicMissile, .boneShard:
            if kind == .magicMissile {
                particle.kind = .magicMissile
                particle.color = Float(148 + (randomNumber() & 11))
                particle.ramp = Float(randomNumber() & 3)
            } else {
                particle.kind = .boneShard
                particle.color = Float(368 + (randomNumber() & 16))
            }
            spreadAcross(&particle, around: start, horizontal: 48, vertical: 48)
            particle.velocity.z = Float(-((randomNumber() & 15) + 8))
        default:
            particle.kind = .scarab
            particle.color = Float(250 + (randomNumber() & 3))
            for axis in 0..<3 { particle.origin[axis] = start[axis] + Float(randomNumber() & 7) }
            particle.velocity.z = Float(-(randomNumber() & 7))
        }
    }

    /// `start + (rand()%size - size/2)` across, then up and down by `vertical` the same way; the vorpal trail's
    /// height (`nil`) is `(rand()&15)-8` instead.
    private mutating func spreadAcross(
        _ particle: inout ParticleSystem.Record, around start: SIMD3<Float>, horizontal: Int, vertical: Int?
    ) {
        for axis in 0..<2 { particle.origin[axis] = start[axis] + Float(randomNumber() % horizontal - horizontal / 2) }
        if let vertical {
            particle.origin.z = start.z + Float(randomNumber() % vertical - vertical / 2)
        } else {
            particle.origin.z = start.z + Float((randomNumber() & 15) - 8)
        }
    }
}
