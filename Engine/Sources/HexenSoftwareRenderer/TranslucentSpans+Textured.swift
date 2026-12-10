// SPDX-License-Identifier: GPL-2.0-or-later
// D_DrawSpans16T follows Raven's d_draw16t.asm, which is id's d_draw16.asm with each write turned into a
// blend or a skip; Reference/translated/d_draw16t.c is the scalar translation this follows.

extension TranslucentSpans {
    /// `reciprocal_table_16` (d_varsa.asm): 2^31/n for n = 2...15.
    private static let reciprocals: [14 of Int32] = [
        0x4000_0000, 0x2aaa_aaaa, 0x2000_0000, 0x1999_9999, 0x1555_5555, 0x1249_2492, 0x1000_0000, 0x0e38_e38e,
        0x0ccc_cccc, 0x0ba2_e8ba, 0x0aaa_aaaa, 0x09d8_9d89, 0x0924_9249, 0x0888_8888,
    ]
    /// Segment ends clamp to at least this, in 16.16 texels.
    private static let clampFloor: Int32 = 4096

    /// D_DrawSpans16T: a lit surface from the cache, corrected every 16 pixels and blended where it is in
    /// front.
    static func drawTextured(
        spans: [Span], first: Int?, gradients: SpanGradients, texture: [UInt8], textureWidth: Int,
        target: inout Target, visibility: inout Visibility
    ) {
        var current = first
        while let index = current {
            let span = spans[index]
            current = span.next
            findVisibility(of: span, gradients: gradients, target: target, into: &visibility)
            var walk = TextureWalk(texture: texture, width: textureWidth)
            var perspective = SegmentPerspective(span: span, gradients: gradients)
            drawSpan(span, gradients: gradients, perspective: &perspective, walk: &walk, target: &target, visibility)
        }
    }

    private static func drawSpan(
        _ span: Span, gradients g: SpanGradients, perspective: inout SegmentPerspective, walk: inout TextureWalk,
        target: inout Target, _ visibility: Visibility
    ) {
        var remaining = span.count
        var destination = target.rowWidth * Int(span.v) + Int(span.u)
        var (s, t) = perspective.fixedPoint()
        perspective.advance(remaining: remaining, gradients: g)
        // The first clamp: above the extent (unsigned) is the extent if positive and 0 if negative.
        s = firstClamp(g.sAdjust &+ s, extent: g.sExtent)
        t = firstClamp(g.tAdjust &+ t, extent: g.tExtent)
        walk.start(s: s, t: t)
        while remaining > 16 {
            let (sRaw, tRaw) = perspective.fixedPoint()
            let flagBase = remaining
            remaining -= 16
            let sNext = segmentClamp(g.sAdjust &+ sRaw, extent: g.sExtent)
            let tNext = segmentClamp(g.tAdjust &+ tRaw, extent: g.tExtent)
            walk.setSteps(sDelta: sNext &- s, tDelta: tNext &- t, shift: 20, stepShift: 12)
            perspective.advance(remaining: remaining, gradients: g)
            for pixel in 0..<16 {
                if pixel > 0 { walk.step() }
                if visibility.flags[Int(flagBase) - 1 - pixel] == 1 {
                    target.blend(walk.texel, at: destination + pixel)
                }
            }
            walk.step()
            destination += 16
            s = sNext
            t = tNext
        }
        drawLastSegment(
            count: remaining, s: s, t: t, gradients: g, perspective: perspective, walk: &walk,
            destination: destination, target: &target, visibility)
    }

