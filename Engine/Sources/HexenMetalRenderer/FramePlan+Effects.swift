// SPDX-License-Identifier: GPL-2.0-or-later
// Particles follow Raven's HeXen II r_part.c (R_DrawParticles: the extra points of rain and snow) and
// d_parta.asm (D_DrawParticle; Reference/translated/d_parta.c): each point is placed and sized on the CPU
// exactly as the software renderer places it, then drawn as a square, blended through transTable when its
// colour has bits 8 to 15 set.
import HexenClient
import HexenFoundation
import HexenSoftwareRenderer

extension FrameBuilder {
    /// `PARTICLE_Z_CLIP`.
    static let particleNearClip: Float = 8

    /// R_DrawParticles: every particle in front of the near clip and inside the view, in the client's order.
    mutating func addParticles() throws(MetalRendererError) {
        let projection = view.projection
        let orientation = view.orientation
        let right = orientation.right * projection.xScaleShrink
        let up = orientation.up * projection.yScaleShrink
        let scale = view.renderScale
        var points: [ScreenPoint] = []
        for (number, particle) in frame.particles.enumerated() {
            for origin in particle.drawnOrigins(right: orientation.right, up: orientation.up) {
                let local = origin - orientation.origin
                let z = CMath.dot(local, orientation.forward)
                guard z >= Self.particleNearClip else { continue }
                let inverse = Float(1.0 / Double(z))
                let u = Int(Int32(saturating: Double(projection.xCenter + inverse * CMath.dot(local, right)) + 0.5))
                let v = Int(Int32(saturating: Double(projection.yCenter - inverse * CMath.dot(local, up)) + 0.5))
                let rect = projection.rect
                guard v <= projection.particleBottom, u <= projection.particleRight, v >= rect.y, u >= rect.x else {
                    continue
                }
                let depth = Int32(saturating: inverse * 0x8000)
                let size = Float(
                    (depth >> projection.particleSizeShift).clamped(
                        low: projection.particleMinimumSize, high: projection.particleMaximumSize))
                let centre = SIMD2(Float(u) + size / 2, Float(v) + size / 2) * scale
                points.append(
                    ScreenPoint(
                        placement: SIMD4(centre.x, centre.y, ClipSpace.depth(atDistance: z), size * scale.y),
                        color: SIMD4(
                            UInt32(truncatingIfNeeded: particle.color), ObjectID(.particle, number).rawValue, 0, 0)))
            }
        }
        plan.particleCount = points.count
        if !points.isEmpty { plan.particleOffset = try arena.append(points) }
    }
}
