// SPDX-License-Identifier: GPL-2.0-or-later
// Raven's R_PART.C R_UpdateParticles, and the kill pass and per-particle shapes of the software build's
// R_DrawParticles. sv_gravity is read as its default, 800: the client's copy of the cvar, which HeXen II's
// programs never change on the client.
import HexenFoundation

extension GameClient {
    /// The per-frame rates `R_UpdateParticles` computes once: `time1` to `time4`, `grav`, `grav2`, `dvel` and
    /// `percent`. Products with double constants are taken in double and stored as floats, as in C.
    struct ParticleRates {
        static let gravity: Float = 800

        let frameTime: Float
        let time1: Float
        let time2: Float
        let time3: Float
        let time4: Float
        let gravity: Float
        let halfGravity: Float
        let dampening: Float
        /// The frame's length in HeXen II's 20 Hz game frames (`HX_FRAME_TIME`).
        let percent: Float

        init(frameTime: Float) {
            self.frameTime = frameTime
            time4 = frameTime * 20
            time3 = frameTime * 15
            time2 = frameTime * 10
            time1 = frameTime * 5
            gravity = Float(Double(frameTime * Self.gravity) * 0.05)
            halfGravity = Float(Double(frameTime * Self.gravity) * 0.025)
            dampening = 4 * frameTime
            percent = Float(Double(frameTime) / 0.05)
        }
    }

    /// `R_UpdateParticles`: frees expired particles, then moves and fades the rest, newest first.
    mutating func updateParticles() {
        guard !isDisconnected else { return }
        let rates = ParticleRates(frameTime: frameTime)
        particles.removeExpired(before: state.time)
        var cursor = particles.firstActive
        while let index = cursor {
            var particle = particles[index]
            switch particle.kind {
            case .rain: fall(&particle, frameTime: rates.frameTime)
            case .snow: moveSnowFlake(&particle, frameTime: rates.frameTime)
            default: particle.origin += particle.velocity * rates.frameTime
            }
            if let kind = particle.kind { advance(&particle, kind: kind, rates: rates) }
            particles[index] = particle
            cursor = particles.next(after: index)
        }
    }

    /// A raindrop moves as the four streak steps it is drawn with, then the rest of the frame less 4 ms.
    private func fall(_ particle: inout ParticleSystem.Record, frameTime: Float) {
        let step = Self.rainStep(particle.velocity)
        for _ in 0..<4 { particle.origin += step }
        let remaining = Double(frameTime) - 0.004
        for axis in 0..<3 {
            particle.origin[axis] = Float(Double(particle.origin[axis]) + Double(particle.velocity[axis]) * remaining)
        }
    }

    /// `p->vel[n]*.001`: a raindrop's streak step.
    static func rainStep(_ velocity: SIMD3<Float>) -> SIMD3<Float> {
        SIMD3(Float(Double(velocity.x) * 0.001), Float(Double(velocity.y) * 0.001), Float(Double(velocity.z) * 0.001))
    }

    /// `R_UpdateParticles`' switch on the particle's type.
    private func advance(_ particle: inout ParticleSystem.Record, kind: ParticleSystem.Kind, rates: ParticleRates) {
        typealias Ramp = ParticleSystem.Ramp
        switch kind {
        case .plain, .rain, .snow, .blob, .blob2: break
        case .fire:
            Self.ramp(&particle, by: rates.time1, limit: 6, table: Ramp.fire)
            particle.velocity.z += rates.gravity
        case .explode, .explode2, .coloredExplode, .coloredExplode2: Self.explode(&particle, kind: kind, rates: rates)
        // pt_grav adds more only in Quake II builds; HeXen II's falls through to pt_slowgrav.
        case .gravity, .slowGravity: particle.velocity.z -= rates.gravity
        case .fastGravity: particle.velocity.z -= rates.gravity * 4
        case .fireball: Self.ramp(&particle, by: rates.time3, limit: 16, table: Ramp.fireball)
        case .acidBall: Self.acid(&particle, rates: rates)
        case .spit: Self.ramp(&particle, by: rates.time3, limit: 16, table: Ramp.spit)
        case .ice:
            Self.ramp(&particle, by: rates.time4, limit: 16, table: Ramp.ice)
            particle.velocity.z -= rates.gravity
        case .spell: Self.ramp(&particle, by: rates.time2, limit: 16, table: Ramp.spell)
        case .test: Self.test(&particle, rates: rates)
        case .quake:
            particle.velocity.x = Float(Double(particle.velocity.x) * 1.05)
            particle.velocity.y = Float(Double(particle.velocity.y) * 1.05)
            particle.velocity.z -= rates.gravity * 4
        case .riderDeath, .gravityWell: pull(&particle, kind: kind, rates: rates)
        case .setStaff: Self.setStaff(&particle, rates: rates)
        case .redFire: Self.redFire(&particle, rates: rates)
        case .vorpal, .magicMissile, .boneShard, .scarab, .darken: Self.darken(&particle, kind: kind, rates: rates)
        }
    }

    /// Adds `amount` to the ramp; from `limit` the particle dies, below it takes the ramp's colour.
    private static func ramp(_ particle: inout ParticleSystem.Record, by amount: Float, limit: Int, table: [Int]) {
        particle.ramp += amount
        let step = ParticleSystem.truncated(particle.ramp)
        if step >= limit {
            particle.die = -1
        } else {
            particle.color = ParticleSystem.Ramp.color(table, step)
        }
    }

