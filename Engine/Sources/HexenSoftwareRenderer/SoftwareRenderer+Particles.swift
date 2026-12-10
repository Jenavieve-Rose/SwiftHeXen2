// SPDX-License-Identifier: GPL-2.0-or-later
// Particle drawing follows Raven's HeXen II R_PART.C (R_DrawParticles: the shrunk projection axes and the
// extra points of rain and snow) and d_parta.asm (_D_DrawParticle), which exists only as assembly;
// Reference/translated/d_parta.c is the scalar translation this follows.
import HexenClient
import HexenFoundation

extension SoftwareRenderer {
    /// `PARTICLE_Z_CLIP`: particles nearer than this are skipped.
    static let particleNearClip: Float = 8

    /// R_DrawParticles: every particle, in the order the client keeps them, with rain as a streak of five
    /// points and snow as up to five points around the flake.
    func drawParticles(_ particles: [Particle]) {
        let axes = ParticleAxes(
            right: view.right * projection.xScaleShrink, up: view.up * projection.yScaleShrink,
            forward: view.forward)
        for index in particles.indices {
            for origin in particles[index].drawnOrigins(right: view.right, up: view.up) {
                drawParticle(at: origin, color: particles[index].color, axes: axes)
            }
        }
    }

    // _D_DrawParticle: single precision throughout, a square that grows with nearness, tested and written
    // against the 16-bit depth buffer. Bits 8 to 15 of the colour make it translucent: its low byte picks
    // the `transTable` row, the pixel below the column, and it still writes depth.
    private func drawParticle(at origin: SIMD3<Float>, color: Int, axes: ParticleAxes) {
        let local = origin - view.origin
        let z = CMath.dot(local, axes.forward)
        let inverse = 1 / z
        guard z >= Self.particleNearClip else { return }
        let x = CMath.dot(local, axes.right)
        let y = CMath.dot(local, axes.up)
        let u = Int(TranslucentSpans.truncated((x * inverse + projection.xCenter) + 0.5))
        let v = Int(TranslucentSpans.truncated((projection.yCenter - y * inverse) + 0.5))
        let rect = projection.rect
        guard v <= projection.particleBottom, u <= projection.particleRight, v >= rect.y, u >= rect.x else { return }
        let depth = Int16(truncatingIfNeeded: TranslucentSpans.truncated(inverse * 0x8000))
        let size = particleSize(depth: TranslucentSpans.truncated(inverse * 0x8000))
        let colorBits = Int32(truncatingIfNeeded: color)
        let colorIndex = Int(colorBits & 0xFF)
        let isTranslucent = (colorBits >> 8) & 0xFF != 0
        let table = aliasState.tints.models
        for row in 0..<size {
            let start = (v + row) * framebuffer.width + u
            for offset in start..<(start + size) where framebuffer.depth[offset] <= depth {
                framebuffer.depth[offset] = depth
                framebuffer.pixels[offset] =
                    isTranslucent ? table[colorIndex << 8 | Int(framebuffer.pixels[offset])] : UInt8(colorIndex)
            }
        }
    }

    // `shr` by the size shift (a logical shift, its count masked to 5 bits), raised to the minimum or else
    // lowered to the maximum.
    private func particleSize(depth: Int32) -> Int {
        let shift = UInt32(bitPattern: projection.particleSizeShift) & 31
        let size = Int32(bitPattern: UInt32(bitPattern: depth) >> shift)
        if size < projection.particleMinimumSize { return Int(projection.particleMinimumSize) }
        return Int(min(size, projection.particleMaximumSize))
    }
}

/// The view axes particles are projected along: right and up shrunk so a particle stays on screen.
private struct ParticleAxes {
    let right: SIMD3<Float>
    let up: SIMD3<Float>
    let forward: SIMD3<Float>
}

extension Particle {
    /// R_DrawParticles' points for one particle: rain is a streak of five, snow up to five around the flake
    /// (one unit right, up, left and down of it), anything else one point.
    package func drawnOrigins(right: SIMD3<Float>, up: SIMD3<Float>) -> [SIMD3<Float>] {
        switch shape {
        case .dot:
            return [origin]
        case .streak(let step):
            var points = [origin]
            for _ in 1..<5 { points.append(points[points.count - 1] + step) }
            return points
        case .flake(let dots):
            let offsets = [SIMD3<Float>.zero, right, up, -right, -up]
            return offsets.prefix(min(dots, offsets.count)).map { origin + $0 }
        }
    }
}
