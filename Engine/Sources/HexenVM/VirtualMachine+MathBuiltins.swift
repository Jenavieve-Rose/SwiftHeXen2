// SPDX-License-Identifier: GPL-2.0-or-later
// Math builtins follow Raven's PR_CMDS.C (PF_*) and MATHLIB.C (AngleVectors, anglemod).
// C promotes float arguments of sin, cos, atan2, sqrt and floor to double, and a float plus a
// double constant is a double sum; the casts below keep both.
import Foundation
import HexenFoundation

extension VirtualMachine {
    /// The builtins that only compute: vectors, angles, rounding and random numbers.
    mutating func performMathBuiltin(_ builtin: Builtin) throws(VirtualMachineError.Fault) {
        let first = globals.argument(0, as: Float.self)
        switch builtin {
        case .makeVectors: try makeVectors(globals.argument(0))
        case .random: globals.setReturnValue(Float(nextFraction()))
        case .normalize, .vectorLength, .horizontalLength: performVectorLength(builtin)
        case .vectorToYaw: globals.setReturnValue(Self.yaw(of: globals.argument(0)))
        case .vectorToAngles: globals.setReturnValue(Self.angles(of: globals.argument(0)))
        case .matchAngleToSlope: try matchAngleToSlope()
        // PF_rint rounds away from zero at 0.9, not 0.5: Raven's `(int)(f + 0.1)`.
        case .roundToInteger:
            let value = Double(first)
            globals.setReturnValue(Float((value > 0 ? value + 0.1 : value - 0.1).truncatedToInt32))
        case .floor: globals.setReturnValue(Float(Foundation.floor(Double(first))))
        case .ceiling: globals.setReturnValue(Float(Foundation.ceil(Double(first))))
        case .absoluteValue: globals.setReturnValue(abs(first))
        case .squareRoot: globals.setReturnValue(Float(Foundation.sqrt(Double(first))))
        case .cosine: globals.setReturnValue(Float(Foundation.cos(Double(Self.radians(first)))))
        case .sine: globals.setReturnValue(Float(Foundation.sin(Double(Self.radians(first)))))
        case .clampVector: globals.setReturnValue(Self.clamp(globals.argument(0), within: globals.argument(1)))
        case .vectorFactor: globals.setReturnValue(try viewRelative(globals.argument(0)))
        case .vectorFactorRange: globals.setReturnValue(try viewRelative(randomVector()))
        default: throw .builtinUnavailable(builtin)
        }
    }

    /// PF_makevectors: AngleVectors into `v_forward`, `v_right` and `v_up`.
    private mutating func makeVectors(_ angles: SIMD3<Float>) throws(VirtualMachineError.Fault) {
        let directions = Self.directions(of: angles)
        globals[try require(systemGlobals.forward, "v_forward")] = directions.forward
        globals[try require(systemGlobals.right, "v_right")] = directions.right
        globals[try require(systemGlobals.up, "v_up")] = directions.up
    }

    /// AngleVectors (MATHLIB.C): the forward, right and up vectors for pitch, yaw and roll in degrees.
    static func directions(
        of angles: SIMD3<Float>
    ) -> (forward: SIMD3<Float>, right: SIMD3<Float>, up: SIMD3<Float>) {
        func sineAndCosine(_ degrees: Float) -> (Float, Float) {
            let radians = Float(Double(degrees) * (Double.pi * 2 / 360))
            return (Float(sin(Double(radians))), Float(cos(Double(radians))))
        }
        let (sp, cp) = sineAndCosine(angles.x)
        let (sy, cy) = sineAndCosine(angles.y)
        let (sr, cr) = sineAndCosine(angles.z)
        return (
            SIMD3(cp * cy, cp * sy, -sp),
            SIMD3(-1 * sr * sp * cy + -1 * cr * -sy, -1 * sr * sp * sy + -1 * cr * cy, -1 * sr * cp),
            SIMD3(cr * sp * cy + -sr * -sy, cr * sp * sy + -sr * cy, cr * cp)
        )
    }