    // The last 1 to 16 pixels, stepped by division so the last pixel lands on the far end. Pixel 0 reads the
    // flag of pixel 1 (`cmp [_scanList+ecx-1]` after `ecx` was already decremented); a lone pixel reads its
    // own.
    private static func drawLastSegment(
        count: Int32, s: Int32, t: Int32, gradients g: SpanGradients, perspective: SegmentPerspective,
        walk: inout TextureWalk, destination: Int, target: inout Target, _ visibility: Visibility
    ) {
        guard count > 1 else {
            if visibility.flags[0] == 1 { target.blend(walk.texel, at: destination) }
            return
        }
        let steps = count - 1
        let (sRaw, tRaw) = perspective.fixedPoint()
        if visibility.flags[Int(steps) - 1] == 1 { target.blend(walk.texel, at: destination) }
        var sDelta = segmentClamp(g.sAdjust &+ sRaw, extent: g.sExtent) &- s
        var tDelta = segmentClamp(g.tAdjust &+ tRaw, extent: g.tExtent) &- t
        if steps > 1 {
            // `add eax,eax / imul`: the high dword of 2 × difference (wrapping) times 2^31/steps.
            let reciprocal = Int64(reciprocals[Int(steps) - 2])
            sDelta = Int32(truncatingIfNeeded: (Int64(sDelta &* 2) * reciprocal) >> 32)
            tDelta = Int32(truncatingIfNeeded: (Int64(tDelta &* 2) * reciprocal) >> 32)
        }
        walk.setSteps(sDelta: sDelta, tDelta: tDelta, shift: 16, stepShift: 16)
        for pixel in 1..<Int(count) {
            walk.step()
            if visibility.flags[Int(count) - 1 - pixel] == 1 { target.blend(walk.texel, at: destination + pixel) }
        }
    }

    // `cmp esi,ebx / ja / jg`.
    private static func firstClamp(_ value: Int32, extent: Int32) -> Int32 {
        guard UInt32(bitPattern: value) > UInt32(bitPattern: extent) else { return value }
        return value > extent ? extent : 0
    }

    // `cmp ebp,4096 / jl` (signed), then `cmp ebp,eax / ja` (unsigned).
    private static func segmentClamp(_ value: Int32, extent: Int32) -> Int32 {
        if value < clampFloor { return clampFloor }
        return UInt32(bitPattern: value) > UInt32(bitPattern: extent) ? extent : value
    }
}

/// s/z, t/z and 1/z at the far end of the next segment, in the assembly's order of operations.
private struct SegmentPerspective {
    var sOverZ: Float
    var tOverZ: Float
    var inverseDepth: Float
    var z: Float

    init(span: Span, gradients g: SpanGradients) {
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

    /// Moves 16 pixels on while more than 16 are left, otherwise to the last pixel.
    mutating func advance(remaining: Int32, gradients g: SpanGradients) {
        if remaining > 16 {
            inverseDepth += g.inverseDepthStepU * 16
            sOverZ += g.sOverZStepU * 16
            tOverZ += g.tOverZStepU * 16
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

/// The texel pointer and the two fractions the assembly steps with 32-bit carries: a carry out of t moves a
/// texture row further (`advancetable`), one out of s a texel further.
private struct TextureWalk {
    let texture: [UInt8]
    let width: Int
    var position = 0
    var sFraction: UInt32 = 0
    var tFraction: UInt32 = 0
    var sStep: UInt32 = 0
    var tStep: UInt32 = 0
    var advance = 0

    init(texture: [UInt8], width: Int) {
        self.texture = texture
        self.width = width
    }

    var texel: UInt8 { texture.indices.contains(position) ? texture[position] : 0 }

    mutating func start(s: Int32, t: Int32) {
        position = Int(s >> 16) + Int(t >> 16) * width
        sFraction = UInt32(bitPattern: s) << 16
        tFraction = UInt32(bitPattern: t) << 16
    }

    /// Whole texels per pixel from the top bits of the deltas, fractions from the rest.
    mutating func setSteps(sDelta: Int32, tDelta: Int32, shift: Int32, stepShift: UInt32) {
        advance = Int(tDelta >> shift) * width + Int(sDelta >> shift)
        sStep = UInt32(bitPattern: sDelta) << stepShift
        tStep = UInt32(bitPattern: tDelta) << stepShift
    }

    mutating func step() {
        let (t, tCarry) = tFraction.addingReportingOverflow(tStep)
        let (s, sCarry) = sFraction.addingReportingOverflow(sStep)
        tFraction = t
        sFraction = s
        position += advance + (tCarry ? width : 0) + (sCarry ? 1 : 0)
    }
}
