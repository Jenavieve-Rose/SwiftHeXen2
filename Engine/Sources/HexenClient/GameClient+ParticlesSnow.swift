// SPDX-License-Identifier: GPL-2.0-or-later
// Raven's R_PART.C snow: R_SnowEffect, which cl_effect.c's CE_SNOW calls, and the pt_snow branch of
// R_UpdateParticles. The software build's flake sizes are used (GLQUAKE is not defined in the reference build).
// The cvars snow_active and snow_flurry are read as their default, 1.
import HexenAssets
import HexenFoundation

extension GameClient {
    /// `R_SnowEffect`: `count` flakes along the top of the box from `minimum` to `maximum`, drifting along
    /// `direction`. Throws where C stops the program: when no flake position at the top of the box is empty.
    mutating func snowEffect(
        from minimum: SIMD3<Float>, to maximum: SIMD3<Float>, flags: ParticleSystem.SnowFlags,
        direction: SIMD3<Float>, count: Int
    ) throws(ProtocolViolation) {
        for _ in 0..<max(count, 0) {
            guard let slot = particles.allocate() else { return }
            var particle = particles[slot]
            particle.velocity.x = direction.x
            particle.velocity.y = direction.y
            particle.velocity.z = direction.z * Float((randomNumber() & 15) + 7) / 10
            particle.flags = flags
            // The mixed test draws only when the flake is not already fluffy, as C's `||` short-circuits.
            if flags.contains(.fluffy) || (flags.contains(.mixed) && randomNumber() & 3 != 0) {
                particle.count = UInt8((randomNumber() & 3) + 2)
            } else {
                particle.count = 1
            }
            particle.color = Float(flags.contains(.halfBright) ? 26 + randomNumber() % 5 : 18 + randomNumber() % 12)
            if !flags.contains(.noTranslucency) { particle.color += 256 }
            particle.die = Float(state.time + 7)
            particle.ramp = Float(randomNumber() & 3)
            particle.kind = .snow
            placeFlake(&particle, from: minimum, to: maximum)
            particle.origin.z = maximum.z
            var tries = 50
            while contents(at: particle.origin) != .empty && tries != 0 {
                placeFlake(&particle, from: minimum, to: maximum)
                tries -= 1
            }
            particle.minimumOrigin = minimum
            particle.maximumOrigin = maximum
            particles[slot] = particle
            guard contents(at: particle.origin) == .empty else {
                throw ProtocolViolation("Snow entity top plane is not in an empty area (sorry!)")
            }
        }
    }

    /// A random point across the box's width and depth.
    private mutating func placeFlake(
        _ particle: inout ParticleSystem.Record, from minimum: SIMD3<Float>, to maximum: SIMD3<Float>
    ) {
        let width = ParticleSystem.truncated(maximum.x - minimum.x)
        particle.origin.x = minimum.x + Float(ParticleSystem.remainder(randomNumber(), dividingBy: width))
        let depth = ParticleSystem.truncated(maximum.y - minimum.y)
        particle.origin.y = minimum.y + Float(ParticleSystem.remainder(randomNumber(), dividingBy: depth))
    }

    /// `R_UpdateParticles` for `pt_snow`: a resting flake fades out; a falling one swirls, falls and, on
    /// landing, steps back out of the solid and rests.
    mutating func moveSnowFlake(_ particle: inout ParticleSystem.Record, frameTime: Float) {
        let velocity = particle.velocity
        guard velocity.x != 0 || velocity.y != 0 || velocity.z != 0 else {
            if particle.color == 256 + 31 {
                particle.die = -1
            } else {
                particle.ramp += 1
                if particle.ramp >= 7 {
                    particle.color += 1
                    particle.ramp = 0
                }
            }
            return
        }
        if randomNumber() & 31 != 0 { swirl(&particle) }
        let travel = particle.velocity * frameTime
        particle.origin += travel
        if particle.flags.contains(.inBounds) {
            let low = particle.minimumOrigin
            let high = particle.maximumOrigin
            let origin = particle.origin
            if origin.x < low.x || origin.x > high.x || origin.y < low.y || origin.y > high.y || origin.z < low.z
                || origin.z > high.z
            {
                particle.die = -1
            }
        } else if contents(at: particle.origin) != .empty {
            land(&particle, travel: travel)
        }
    }

    /// The flurry: a new random direction at the same speed. The vertical turn is skipped one time in eight
    /// unless the flake is rising faster than 10.
    private mutating func swirl(_ particle: inout ParticleSystem.Record) {
        let velocity = particle.velocity
        let speed = CMath.squareRoot(velocity.x * velocity.x + velocity.y * velocity.y + velocity.z * velocity.z)
        var turned = velocity
        turned.x = Float(Double(turned.x) + randomSwing())
        turned.y = Float(Double(turned.y) + randomSwing())
        if randomNumber() & 7 != 0 || velocity.z > 10 {
            turned.z = Float(Double(turned.z) + randomSwing())
        }
        particle.velocity = CMath.normalized(turned) * speed
    }

    /// `((rand()*(2.0/RAND_MAX)) - 1)*30`, in double.
    private mutating func randomSwing() -> Double {
        (Double(randomNumber()) * (2.0 / Double(HexenRandomGenerator.maximum)) - 1) * 30
    }

    /// A flake that hit something: freed if it must not melt, else backed out in fifths of its last move (at
    /// most six) and stopped.
    private func land(_ particle: inout ParticleSystem.Record, travel: SIMD3<Float>) {
        guard !particle.flags.contains(.noMelt) else {
            particle.die = -1
            return
        }
        particle.velocity = travel * 0.2
        var tries = 6
        while contents(at: particle.origin) != .empty {
            particle.origin -= particle.velocity
            tries -= 1
            if tries == 0 {
                particle.die = -1
                break
            }
        }
        particle.velocity = .zero
        particle.ramp = 0
    }
}
