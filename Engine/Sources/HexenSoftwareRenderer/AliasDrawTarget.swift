// SPDX-License-Identifier: GPL-2.0-or-later
// What the alias rasterizer (d_polysa.asm's D_PolysetDrawSpans8 and single points, through the project's scalar
// translation Reference/translated/d_polysa.c) hands on once a triangle's rows are known: the screen draws
// them at once, or BandDrawRecorder keeps them for the row bands to draw (ScreenBand.swift).

/// A screen and depth buffer the alias pixel rules read and write.
protocol ScreenPixels {
    subscript(pixel offset: Int) -> UInt8 { get set }
    subscript(depth offset: Int) -> Int16 { get set }
}

/// Where the alias rasterizer sends a triangle's rows and points.
protocol AliasDrawTarget {
    /// Bytes from one row of the screen to the next (`screenwidth`).
    var rowWidth: Int { get }
    /// Pixels on the screen; nothing is drawn at or past this offset.
    var pixelCount: Int { get }
    /// One row of a triangle, already checked to lie on the screen.
    mutating func drawAliasSpan(_ run: AliasSpanRun, setup: AliasDrawSetup)
    /// One pixel, already checked to lie on the screen, drawn if it passes the depth test.
    mutating func drawAliasPixel(
        _ path: AliasPlotPath, at offset: Int, depth: Int16, texel: UInt8, row: Int, setup: AliasDrawSetup)
}

/// One row of a triangle with the packed interpolants of LDrawLoop at its first pixel and their steps.
struct AliasSpanRun: Sendable {
    var destination: Int
    var count: Int
    var tAndLight: UInt32
    var sFraction: UInt32
    var depth: UInt32
    var texel: Int
    let tStep: UInt32
    let depthStep: UInt32
    let sStep: UInt32
    let texelStep: Int

    /// LDrawLoop: three packed registers give results the portable C does not.
    /// - The t fraction rides in the high half of one register and the light in the low half, so the light
    ///   wraps at 16 bits and its carry adds 1 to the t fraction.
    /// - 1/z is rotated by 16 bits and stepped with an end-around carry: a carry out of the integer part adds 1
    ///   to the fraction. The depth test compares the low half, signed.
    /// - The s fraction sits in the high half; its carry and t's step the texel.
    @inline(__always)
    func draw<Pixels: ScreenPixels>(setup: AliasDrawSetup, into pixels: inout Pixels) {
        var tAndLight = tAndLight
        var sFraction = sFraction
        var depth = depth
        var texel = texel
        let skinWidth = Int(setup.skinWidth)
        for offset in destination..<(destination + count) {
            let z = Int16(truncatingIfNeeded: depth)
            if z >= pixels[depth: offset] {
                AliasRasterizer.plot(
                    .span, at: offset, depth: z, texel: AliasRasterizer.texel(texel, setup: setup),
                    row: Int(tAndLight & 0xFF00), setup: setup, into: &pixels)
            }
            let (nextT, tCarries) = tAndLight.addingReportingOverflow(tStep)
            tAndLight = nextT
            let (nextDepth, depthCarries) = depth.addingReportingOverflow(depthStep)
            depth = nextDepth &+ (depthCarries ? 1 : 0)
            let (nextS, sCarries) = sFraction.addingReportingOverflow(sStep)
            sFraction = nextS
            texel += texelStep + (tCarries ? skinWidth : 0) + (sCarries ? 1 : 0)
        }
    }
}

extension ScreenPixels {
    /// One pixel: the depth test, then the mode's pixel rule.
    @inline(__always)
    mutating func drawTestedAliasPixel(
        _ path: AliasPlotPath, at offset: Int, depth: Int16, texel: UInt8, row: Int, setup: AliasDrawSetup
    ) {
        guard depth >= self[depth: offset] else { return }
        AliasRasterizer.plot(path, at: offset, depth: depth, texel: texel, row: row, setup: setup, into: &self)
    }
}

extension IndexedFramebuffer: ScreenPixels, AliasDrawTarget {
    subscript(pixel offset: Int) -> UInt8 {
        get { pixels[offset] }
        set { pixels[offset] = newValue }
    }

    subscript(depth offset: Int) -> Int16 {
        get { depth[offset] }
        set { depth[offset] = newValue }
    }

    var rowWidth: Int { width }
    var pixelCount: Int { pixels.count }

    mutating func drawAliasSpan(_ run: AliasSpanRun, setup: AliasDrawSetup) {
        run.draw(setup: setup, into: &self)
    }

    mutating func drawAliasPixel(
        _ path: AliasPlotPath, at offset: Int, depth: Int16, texel: UInt8, row: Int, setup: AliasDrawSetup
    ) {
        drawTestedAliasPixel(path, at: offset, depth: depth, texel: texel, row: row, setup: setup)
    }
}

extension ScreenBand: ScreenPixels {
    subscript(pixel offset: Int) -> UInt8 {
        get { pixels[offset] }
        nonmutating set { pixels[offset] = newValue }
    }

    subscript(depth offset: Int) -> Int16 {
        get { depth[offset] }
        nonmutating set { depth[offset] = newValue }
    }
}
