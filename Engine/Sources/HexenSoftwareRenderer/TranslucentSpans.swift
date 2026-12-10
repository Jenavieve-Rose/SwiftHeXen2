// SPDX-License-Identifier: GPL-2.0-or-later
// HeXen II's translucent world spans follow Raven's assembly, which exists in no C form: d_draw.asm
// (_D_DrawSingleZSpans), d_draw16t.asm (_D_DrawSpans16T) and d_scana.asm (_D_DrawTurbulent8TSpan,
// _D_DrawTurbulent8TQuickSpan). Reference/translated/d_draw.c, d_draw16t.c and d_scana.c are the scalar
// translations this follows; their quirks are kept, and each is named where it happens.

/// Spans of a translucent surface, blended over the screen through `mainTransTable` (`gfx/tinttab2.lmp`)
/// where the surface is in front of the depth buffer, which they never write.
enum TranslucentSpans {
    /// Where a span is in front of the depth buffer (`scanList`), kept back to front as the assembly keeps
    /// it: the span's first pixel is entry `count - 1`.
    struct Visibility {
        var flags: [UInt8]
        /// Pixels found behind the depth buffer (`ZScanCount`).
        var hiddenCount: Int32 = 0

        /// No buffer: a placeholder for the one `TranslucentPassState` owns.
        init() { flags = [] }

        init(width: Int) { flags = Array(repeating: 0, count: width + 1) }

        /// Whether the pixel `index` places from the span's start is in front.
        func isVisible(_ index: Int32, of count: Int32) -> Bool { flags[Int(count - 1 - index)] == 1 }
    }

    /// The destination of a blend and the table it blends through.
    struct Target {
        var pixels: [UInt8]
        var depth: [Int16]
        let rowWidth: Int
        let table: [UInt8]

        @inline(__always)
        mutating func blend(_ texel: UInt8, at offset: Int) {
            pixels[offset] = table[Int(texel) << 8 | Int(pixels[offset])]
        }
    }

    /// _D_DrawSingleZSpans: compares one span (never its successors) with the depth buffer. A step of
    /// exactly +0.0 takes the path written for negative steps, whose first pixel is not counted as
    /// hidden; 1/z above 0.5 clamps and zeroes the step for the whole span.
    static func findVisibility(
        of span: Span, gradients g: SpanGradients, target: Target, into visibility: inout Visibility
    ) {
        visibility.hiddenCount = 0
        let isPositiveZero = g.inverseDepthStepU.bitPattern == 0
        let stepScale: Float = isPositiveZero ? -0x1p31 : 0x1p31
        var step = UInt32(bitPattern: truncated(g.inverseDepthStepU * stepScale))
        let u = Float(span.u)
        let v = Float(span.v)
        let inverseDepth: Float = (u * g.inverseDepthStepU + g.inverseDepthOrigin) + v * g.inverseDepthStepV
        var fixed: UInt32
        if inverseDepth > 0.5 {
            fixed = 0x4000_0000
            step = 0
        } else {
            fixed = UInt32(bitPattern: truncated(inverseDepth * 0x1p31))
        }
        var offset = target.rowWidth * Int(span.v) + Int(span.u)
        var count = Int(span.count)
        if isPositiveZero {
            let isVisible = target.depth[offset] <= Int16(truncatingIfNeeded: fixed >> 16)
            visibility.flags[count - 1] = isVisible ? 1 : 0
            fixed &-= step
            offset += 1
            count -= 1
        }
        while count > 0 {
            let isVisible = target.depth[offset] <= Int16(truncatingIfNeeded: fixed >> 16)
            visibility.flags[count - 1] = isVisible ? 1 : 0
            if !isVisible { visibility.hiddenCount += 1 }
            fixed &+= step
            offset += 1
            count -= 1
        }
    }

    /// `fistp` under the truncating control word: out of range (or NaN) stores 0x80000000.
    @inline(__always)
    static func truncated(_ value: Float) -> Int32 {
        guard value >= -0x1p31, value < 0x1p31 else { return Int32.min }
        return Int32(value)
    }
}

extension TurbulentSpans {
    /// Turbulent8 on translucent water (`r_transwater`): each span is tested against the depth buffer
    /// first and skipped if wholly hidden; a span with no hidden pixel blends every pixel
    /// (_D_DrawTurbulent8TQuickSpan). Otherwise a hidden pixel only moves the destination: s and t do not
    /// step past it (_D_DrawTurbulent8TSpan), so the texture slips one step back for each.
    static func drawTranslucent(
        spans: [Span], first: Int?, gradients: SpanGradients, texture: [UInt8], tables: TurbulenceTables,
        time: Double, target: inout TranslucentSpans.Target, visibility: inout TranslucentSpans.Visibility
    ) {
        let phase = TurbulenceTables.phase(time: time)
        let coordinateMask = (Int32(TurbulenceTables.cycle) << 16) - 1
        var current = first
        while let index = current {
            let span = spans[index]
            current = span.next
            TranslucentSpans.findVisibility(of: span, gradients: gradients, target: target, into: &visibility)
            guard visibility.hiddenCount != span.count else { continue }
            let testsEachPixel = visibility.hiddenCount != 0
            var destination = target.rowWidth * Int(span.v) + Int(span.u)
            var walk = PerspectiveWalk(
                u: span.u, v: span.v, count: span.count, gradients: gradients, step: step, stepShift: stepShift)
            var pixel: Int32 = 0
            repeat {
                let run = walk.nextRun()
                var s = walk.s & coordinateMask
                var t = walk.t & coordinateMask
                for _ in 0..<run.count {
                    if !testsEachPixel || visibility.isVisible(pixel, of: span.count) {
                        let texel = rippledTexel(s: s, t: t, phase: phase, tables: tables)
                        target.blend(texture.indices.contains(texel) ? texture[texel] : 0, at: destination)
                        s &+= run.sStep
                        t &+= run.tStep
                    }
                    destination += 1
                    pixel += 1
                }
                walk.endRun()
            } while walk.remaining > 0
        }
    }
}
