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
        let flakeOffsets: [5 of SIMD3<Float>] = [.zero, view.right, view.up, -view.right, -view.up]
        // By index: an iterator over the array allocates per element in unoptimised builds.
        for index in particles.indices {
            let particle = particles[index]
            switch particle.shape {
            case .dot:
                drawParticle(at: particle.origin, color: particle.color, axes: axes)
            case .streak(let step):
                var origin = particle.origin
                for point in 0..<5 {
                    if point > 0 { origin += step }
                    drawParticle(at: origin, color: particle.color, axes: axes)
                }
            case .flake(let dots):
                for point in 0..<min(dots, flakeOffsets.count) {
                    let origin = point == 0 ? particle.origin : particle.origin + flakeOffsets[point]
                    drawParticle(at: origin, color: particle.color, axes: axes)
                }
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