    /// `pt_explode`, `pt_explode2`, `pt_c_explode` and `pt_c_explode2`: the first of each pair speeds up and
    /// ramps by `time2`, the second slows and ramps by `time3`; the coloured ones darken instead of ramping.
    private static func explode(
        _ particle: inout ParticleSystem.Record, kind: ParticleSystem.Kind, rates: ParticleRates
    ) {
        let isFirst = kind == .explode || kind == .coloredExplode
        let amount = isFirst ? rates.time2 : rates.time3
        if kind == .explode || kind == .explode2 {
            ramp(
                &particle, by: amount, limit: 8,
                table: isFirst ? ParticleSystem.Ramp.explode : ParticleSystem.Ramp.explode2)
        } else {
            particle.ramp += amount
            if ParticleSystem.truncated(particle.ramp) >= 8 {
                particle.die = -1
            } else if amount != 0 {
                particle.color -= isFirst ? 1 : 2
            }
        }
        for axis in 0..<3 {
            if isFirst {
                particle.velocity[axis] += particle.velocity[axis] * rates.dampening
            } else {
                particle.velocity[axis] -= particle.velocity[axis] * rates.frameTime
            }
        }
        particle.velocity.z -= rates.gravity
    }

    private static func acid(_ particle: inout ParticleSystem.Record, rates: ParticleRates) {
        particle.ramp = Float(Double(particle.ramp) + Double(rates.time4) * 1.4)
        let step = ParticleSystem.truncated(particle.ramp)
        if step >= 23 {
            particle.die = -1
        } else if step >= 15 {
            particle.color = ParticleSystem.Ramp.color(ParticleSystem.Ramp.acidBallLate, step - 15)
        } else {
            particle.color = ParticleSystem.Ramp.color(ParticleSystem.Ramp.acidBall, step)
        }
        particle.velocity.z -= rates.gravity
    }

    private static func test(_ particle: inout ParticleSystem.Record, rates: ParticleRates) {
        particle.velocity.z = Float(Double(particle.velocity.z) + 1.3)
        particle.ramp += rates.time3
        let step = ParticleSystem.truncated(particle.ramp)
        if step >= 13 || (step > 10 && ParticleSystem.truncated(particle.velocity.z) < 20) {
            particle.die = -1
        } else {
            particle.color = ParticleSystem.Ramp.color(ParticleSystem.Ramp.test, step)
        }
    }

    /// `pt_rd` and `pt_gravwell`: drawn toward `rider_origin`, faster as the ramp nears its end.
    private func pull(_ particle: inout ParticleSystem.Record, kind: ParticleSystem.Kind, rates: ParticleRates) {
        guard rates.frameTime != 0 else { return }
        let end: Float = kind == .riderDeath ? 50 : 35
        particle.ramp += rates.percent
        if ParticleSystem.truncated(particle.ramp) > Int(end) {
            particle.ramp = end
            particle.die = -1
        }
        // 256+16+16 - (p->ramp/(50/16)): the integer division makes the divisor 3.
        if kind == .riderDeath { particle.color = 256 + 16 + 16 - particle.ramp / 3 }
        let toward = particles.riderOrigin - particle.origin
        let share = 1 / (end + 1 - particle.ramp)
        particle.origin += toward * share
    }

    private static func setStaff(_ particle: inout ParticleSystem.Record, rates: ParticleRates) {
        ramp(&particle, by: rates.time1, limit: 16, table: ParticleSystem.Ramp.setStaff)
        let growth = 1.08 * Double(rates.percent)
        particle.velocity.x = Float(Double(particle.velocity.x) * growth)
        particle.velocity.y = Float(Double(particle.velocity.y) * growth)
        particle.velocity.z -= rates.halfGravity
    }

    private static func redFire(_ particle: inout ParticleSystem.Record, rates: ParticleRates) {
        particle.ramp += rates.frameTime * 3
        let step = ParticleSystem.truncated(particle.ramp)
        if step >= 8 {
            particle.die = -1
        } else {
            particle.color = ParticleSystem.Ramp.color(ParticleSystem.Ramp.redFire, step) + 256
        }
        particle.velocity.x = Float(Double(particle.velocity.x) * 0.9)
        particle.velocity.y = Float(Double(particle.velocity.y) * 0.9)
        particle.velocity.z += rates.gravity / 2
    }

    /// The kinds that step their colour down by one each frame until it reaches an end colour.
    private static func darken(_ particle: inout ParticleSystem.Record, kind: ParticleSystem.Kind, rates: ParticleRates)
    {
        if kind == .darken { particle.velocity.z -= rates.gravity }
        particle.color -= 1
        let color = ParticleSystem.truncated(particle.color)
        switch kind {
        case .vorpal: if color <= 37 + 256 { particle.die = -1 }
        case .magicMissile:
            if color < 149 { particle.color = 149 }
            particle.ramp += rates.time1
            if ParticleSystem.truncated(particle.ramp) > 16 { particle.die = -1 }
        case .boneShard: if color < 368 { particle.die = -1 }
        case .scarab: if color < 250 { particle.die = -1 }
        default: if ParticleSystem.darkenEndColors.contains(particle.color) { particle.die = -1 }
        }
    }

    /// `R_DrawParticles`: frees expired particles, then returns the rest newest first, each with the points the
    /// software build draws for it.
    mutating func drawableParticles() -> [Particle] {
        particles.removeExpired(before: state.time)
        return particles.activeIndices.map { index in
            let record = particles[index]
            let shape: Particle.Shape =
                switch record.kind {
                case .rain: .streak(step: Self.rainStep(record.velocity))
                case .snow: .flake(dots: Int(record.count))
                default: .dot
                }
            return Particle(origin: record.origin, color: ParticleSystem.truncated(record.color), shape: shape)
        }
    }
}
