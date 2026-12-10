// SPDX-License-Identifier: GPL-2.0-or-later
// Raven's R_PART.C effects that CL_TENT.C, CL_MAIN.C and cl_effect.c start: R_DarkFieldParticles, R_LavaSplash,
// R_TeleportSplash, R_RunQuakeEffect, R_SunStaffTrail, RiderParticle and GravityWellParticle. Trigonometry is
// taken in double, as C's sin, cos and M_PI promote it.
import Foundation
import HexenFoundation

extension GameClient {
    /// `R_DarkFieldParticles` (EF_DARKFIELD): a short burst of dark particles around `origin`.
    mutating func darkFieldParticles(around origin: SIMD3<Float>) {
        for i in stride(from: -16, to: 16, by: 8) {
            for j in stride(from: -16, to: 16, by: 8) {
                for k in stride(from: 0, to: 32, by: 8) {
                    guard sprayParticle(around: origin, offset: SIMD3(i, j, k), colorBase: 150, colorKind: .modulo6)
                    else { return }
                }
            }
        }
    }

    /// `R_TeleportSplash`: a cloud of short-lived sparks bursting out of a box.
    mutating func teleportSplash(at origin: SIMD3<Float>) {
        for i in stride(from: -16, to: 16, by: 4) {
            for j in stride(from: -16, to: 16, by: 4) {
                for k in stride(from: -24, to: 32, by: 4) {
                    guard sprayParticle(around: origin, offset: SIMD3(i, j, k), colorBase: 7, colorKind: .mask7)
                    else { return }
                }
            }
        }
    }

    /// How `sprayParticle` picks its colour: `rand()%6` or `rand()&7` added to the base.
    private enum SprayColor { case modulo6, mask7 }

    /// One particle of `R_DarkFieldParticles` or `R_TeleportSplash`; false when the pool is used up.
    private mutating func sprayParticle(
        around origin: SIMD3<Float>, offset: SIMD3<Int>, colorBase: Int, colorKind: SprayColor
    ) -> Bool {
        guard let slot = particles.allocate() else { return false }
        var particle = particles[slot]
        particle.die = Float(state.time + 0.2 + Double(randomNumber() & 7) * 0.02)
        let shade = colorKind == .modulo6 ? randomNumber() % 6 : randomNumber() & 7
        particle.color = Float(colorBase + shade)
        particle.kind = .slowGravity
        // The direction swaps the first two offsets; the position does not.
        let direction = SIMD3(Float(offset.y * 8), Float(offset.x * 8), Float(offset.z * 8))
        for axis in 0..<3 {
            particle.origin[axis] = origin[axis] + Float(offset[axis]) + Float(randomNumber() & 3)
        }
        let speed = Float(50 + (randomNumber() & 63))
        particle.velocity = CMath.normalized(direction) * speed
        particles[slot] = particle
        return true
    }

    /// `R_LavaSplash`: 1,024 particles thrown up from a square.
    mutating func lavaSplash(at origin: SIMD3<Float>) {
        for i in -16..<16 {
            for j in -16..<16 {
                guard let slot = particles.allocate() else { return }
                var particle = particles[slot]
                particle.die = Float(state.time + 2 + Double(randomNumber() & 31) * 0.02)
                particle.color = Float(224 + (randomNumber() & 7))
                particle.kind = .slowGravity
                var direction = SIMD3<Float>(0, 0, 256)
                direction.x = Float(j * 8 + (randomNumber() & 7))
                direction.y = Float(i * 8 + (randomNumber() & 7))
                particle.origin.x = origin.x + direction.x
                particle.origin.y = origin.y + direction.y
                particle.origin.z = origin.z + Float(randomNumber() & 63)
                let speed = Float(50 + (randomNumber() & 63))
                particle.velocity = CMath.normalized(direction) * speed
                particles[slot] = particle
            }
        }
    }

