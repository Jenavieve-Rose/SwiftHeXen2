// SPDX-License-Identifier: GPL-2.0-or-later
// Precision follows the C: float storage with double intermediates where Raven's VIEW.C and MATHLIB.C
// mix them.
import Foundation

extension ViewCalculator {
    /// The walking bob (`V_CalcBob`): up and down with the player's horizontal speed, once per `bobCycle`.
    static func bob(time: Double, velocity: SIMD3<Float>) -> Float {
        let wholeCycles = Float(Int(time / Double(bobCycle))) * bobCycle
        var cycle = Float(time - Double(wholeCycles)) / bobCycle
        if cycle < bobUp {
            cycle = Float(Double.pi * Double(cycle) / Double(bobUp))
        } else {
            cycle = Float(Double.pi + Double.pi * Double(cycle - bobUp) / (1.0 - Double(bobUp)))
        }
        let horizontalSpeedSquared = velocity.x * velocity.x + velocity.y * velocity.y
        var bob = Float(sqrt(Double(horizontalSpeedSquared)) * Double(bobScale))
        bob = Float(Double(bob) * 0.3 + Double(bob) * 0.7 * sin(Double(cycle)))
        return min(4, max(-7, bob))
    }

    /// `DotProduct`, multiplied and summed in order with no fused steps.
    static func dotProduct(_ first: SIMD3<Float>, _ second: SIMD3<Float>) -> Float {
        let xy = first.x * second.x + first.y * second.y
        return xy + first.z * second.z
    }

    /// The lean into sideways motion (`V_CalcRoll`).
    static func roll(angles: SIMD3<Float>, velocity: SIMD3<Float>) -> Float {
        let right = AngleMath.axes(of: angles).right
        let side = velocity.x * right.x + velocity.y * right.y + velocity.z * right.z
        let magnitude = abs(side) < rollSpeed ? abs(side) * rollAngle / rollSpeed : rollAngle
        return side < 0 ? -magnitude : magnitude
    }

    /// Keeps the eye within the player's box (`V_BoundOffsets`). HeXen II's models stand on their origin,
    /// so the eye may sit anywhere from the feet to 86 units up.
    static func bounded(_ eye: SIMD3<Float>, around origin: SIMD3<Float>) -> SIMD3<Float> {
        SIMD3(
            min(max(eye.x, origin.x - 14), origin.x + 14),
            min(max(eye.y, origin.y - 14), origin.y + 14),
            min(max(eye.z, origin.z - 0), origin.z + 86))
    }

    // v_iroll_cycle, v_ipitch_cycle, v_iyaw_cycle and their levels, stored as floats as cvars are.
    private static let idleCycles = SIMD3<Float>(1, 2, 0.5)
    private static let idleLevels = SIMD3<Float>(0.3, 0.3, 0.1)

    /// `V_AddIdle`: a slow sway of pitch, yaw and roll, `scale` times `v_idlescale`.
    static func addingIdle(to angles: SIMD3<Float>, scale: Float, time: Double) -> SIMD3<Float> {
        var result = angles
        for axis in [2, 0, 1] {  // Roll, pitch, yaw, in VIEW.C's order.
            let sway = Double(scale) * sin(time * Double(idleCycles[axis])) * Double(idleLevels[axis])
            result[axis] = Float(Double(result[axis]) + sway)
        }
        return result
    }

    /// A unit vector, or zero for a zero vector (`VectorNormalize`).
    static func normalized(_ vector: SIMD3<Float>) -> SIMD3<Float> {
        let length = Float(sqrt(Double(vector.x * vector.x + vector.y * vector.y + vector.z * vector.z)))
        guard length != 0 else { return vector }
        return vector * (1 / length)
    }
}

extension ViewCalculator {
    /// A vector's length, computed as `VectorNormalize` does.
    static func length(_ vector: SIMD3<Float>) -> Float {
        Float(sqrt(Double(vector.x * vector.x + vector.y * vector.y + vector.z * vector.z)))
    }
}
