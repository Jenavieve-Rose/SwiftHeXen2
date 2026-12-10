// SPDX-License-Identifier: GPL-2.0-or-later
// Follows Raven's WORLD.C (the sys_quake2 rotation in SV_ClipMoveToEntity) and MATHLIB.C (AngleVectors).
import Foundation

extension CollisionWorld {
    /// A point in the frame of a model turned by `angles`: its dot products with the model's
    /// forward, left and up vectors (AngleVectors' right is negated).
    static func rotate(_ point: SIMD3<Float>, by angles: SIMD3<Float>) -> SIMD3<Float> {
        let (forward, right, up) = directions(of: angles)
        func dot(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float { a.x * b.x + a.y * b.y + a.z * b.z }
        return SIMD3(dot(point, forward), -dot(point, right), dot(point, up))
    }

    /// MATHLIB.C `AngleVectors`: degrees to radians in double, then each sine and cosine as a float.
    static func directions(of angles: SIMD3<Float>) -> (SIMD3<Float>, SIMD3<Float>, SIMD3<Float>) {
        func sineAndCosine(_ degrees: Float) -> (Float, Float) {
            let radians = Float(Double(degrees) * (Double.pi * 2 / 360))
            return (Float(sin(Double(radians))), Float(cos(Double(radians))))
        }
        let (sp, cp) = sineAndCosine(angles.x)
        let (sy, cy) = sineAndCosine(angles.y)
        let (sr, cr) = sineAndCosine(angles.z)
        let forward = SIMD3(cp * cy, cp * sy, -sp)
        let right = SIMD3(-1 * sr * sp * cy + -1 * cr * -sy, -1 * sr * sp * sy + -1 * cr * cy, -1 * sr * cp)
        let up = SIMD3(cr * sp * cy + -sr * -sy, cr * sp * sy + -sr * cy, cr * cp)
        return (forward, right, up)
    }
}
