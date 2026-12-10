// SPDX-License-Identifier: GPL-2.0-or-later
// Raven's particle_t, ptype_t (D_IFACE.H), the SFL_* snow flags and the colour ramps of R_PART.C.

extension ParticleSystem {
    /// One particle as the simulation keeps it (`particle_t`). Fields are floats where C's are.
    struct Record: Sendable, Equatable {
        var origin = SIMD3<Float>.zero
        /// A palette index kept as a float, as C keeps it: some kinds fade it by fractions.
        var color: Float = 0
        var velocity = SIMD3<Float>.zero
        /// `min_org` and `max_org`: the box a snow flake falls in.
        var minimumOrigin = SIMD3<Float>.zero
        var maximumOrigin = SIMD3<Float>.zero
        var ramp: Float = 0
        /// Client time after which the particle is freed; -1 frees it at the next pass.
        var die: Float = 0
        /// The `type` byte; `nil` for a byte that names no kind, which moves but never changes (a server may
        /// send any byte through `svc_particle2` to `svc_particle4`).
        var kind: Kind? = .plain
        var flags = SnowFlags()
        /// How many points a snow flake draws.
        var count: UInt8 = 0

        /// `p->type = effect`: the effect number truncated to a byte.
        mutating func setKind(code: Int) {
            kind = Kind(rawValue: UInt8(truncatingIfNeeded: code))
        }
    }

    /// How a particle moves and fades (`ptype_t`).
    enum Kind: UInt8, Sendable, CaseIterable {
        /// `pt_static`: moves at its velocity and nothing else.
        case plain = 0
        case gravity, fastGravity, slowGravity, fire, explode, explode2
        /// `pt_blob` and `pt_blob2`: Quake's tarbaby blobs, whose updates HeXen II comments out.
        case blob, blob2
        case rain, coloredExplode, coloredExplode2, spit, fireball, ice, spell, test, quake
        /// `pt_rd`: the Rider's death, pulled toward `riderOrigin`.
        case riderDeath
        case vorpal, setStaff, magicMissile, boneShard, scarab, acidBall, darken, snow, gravityWell, redFire
    }

    /// The `SFL_*` flags a snow effect sends.
    struct SnowFlags: OptionSet, Sendable, Equatable {
        var rawValue: UInt8

        /// Every flake draws several points.
        static let fluffy = SnowFlags(rawValue: 1)
        /// Three flakes in four draw several points.
        static let mixed = SnowFlags(rawValue: 2)
        static let halfBright = SnowFlags(rawValue: 4)
        /// A flake that lands is freed instead of melting.
        static let noMelt = SnowFlags(rawValue: 8)
        /// A flake that leaves its box is freed.
        static let inBounds = SnowFlags(rawValue: 16)
        /// Flakes start solid instead of translucent.
        static let noTranslucency = SnowFlags(rawValue: 32)
    }

    /// R_PART.C's colour ramps, by their C names' numbers. `ramp3` declares eight entries and fills six; the
    /// rest are zero.
    enum Ramp {
        static let explode = (0..<8).map { 416 + $0 * 2 }  // ramp1
        static let explode2 = [388, 390, 392, 394, 396, 397, 398, 399]  // ramp2
        static let fire = [0x6d, 0x6b, 6, 5, 4, 3, 0, 0]  // ramp3
        static let fireball = Array(416...431)  // ramp4
        static let ice = Array(400...415)  // ramp5
        static let spit = Array(256...271)  // ramp6
        static let spell = Array(384...399)  // ramp7
        static let test = [175, 174, 173, 172, 171, 170, 169, 168, 167, 166, 13, 14, 15, 16, 17, 18]  // ramp8
        static let setStaff = Array(416...431)  // ramp9
        static let acidBall = Array(432...447)  // ramp10
        static let acidBallLate = Array(424...431)  // ramp11
        static let redFire = Array(136...143)  // ramp12

        /// `table[index]`, or 0 where C would read outside the array.
        static func color(_ table: [Int], _ index: Int) -> Float {
            table.indices.contains(index) ? Float(table[index]) : 0
        }
    }

    /// The colours at which `pt_darken` frees a particle: `R_UpdateParticles` steps `colindex` by 16, but by 8
    /// from 192 and 200, and compares after each step up to 224.
    static let darkenEndColors: Set<Float> = Set((1...12).map { Float($0 * 16) } + [200, 208, 224])
}
