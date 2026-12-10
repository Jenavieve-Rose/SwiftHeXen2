// SPDX-License-Identifier: GPL-2.0-or-later
// Raven's R_PART.C, the particle effects messages start: R_ParseParticleEffect to R_ParseParticleEffect4,
// R_RunParticleEffect to R_RunParticleEffect4, R_ParticleExplosion, R_ColoredParticleExplosion and R_RainEffect.
// Every rand() is one randomNumber(), drawn in C's order; sums with cl.time are taken in double, as C promotes
// them, and stored as floats.
import HexenFoundation

extension GameClient {
    /// `R_ParseParticleEffect` to `R_ParseParticleEffect4`, and `CL_ParticleExplosion` (Cl_parse.c).
    mutating func runParticleBurst(_ burst: ParticleBurst) {
        switch burst {
        case .puff(let origin, let direction, let count, let color):
            // The parser already turned a count of 255 into 1,024.
            runParticleEffect(at: origin, direction: direction, color: color, count: count)
        case .velocityRange(let origin, let minimum, let maximum, let color, let kind, let count):
            runParticleEffect(
                at: origin, velocityFrom: minimum, to: maximum, color: color, kind: kind, count: count)
        case .box(let origin, let size, let color, let kind, let count):
            runParticleEffect(at: origin, box: size, color: color, kind: kind, count: count)
        case .sphere(let origin, let radius, let color, let kind, let count):
            runParticleEffect(at: origin, radius: radius, color: color, kind: kind, count: count)
        case .explosion(let origin, let color, let radius, let counter):
            coloredParticleExplosion(at: origin, color: color, radius: radius, count: counter)
        }
    }

    /// `CL_ParseRainEffect` (Cl_parse.c).
    mutating func runRainEffect(_ rain: RainEffect) {
        rainEffect(
            at: rain.origin, size: rain.size, drift: rain.horizontalDirection, color: rain.color, count: rain.count)
    }

    /// `rand()*(1.0/RAND_MAX)`, computed in double and stored in a float.
    mutating func randomFraction() -> Float {
        Float(Double(randomNumber()) * (1.0 / Double(HexenRandomGenerator.maximum)))
    }

    /// `R_RunParticleEffect`: a puff of `count` particles, or a full explosion when `count` is 1,024. HeXen II
    /// ignores `color` here: every puff is the same grey.
    mutating func runParticleEffect(at origin: SIMD3<Float>, direction: SIMD3<Float>, color: Int, count: Int) {
        for number in 0..<max(count, 0) {
            guard let slot = particles.allocate() else { return }
            var particle = particles[slot]
            if count == 1024 {
                makeExplosionParticle(&particle, number: number, at: origin)
            } else {
                particle.die = Float(state.time + 0.1 * Double(randomNumber() % 5))
                particle.color = Float(256 + 16 + 12 + (randomNumber() & 3))
                particle.kind = .slowGravity
                for axis in 0..<3 {
                    particle.origin[axis] = origin[axis] + Float((randomNumber() & 15) - 8)
                    particle.velocity[axis] = direction[axis] * 15
                }
            }
            particles[slot] = particle
        }
    }

    /// `R_ParticleExplosion`: 1,024 particles in two fading kinds.
    mutating func particleExplosion(at origin: SIMD3<Float>) {
        for number in 0..<1024 {
            guard let slot = particles.allocate() else { return }
            var particle = particles[slot]
            makeExplosionParticle(&particle, number: number, at: origin)
            particles[slot] = particle
        }
    }

    /// One particle of `R_ParticleExplosion`, which `R_RunParticleEffect` repeats for a count of 1,024.
    private mutating func makeExplosionParticle(
        _ particle: inout ParticleSystem.Record, number: Int, at origin: SIMD3<Float>
    ) {
        particle.die = Float(state.time + 5)
        particle.color = Float(ParticleSystem.Ramp.explode[0])
        particle.ramp = Float(randomNumber() & 3)
        particle.kind = number & 1 != 0 ? .explode : .explode2
        for axis in 0..<3 {
            particle.origin[axis] = origin[axis] + Float((randomNumber() & 31) - 16)
            particle.velocity[axis] = Float((randomNumber() & 511) - 256)
        }
    }

