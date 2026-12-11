// SPDX-License-Identifier: GPL-2.0-or-later
// Translucent sprites follow Raven's d_spr8t.asm (_D_SpriteDrawSpansT), which exists only as assembly;
// Reference/translated/d_spr8t.c is the scalar translation this follows, quirk for quirk.
import HexenAssets

extension SpriteRasterizer {
    /// `reciprocal_table` (d_varsa.asm): 2^31/n for n = 2...7.
    private static let reciprocals: [6 of Int32] = [
        0x4000_0000, 0x2aaa_aaaa, 0x2000_0000, 0x1999_9999, 0x1555_5555, 0x1249_2492,
    ]
    /// Segment ends clamp to at least this, in 16.16 texels (the C relative clamps to 8).
    private static let translucentClampFloor: Int32 = 2048

    /// D_SpriteDrawSpansT: each pixel in front of the depth buffer and not colour 255 becomes
    /// `table[texel × 256 + screen]`; the depth buffer is never written. The first span is skipped unless its
    /// count is positive; after it the list ends at the first negative count.
    func drawTranslucentSpans<Target: SpriteDrawTarget>(
        image: IndexedImage, gradients g: SpriteGradients, table: [UInt8], into target: inout Target
    ) {
        let sprite = SpriteDraw(image: image, gradients: g, table: table)
        target.beginSprite(sprite)
        var index = 0
        if spans[0].count <= 0 { index = 1 }
        while index < spans.count, spans[index].count >= 0 {
            let span = spans[index]
            index += 1
            let start = Int(span.v) * target.rowWidth + Int(span.u)
            guard span.count > 0, span.v >= 0, span.u >= 0, start + Int(span.count) <= target.pixelCount
            else { continue }
            target.drawSpriteSpan(span, start: start, sprite: sprite)
        }
    }

    // `ror reg,16`: the integer part of 1/z in the low half.
    private static func rotated(_ value: Int32) -> UInt32 {
        let bits = UInt32(bitPattern: value)
        return bits >> 16 | bits << 16
    }

    /// One span of D_SpriteDrawSpansT, starting at `start`.
    static func drawTranslucentSpan<Pixels: ScreenPixels>(
        _ span: SpriteSpan, start: Int, image: IndexedImage, gradients g: SpriteGradients, table: [UInt8],
        into framebuffer: inout Pixels
    ) {
        let depthStep = Self.rotated(TranslucentSpans.truncated(g.inverseDepthStepU * 0x1p31))
        var walk = SpriteTranslucentWalk(image: image, table: table, depthStep: depthStep, start: start)
        var perspective = SpritePerspective(span: span, gradients: g)
        let inverseDepth = Self.rotated(TranslucentSpans.truncated(perspective.inverseDepth * 0x1p31))
        var remaining = span.count
        var (s, t) = perspective.fixedPoint()
        perspective.advance(remaining: remaining, gradients: g)
        s = Self.firstClamp(g.sAdjust &+ s, extent: g.sExtent)
        t = Self.firstClamp(g.tAdjust &+ t, extent: g.tExtent)
        walk.begin(s: s, t: t)
        // A span of one pixel is tested with `bbextentt` where 1/z belongs: that path never reloads ebp. Longer
        // spans start from their 1/z and carry it, stepped, from segment to segment.
        walk.depth = span.count == 1 ? UInt32(bitPattern: g.tExtent) : inverseDepth
        while remaining > 8 {
            let (sRaw, tRaw) = perspective.fixedPoint()
            remaining -= 8
            let sNext = Self.segmentClamp(g.sAdjust &+ sRaw, extent: g.sExtent)
            let tNext = Self.segmentClamp(g.tAdjust &+ tRaw, extent: g.tExtent)
            // delta / 8 as `sar 19` and `shl 13`: 16.19 steps that land exactly on the next ends.
            walk.setSteps(sDelta: sNext &- s, tDelta: tNext &- t, shift: 19, fractionShift: 13)
            perspective.advance(remaining: remaining, gradients: g)
            for _ in 0..<8 { walk.drawAndStep(into: &framebuffer) }
            s = sNext
            t = tNext
        }
        drawLastSegment(
            count: remaining, s: s, t: t, gradients: g, perspective: perspective, walk: &walk, into: &framebuffer)
    }

    // The last 1 to 8 pixels, stepped by a floor division through the reciprocal table.
    private static func drawLastSegment<Pixels: ScreenPixels>(
        count: Int32, s: Int32, t: Int32, gradients g: SpriteGradients, perspective: SpritePerspective,
        walk: inout SpriteTranslucentWalk, into framebuffer: inout Pixels
    ) {
        guard count > 1 else { return walk.draw(into: &framebuffer) }
        let steps = count - 1
        let (sRaw, tRaw) = perspective.fixedPoint()
        var sDelta = Self.segmentClamp(g.sAdjust &+ sRaw, extent: g.sExtent) &- s
        var tDelta = Self.segmentClamp(g.tAdjust &+ tRaw, extent: g.tExtent) &- t
        if steps > 1 {
            let reciprocal = Int64(Self.reciprocals[Int(steps) - 2])
            sDelta = Int32(truncatingIfNeeded: (Int64(sDelta &* 2) * reciprocal) >> 32)
            tDelta = Int32(truncatingIfNeeded: (Int64(tDelta &* 2) * reciprocal) >> 32)
        }
        walk.setSteps(sDelta: sDelta, tDelta: tDelta, shift: 16, fractionShift: 16)
        for _ in 0..<steps { walk.drawAndStep(into: &framebuffer) }
        walk.draw(into: &framebuffer)
    }