    /// `R_RunQuakeEffect`: 100 particles thrown up from a disc of radius `distance`.
    mutating func quakeEffect(at origin: SIMD3<Float>, distance: Float) {
        for _ in 0..<100 {
            guard let slot = particles.allocate() else { return }
            var particle = particles[slot]
            particle.die = Float(state.time + 0.3 * Double(randomNumber() % 5))
            // Two rand()s in one sum: the reference build's compiler calls them left to right.
            let low = randomNumber() & 3
            particle.color = Float(low + (randomNumber() % 3) * 16 + 13 * 16 + 256 + 11)
            particle.kind = .quake
            particle.ramp = 0
            let reach = distance * randomFraction()
            let turn = Double(randomFraction() * 2) * Double.pi
            particle.origin.x = Float(Double(origin.x) + cos(turn) * Double(reach))
            particle.origin.y = Float(Double(origin.y) + sin(turn) * Double(reach))
            // C sets the height from a fraction, then overwrites it; the fraction is still drawn.
            _ = randomFraction()
            particle.origin.z = origin.z
            particle.velocity.x = randomFraction() * 40 - 20
            particle.velocity.y = randomFraction() * 40 - 20
            particle.velocity.z = 65 * randomFraction() + 80
            particles[slot] = particle
        }
    }

    /// `R_SunStaffTrail`: sparks every 10 units from `source` toward `destination`. C advances the caller's
    /// `source` as it goes (CL_TENT.C passes the stream's own), so `source` ends where the last spark was.
    mutating func sunStaffTrail(from source: inout SIMD3<Float>, to destination: SIMD3<Float>) {
        let line = destination - source
        var length = CMath.length(line)
        let step = CMath.normalized(line)
        while length > 0 {
            length -= 10
            guard let slot = particles.allocate() else { return }
            var particle = particles[slot]
            particle.die = Float(state.time + 2)
            particle.ramp = Float(randomNumber() & 3)
            particle.color = ParticleSystem.Ramp.color(
                ParticleSystem.Ramp.spit, ParticleSystem.truncated(particle.ramp))
            particle.kind = .spit
            for axis in 0..<3 {
                particle.origin[axis] = source[axis] + Float((randomNumber() & 3) - 2)
            }
            particle.velocity.x = Float(randomNumber() % 10 - 5)
            particle.velocity.y = Float(randomNumber() % 10 - 5)
            particle.velocity.z = Float(randomNumber() % 10)
            particles[slot] = particle
            source += step
        }
    }

    /// `RiderParticle`: `count` particles on a ring around `origin` that the Rider's death pulls in.
    mutating func riderParticles(count: Int, around origin: SIMD3<Float>) {
        particles.riderOrigin = origin
        for _ in 0..<max(count, 0) {
            guard let slot = particles.allocate() else { return }
            var particle = particles[slot]
            particle.die = Float(state.time + 4)
            particle.color = 256 + 16 + 15
            particle.kind = .riderDeath
            particle.ramp = 0
            placeOnRing(&particle, around: origin)
            particles[slot] = particle
        }
    }

    /// `GravityWellParticle`: like `RiderParticle`, in 16 shades from `color`.
    mutating func gravityWellParticles(count: Int, around origin: SIMD3<Float>, color: Int) {
        particles.riderOrigin = origin
        for _ in 0..<max(count, 0) {
            guard let slot = particles.allocate() else { return }
            var particle = particles[slot]
            particle.die = Float(state.time + 4)
            particle.color = Float(color + (randomNumber() & 15))
            particle.kind = .gravityWell
            particle.ramp = 0
            placeOnRing(&particle, around: origin)
            particles[slot] = particle
        }
    }

    /// The placement `RiderParticle` and `GravityWellParticle` share. The angle is degrees divided by 2π, and
    /// `300 + rand() & 255` masks the sum, as C's precedence has it.
    private mutating func placeOnRing(_ particle: inout ParticleSystem.Record, around origin: SIMD3<Float>) {
        particle.origin = origin
        let angle = Float(Double(randomNumber() % 360) / (2 * Double.pi))
        let radius = Float((300 + randomNumber()) & 255)
        particle.origin.x = Float(Double(particle.origin.x) + sin(Double(angle)) * Double(radius))
        particle.origin.y = Float(Double(particle.origin.y) + cos(Double(angle)) * Double(radius))
        particle.origin.z += Float((randomNumber() & 255) - 30)
        particle.velocity.x = Float((randomNumber() & 255) - 127)
        particle.velocity.y = Float((randomNumber() & 255) - 127)
        particle.velocity.z = Float((randomNumber() & 255) - 127)
    }
}