    /// `R_RunParticleEffect2`: velocities spread between `minimum` and `maximum`.
    mutating func runParticleEffect(
        at origin: SIMD3<Float>, velocityFrom minimum: SIMD3<Float>, to maximum: SIMD3<Float>, color: Int,
        kind: Int, count: Int
    ) {
        for _ in 0..<max(count, 0) {
            guard let slot = particles.allocate() else { return }
            var particle = particles[slot]
            startTwoSecondParticle(&particle, color: color, kind: kind)
            for axis in 0..<3 {
                let fraction = randomFraction()
                particle.origin[axis] = origin[axis] + Float((randomNumber() & 8) - 4)
                particle.velocity[axis] = minimum[axis] + (maximum[axis] - minimum[axis]) * fraction
            }
            particles[slot] = particle
        }
    }

    /// `R_RunParticleEffect3`: velocities spread across a box.
    mutating func runParticleEffect(at origin: SIMD3<Float>, box: SIMD3<Float>, color: Int, kind: Int, count: Int) {
        for _ in 0..<max(count, 0) {
            guard let slot = particles.allocate() else { return }
            var particle = particles[slot]
            startTwoSecondParticle(&particle, color: color, kind: kind)
            for axis in 0..<3 {
                let fraction = randomFraction()
                particle.origin[axis] = origin[axis] + Float((randomNumber() & 15) - 8)
                particle.velocity[axis] = box[axis] * fraction * 2 - box[axis]
            }
            particles[slot] = particle
        }
    }

    /// `R_RunParticleEffect4`: velocities spread across a cube of `radius`.
    mutating func runParticleEffect(at origin: SIMD3<Float>, radius: Float, color: Int, kind: Int, count: Int) {
        for _ in 0..<max(count, 0) {
            guard let slot = particles.allocate() else { return }
            var particle = particles[slot]
            startTwoSecondParticle(&particle, color: color, kind: kind)
            for axis in 0..<3 {
                let fraction = randomFraction()
                particle.origin[axis] = origin[axis] + Float((randomNumber() & 15) - 8)
                particle.velocity[axis] = radius * fraction * 2 - radius
            }
            particles[slot] = particle
        }
    }

    /// What `R_RunParticleEffect2` to `4` set before placing a particle.
    private func startTwoSecondParticle(_ particle: inout ParticleSystem.Record, color: Int, kind: Int) {
        particle.die = Float(state.time + 2)
        particle.color = Float(color)
        particle.setKind(code: kind)
        particle.ramp = 0
    }

    /// `R_ColoredParticleExplosion`: `count` particles of one colour that darken as they fly.
    mutating func coloredParticleExplosion(at origin: SIMD3<Float>, color: Int, radius: Int, count: Int) {
        for number in 0..<max(count, 0) {
            guard let slot = particles.allocate() else { return }
            var particle = particles[slot]
            particle.die = Float(state.time + 3)
            particle.color = Float(color)
            particle.ramp = Float(randomNumber() & 3)
            particle.kind = number & 1 != 0 ? .coloredExplode : .coloredExplode2
            for axis in 0..<3 {
                let spread = ParticleSystem.remainder(randomNumber(), dividingBy: radius &* 2) - radius
                particle.origin[axis] = origin[axis] + Float(spread)
                particle.velocity[axis] = Float((randomNumber() & 511) - 256)
            }
            particles[slot] = particle
        }
    }

    /// `R_RainEffect`: `count` drops from the top of a box, each living until it has fallen the box's height.
    /// `drift` is `x_dir` and `y_dir`, whole numbers used as a velocity.
    mutating func rainEffect(at origin: SIMD3<Float>, size: SIMD3<Float>, drift: SIMD2<Int>, color: Int, count: Int) {
        for _ in 0..<max(count, 0) {
            guard let slot = particles.allocate() else { return }
            var particle = particles[slot]
            particle.velocity.x = Float(drift.x)
            particle.velocity.y = Float(drift.y)
            particle.velocity.z = Float(-(randomNumber() % 956))
            if particle.velocity.z > -256 { particle.velocity.z += -256 }
            let fallTime = -(size.z / particle.velocity.z)
            particle.color = Float(color)
            particle.die = Float(state.time + Double(fallTime))
            particle.ramp = Float(randomNumber() & 3)
            particle.kind = .rain
            let width = ParticleSystem.truncated(size.x)
            particle.origin.x = origin.x + Float(ParticleSystem.remainder(randomNumber(), dividingBy: width))
            let depth = ParticleSystem.truncated(size.y)
            particle.origin.y = origin.y + Float(ParticleSystem.remainder(randomNumber(), dividingBy: depth))
            particle.origin.z = origin.z
            particles[slot] = particle
        }
    }
}
