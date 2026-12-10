// SPDX-License-Identifier: GPL-2.0-or-later
// Gradients follow Raven's HeXen II d_polysa.asm (_D_PolysetCalcGradients), which exists only as assembly; the
// reference is the project's scalar translation, Reference/translated/d_polysa.c
// (Translated_PolysetCalcGradients).
import HexenFoundation

/// D_PolysetCalcGradients: how s, t, light and inverse depth change per pixel across and per row down.
struct AliasGradients {
    var lightX: Int32 = 0
    var lightY: Int32 = 0
    var sX: Int32 = 0
    var sY: Int32 = 0
    var tX: Int32 = 0
    var tY: Int32 = 0
    var depthX: Int32 = 0
    var depthY: Int32 = 0
    /// The s and t fractions of a step across, in the high 16 bits so their carries step the texel
    /// (`a_sstepxfrac`, `a_tstepxfrac`).
    var sFractionX: UInt32 = 0
    var tFractionX: UInt32 = 0
    /// Whole texels to advance per pixel (`a_ststepxwhole`).
    var texelStepX = 0

    init() {}

    /// The assembly loads the area's reciprocal as a float, works each expression in single precision, rounds
    /// light up (`ceil_cw`) and truncates the rest.
    init(points: [3 of FinalVertex], areaReciprocal: Float, skinWidth: Int32) {
        let (first, second, third) = (points[0], points[1], points[2])
        let firstX = Float(first.x &- third.x)
        let firstY = Float(first.y &- third.y)
        let secondX = Float(second.x &- third.x)
        let secondY = Float(second.y &- third.y)
        let xInverse = areaReciprocal
        let yInverse = areaReciprocal * -1
        func across(_ a: Int32, _ b: Int32) -> Float { (Float(b) * firstY - Float(a) * secondY) * xInverse }
        func down(_ a: Int32, _ b: Int32) -> Float { (Float(b) * firstX - Float(a) * secondX) * yInverse }
        let light = (first.light &- third.light, second.light &- third.light)
        lightY = CMath.ceiling(down(light.0, light.1))
        lightX = CMath.ceiling(across(light.0, light.1))
        let s = (first.s &- third.s, second.s &- third.s)
        sY = Int32(saturating: down(s.0, s.1))
        sX = Int32(saturating: across(s.0, s.1))
        let t = (first.t &- third.t, second.t &- third.t)
        tY = Int32(saturating: down(t.0, t.1))
        tX = Int32(saturating: across(t.0, t.1))
        let depth = (first.depth &- third.depth, second.depth &- third.depth)
        depthX = Int32(saturating: across(depth.0, depth.1))
        depthY = Int32(saturating: down(depth.0, depth.1))
        sFractionX = UInt32(bitPattern: sX) << 16
        tFractionX = UInt32(bitPattern: tX) << 16
        texelStepX = Int(skinWidth &* (tX >> 16) &+ (sX >> 16))
    }
}