    /// PF_matchAngleToSlope: tilts an entity standing on a slope, whose normal is the first
    /// argument, so its pitch and roll follow the ground for the way it faces. `v_right` and `v_up`
    /// are left as AngleVectors of the slope's yaw; `v_forward` is not touched.
    private mutating func matchAngleToSlope() throws(VirtualMachineError.Fault) {
        let actor = try entities.validated(globals.argument(1))
        let anglesField: EntityField<SIMD3<Float>> = try program.field("angles")
        var angles = entities[actor, anglesField]
        let old = Self.directions(of: angles)
        let slope = Self.angles(of: globals.argument(0))
        globals.setReturnValue(slope)
        let pitch = slope.x - 90
        let new = Self.directions(of: SIMD3(0, slope.y, 0))
        globals[try require(systemGlobals.right, "v_right")] = new.right
        globals[try require(systemGlobals.up, "v_up")] = new.up
        // DotProduct sums left to right in float.
        func dot(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float { a.x * b.x + a.y * b.y + a.z * b.z }
        let side: Float = dot(new.forward, old.right) < 0 ? 1 : -1
        let facing = dot(new.forward, old.forward)
        angles.x = facing * pitch
        angles.z = (1 - abs(facing)) * pitch * side
        entities[actor, anglesField] = angles
    }

    /// PF_vlen, PF_vhlen and PF_normalize share the length: summed in float, rooted in double.
    private mutating func performVectorLength(_ builtin: Builtin) {
        let vector = globals.argument(0, as: SIMD3<Float>.self)
        var squared = vector.x * vector.x + vector.y * vector.y
        if builtin != .horizontalLength { squared += vector.z * vector.z }
        let length = Float(sqrt(Double(squared)))
        guard builtin == .normalize else { return globals.setReturnValue(length) }
        globals.setReturnValue(length == 0 ? SIMD3<Float>.zero : vector * (1 / length))
    }

    /// PF_Cos and PF_Sin: degrees to radians, the product taken in double and stored in a float.
    private static func radians(_ degrees: Float) -> Float {
        Float(Double(degrees) * Double.pi * 2 / 360)
    }

    /// PF_concatv: each component limited to plus or minus the matching component of `range`.
    static func clamp(_ vector: SIMD3<Float>, within range: SIMD3<Float>) -> SIMD3<Float> {
        var result = vector
        for axis in 0..<3 {
            if result[axis] < -range[axis] { result[axis] = -range[axis] }
            if result[axis] > range[axis] { result[axis] = range[axis] }
        }
        return result
    }

    /// PF_v_factorrange's three draws: each component between the two arguments' components.
    private mutating func randomVector() -> SIMD3<Float> {
        let minimum = globals.argument(0, as: SIMD3<Float>.self)
        let maximum = globals.argument(1, as: SIMD3<Float>.self)
        var result = SIMD3<Float>.zero
        for axis in 0..<3 {
            let fraction = Float(nextFraction())
            result[axis] = (maximum[axis] - minimum[axis]) * fraction + minimum[axis]
        }
        return result
    }

    /// PF_v_factor: `v_right * x + v_forward * y + v_up * z`, summed left to right in float.
    private func viewRelative(_ factors: SIMD3<Float>) throws(VirtualMachineError.Fault) -> SIMD3<Float> {
        let right = globals[try require(systemGlobals.right, "v_right")]
        let forward = globals[try require(systemGlobals.forward, "v_forward")]
        let up = globals[try require(systemGlobals.up, "v_up")]
        var result = SIMD3<Float>.zero
        for axis in 0..<3 {
            let sideways = right[axis] * factors.x
            let ahead = forward[axis] * factors.y
            result[axis] = sideways + ahead + up[axis] * factors.z
        }
        return result
    }

    static func yaw(of vector: SIMD3<Float>) -> Float {
        guard vector.x != 0 || vector.y != 0 else { return 0 }
        return wholeDegrees(atan2(Double(vector.y), Double(vector.x)))
    }

    static func angles(of vector: SIMD3<Float>) -> SIMD3<Float> {
        guard vector.x != 0 || vector.y != 0 else { return SIMD3(vector.z > 0 ? 90 : 270, 0, 0) }
        let forward = Float(sqrt(Double(vector.x * vector.x + vector.y * vector.y)))
        return SIMD3(wholeDegrees(atan2(Double(vector.z), Double(forward))), yaw(of: vector), 0)
    }

    /// Radians to whole degrees in 0..<360, truncating as the C `(int)` cast does.
    private static func wholeDegrees(_ radians: Double) -> Float {
        let degrees = Float((radians * 180 / Double.pi).truncatedToInt32)
        return degrees < 0 ? degrees + 360 : degrees
    }

    /// MATHLIB.C `anglemod`: wrap to 0..<360 in steps of 360/65536 degrees.
    static func angleModulo(_ degrees: Float) -> Float {
        let steps = (Double(degrees) * (65_536 / 360.0)).truncatedToInt32 & 65_535
        return Float(360.0 / 65_536 * Double(steps))
    }
}