    // `cmp esi,ebx / ja / jg`.
    private static func firstClamp(_ value: Int32, extent: Int32) -> Int32 {
        guard UInt32(bitPattern: value) > UInt32(bitPattern: extent) else { return value }
        return value > extent ? extent : 0
    }

    // The low test (signed) first, then the high one (unsigned).
    private static func segmentClamp(_ value: Int32, extent: Int32) -> Int32 {
        if value < translucentClampFloor { return translucentClampFloor }
        return UInt32(bitPattern: value) > UInt32(bitPattern: extent) ? extent : value
    }
}

/// s/z, t/z and 1/z at the far end of the next 8-pixel segment, in the assembly's order of operations.
private struct SpritePerspective {
    var sOverZ: Float
    var tOverZ: Float
    var inverseDepth: Float
    var z: Float

    init(span: SpriteSpan, gradients g: SpriteGradients) {
        let u = Float(span.u)
        let v = Float(span.v)
        sOverZ = (v * g.sOverZStepV + u * g.sOverZStepU) + g.sOverZOrigin
        tOverZ = (u * g.tOverZStepU + v * g.tOverZStepV) + g.tOverZOrigin
        inverseDepth = (u * g.inverseDepthStepU + v * g.inverseDepthStepV) + g.inverseDepthOrigin
        z = 65536 / inverseDepth
    }

    func fixedPoint() -> (Int32, Int32) {
        (TranslucentSpans.truncated(z * sOverZ), TranslucentSpans.truncated(z * tOverZ))
    }

    /// Moves 8 pixels on while more than 8 are left, otherwise to the last pixel.
    mutating func advance(remaining: Int32, gradients g: SpriteGradients) {
        if remaining > 8 {
            inverseDepth += g.inverseDepthStepU * 8
            sOverZ += g.sOverZStepU * 8
            tOverZ += g.tOverZStepU * 8
        } else if remaining > 1 {
            let last = Float(remaining - 1)
            inverseDepth += g.inverseDepthStepU * last
            tOverZ += g.tOverZStepU * last
            sOverZ += last * g.sOverZStepU
        } else {
            return
        }
        z = 65536 / inverseDepth
    }
}

/// The assembly's registers from pixel to pixel: the texel pointer, the s and t fractions, and 1/z with its
/// integer part in the low half, stepped with an end-around carry (the C relative steps it plainly).
private struct SpriteTranslucentWalk {
    let image: IndexedImage
    let table: [UInt8]
    let depthStep: UInt32
    var destination: Int
    var position = 0
    var sFraction: UInt32 = 0
    var tFraction: UInt32 = 0
    var sStep: UInt32 = 0
    var tStep: UInt32 = 0
    var advance = 0
    var depth: UInt32 = 0

    init(image: IndexedImage, table: [UInt8], depthStep: UInt32, start: Int) {
        self.image = image
        self.table = table
        self.depthStep = depthStep
        destination = start
    }

    mutating func begin(s: Int32, t: Int32) {
        position = Int((s >> 16) &+ (t >> 16) &* Int32(truncatingIfNeeded: image.width))
        sFraction = UInt32(bitPattern: s) << 16
        tFraction = UInt32(bitPattern: t) << 16
    }

    /// Whole texels per pixel from the top bits of the deltas, fractions from the rest.
    mutating func setSteps(sDelta: Int32, tDelta: Int32, shift: Int32, fractionShift: UInt32) {
        advance = Int((tDelta >> shift) &* Int32(truncatingIfNeeded: image.width) &+ (sDelta >> shift))
        sStep = UInt32(bitPattern: sDelta) << fractionShift
        tStep = UInt32(bitPattern: tDelta) << fractionShift
    }

    /// One pixel: skipped behind the depth buffer (a signed 16-bit compare) or on colour 255.
    func draw<Pixels: ScreenPixels>(into framebuffer: inout Pixels) {
        guard Int16(truncatingIfNeeded: depth) >= framebuffer[depth: destination] else { return }
        guard image.pixels.indices.contains(position) else { return }
        let texel = image.pixels[position]
        guard texel != SpriteRasterizer.transparentIndex else { return }
        framebuffer[pixel: destination] = table[Int(texel) << 8 | Int(framebuffer[pixel: destination])]
    }

    mutating func drawAndStep<Pixels: ScreenPixels>(into framebuffer: inout Pixels) {
        draw(into: &framebuffer)
        let (stepped, carry) = depth.addingReportingOverflow(depthStep)
        depth = stepped &+ (carry ? 1 : 0)
        let (t, tCarry) = tFraction.addingReportingOverflow(tStep)
        let (s, sCarry) = sFraction.addingReportingOverflow(sStep)
        tFraction = t
        sFraction = s
        position += advance + (tCarry ? image.width : 0) + (sCarry ? 1 : 0)
        destination += 1
    }
}
