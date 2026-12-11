// SPDX-License-Identifier: GPL-2.0-or-later
// The left-edge and span loops follow Raven's HeXen II d_polyse.c (D_RasterizeAliasPolySmooth's steps) and
// d_polysa.asm (_D_PolysetScanLeftEdge, _D_PolysetDrawSpans8), which exists only as assembly; the reference is
// the project's scalar translation, Reference/translated/d_polysa.c.

/// The steps a left edge takes per row, whole and with the extra pixel (`d_*basestep`, `d_*extrastep`).
private struct LeftEdgeSteps {
    var destination = 0
    var count: Int32 = 0
    var texel = 0
    var sFraction: Int32 = 0
    var tFraction: Int32 = 0
    var light: Int32 = 0
    var depth: Int32 = 0

    init(across: Int32, lightStepX: Int32, gradients: AliasGradients, skinWidth: Int32, rowWidth: Int) {
        let s = gradients.sY &+ gradients.sX &* across
        let t = gradients.tY &+ gradients.tX &* across
        destination = rowWidth + Int(across)
        count = across
        texel = Int((s >> 16) &+ (t >> 16) &* skinWidth)
        sFraction = s & 0xFFFF
        tFraction = t & 0xFFFF
        light = gradients.lightY &+ lightStepX &* across
        depth = gradients.depthY &+ gradients.depthX &* across
    }
}

extension AliasSpanPackage {
    /// One row down the left edge: the fractions' carries move the texel a column or a skin row on.
    fileprivate mutating func advance(by steps: LeftEdgeSteps, skinWidth: Int32) {
        destination += steps.destination
        count &+= steps.count
        texel += steps.texel
        sFraction &+= steps.sFraction
        texel += Int(sFraction >> 16)
        sFraction &= 0xFFFF
        tFraction &+= steps.tFraction
        if tFraction & 0x10000 != 0 {
            texel += Int(skinWidth)
            tFraction &= 0xFFFF
        }
        light &+= steps.light
        depth &+= steps.depth
    }
}

extension AliasRasterizer {
    /// One left edge (or its lower part): a package per row with the span's start and its interpolants.
    mutating func scanLeftEdge(
        from top: FinalVertex, to bottom: FinalVertex, rightX: Int32, keepsFraction: Bool, setup: AliasDrawSetup,
        written: inout Int
    ) {
        var height = bottom.y &- top.y
        var package = AliasSpanPackage(
            destination: Int(top.y) * rowWidth + Int(top.x), count: top.x &- rightX,
            texel: Int((top.s >> 16) &+ (top.t >> 16) &* setup.skinWidth),
            sFraction: keepsFraction ? top.s & 0xFFFF : 0, tFraction: keepsFraction ? top.t & 0xFFFF : 0,
            light: top.light, depth: top.depth)
        guard height > 1 else {
            if height == 1, written < packages.count {
                packages[written] = package
                written += 1
            }
            return
        }
        stepper = EdgeStepper(from: SIMD2(top.x, top.y), to: SIMD2(bottom.x, bottom.y))
        let lightStepX = stepper.baseStep < 0 ? gradients.lightX &- 1 : gradients.lightX
        let base = LeftEdgeSteps(
            across: stepper.baseStep, lightStepX: lightStepX, gradients: gradients, skinWidth: setup.skinWidth,
            rowWidth: rowWidth)
        let extra = LeftEdgeSteps(
            across: stepper.baseStep &+ 1, lightStepX: lightStepX, gradients: gradients, skinWidth: setup.skinWidth,
            rowWidth: rowWidth)
        while height > 0 && written < packages.count {
            packages[written] = package
            written += 1
            package.advance(by: stepper.step() ? extra : base, skinWidth: setup.skinWidth)
            height -= 1
        }
    }

    /// D_PolysetDrawSpans8: each package's row from the left edge to the right edge, depth tested. A span of
    /// no pixels is skipped and one of exactly one pixel reads its package directly (`LExactlyOneLong`).
    mutating func drawPackages<Target: AliasDrawTarget>(
        from start: Int, setup: AliasDrawSetup, into target: inout Target
    ) {
        var index = start
        let pixelCount = target.pixelCount
        repeat {
            let package = packages[index]
            let count = spanCount &- package.count
            spanCount &+= stepper.step() ? countExtraStep : stepper.baseStep
            if count > 0, package.destination >= 0, package.destination + Int(count) <= pixelCount {
                if count == 1 {
                    // LExactlyOneLong: the depth is the high half of 1/z, compared as a signed 16-bit value.
                    target.drawAliasPixel(
                        .span, at: package.destination, depth: Int16(truncatingIfNeeded: package.depth >> 16),
                        texel: Self.texel(package.texel, setup: setup), row: Int(package.light & 0xFF00), setup: setup)
                } else {
                    target.drawAliasSpan(run(package, count: Int(count)), setup: setup)
                }
            }
            index += 1
        } while index < packages.count && packages[index].count != Self.endMarker
    }

    // A package's row with LDrawLoop's packed registers (AliasSpanRun.draw).
    private func run(_ package: AliasSpanPackage, count: Int) -> AliasSpanRun {
        AliasSpanRun(
            destination: package.destination, count: count,
            tAndLight: (UInt32(bitPattern: package.tFraction) << 16) | (UInt32(bitPattern: package.light) & 0xFFFF),
            sFraction: UInt32(bitPattern: package.sFraction) << 16,
            depth: Self.rotated(UInt32(bitPattern: package.depth)), texel: package.texel,
            tStep: (gradients.tFractionX & 0xFFFF_0000) | (UInt32(bitPattern: gradients.lightX) & 0xFFFF),
            depthStep: Self.rotated(UInt32(bitPattern: gradients.depthX)), sStep: gradients.sFractionX,
            texelStep: gradients.texelStepX)
    }

    // `ror ebp,16`.
    @inline(__always)
    private static func rotated(_ value: UInt32) -> UInt32 { (value >> 16) | (value << 16) }

    // The skin byte at a texel offset; outside the skin reads as 0, where the C would read other memory.
    @inline(__always)
    static func texel(_ offset: Int, setup: AliasDrawSetup) -> UInt8 {
        offset >= 0 && offset < setup.skin.count ? setup.skin[offset] : 0
    }
}
