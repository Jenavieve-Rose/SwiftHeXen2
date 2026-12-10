// SPDX-License-Identifier: GPL-2.0-or-later
// The drawn half of Raven's particle_t (R_SHARED.H) and dlight_t (CLIENT.H).

/// A particle as the renderer draws it: one palette-coloured point, or the few points rain and snow make.
public struct Particle: Sendable, Equatable, Codable {
    /// How many points the software renderer's `R_DrawParticles` draws for one particle.
    public enum Shape: Sendable, Equatable, Codable {
        /// One point at the origin.
        case dot
        /// `pt_rain`: five points. The first is at the origin; each next one adds `step` to the previous one's
        /// position, in float, as `R_DrawParticles` steps `p->org` four times.
        case streak(step: SIMD3<Float>)
        /// `pt_snow`: `dots` points (1 to 5): the origin, then the origin plus the view's right vector, plus its
        /// up vector, minus its right vector and minus its up vector, in that order (the unshrunk `vright` and
        /// `vup`).
        case flake(dots: Int)
    }

    public var origin: SIMD3<Float>
    /// A palette index; values above 255 index the translucent particle tables (`R_DrawParticles`). C keeps
    /// the colour as a float; this is that float truncated toward zero.
    public var color: Int
    public var shape: Shape

    public init(origin: SIMD3<Float>, color: Int, shape: Shape = .dot) {
        self.origin = origin
        self.color = color
        self.shape = shape
    }
}

/// A light the client spawns for muzzle flashes, explosions and glowing entities (`dlight_t`).
public struct DynamicLight: Sendable, Equatable, Codable {
    /// The entity that owns the light, or 0 for a light anyone may replace.
    public var key = 0
    public var origin = SIMD3<Float>.zero
    /// Negative for a light that darkens (`EF_SPIT`).
    public var radius: Float = 0
    /// Light added even outside the radius, as a muzzle flash brightens the whole view.
    public var minimumLight: Float = 0
    /// Radius lost per second.
    public var decay: Float = 0
    /// Client time after which the light is gone; stored in single precision as in C.
    public var dieTime: Float = 0
    /// `dl->dark`: the light subtracts instead of adding (`EF_DARKLIGHT`).
    public var isDark = false

    public init() {}
}
