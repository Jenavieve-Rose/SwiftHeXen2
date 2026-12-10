// SPDX-License-Identifier: GPL-2.0-or-later
// Distant models are drawn point by point, following Raven's HeXen II d_polysa.asm (_D_PolysetDraw,
// _D_PolysetRecursiveTriangle, _D_PolysetDrawFinalVerts), which exists only as assembly; the reference is the
// project's scalar translation, Reference/translated/d_polysa.c.

extension AliasRasterizer {
    /// D_PolysetDrawFinalVerts, HeXen II's three-vertex form: each corner of one triangle as a single pixel,
    /// before the triangle itself. Points on or past the right and bottom edges are left out.
    func drawCorners(
        _ corners: [3 of FinalVertex], setup: AliasDrawSetup, into framebuffer: inout IndexedFramebuffer
    ) {
        for index in 0..<3 {
            let vertex = corners[index]
            guard vertex.x < setup.viewLimit.x, vertex.y < setup.viewLimit.y else { continue }
            Self.plotPoint(vertex, row: Int(vertex.light & 0xFF00), setup: setup, into: &framebuffer)
        }
    }

    /// D_PolysetDraw for one triangle: a facing test in floating point, the seam fix, then subdivision down to
    /// pixels, all shaded at the first corner's light (`d_pcolormap`).
    func drawSubdivided(
        _ first: FinalVertex, _ second: FinalVertex, _ third: FinalVertex, facesFront: Bool, setup: AliasDrawSetup,
        into framebuffer: inout IndexedFramebuffer
    ) {
        let area =
            Float(first.y &- second.y) * Float(first.x &- third.x) - Float(first.y &- third.y)
            * Float(first.x &- second.x)
        guard area < 0 else { return }
        var corners: [3 of FinalVertex] = [first, second, third]
        if !facesFront {
            for index in 0..<3 where corners[index].flags.contains(.onSeam) {
                corners[index].s &+= setup.seamAdjust
            }
        }
        Self.subdivide(
            corners[0], corners[1], corners[2], row: Int(first.light & 0xFF00), setup: setup, into: &framebuffer)
    }

    // D_PolysetRecursiveTriangle: split the first long edge found and draw its midpoint, until every edge
    // spans at most one pixel. Midpoints on trailing edges are left for the neighbouring triangle. The light is
    // never interpolated.
    private static func subdivide(
        _ first: FinalVertex, _ second: FinalVertex, _ third: FinalVertex, row: Int, setup: AliasDrawSetup,
        into framebuffer: inout IndexedFramebuffer
    ) {
        let (start, end, opposite): (FinalVertex, FinalVertex, FinalVertex)
        if isLong(first, second) {
            (start, end, opposite) = (first, second, third)
        } else if isLong(second, third) {
            (start, end, opposite) = (second, third, first)
        } else if isLong(third, first) {
            (start, end, opposite) = (third, first, second)
        } else {
            return
        }
        var middle = FinalVertex()
        middle.x = (start.x &+ end.x) >> 1
        middle.y = (start.y &+ end.y) >> 1
        middle.s = (start.s &+ end.s) >> 1
        middle.t = (start.t &+ end.t) >> 1
        middle.depth = (start.depth &+ end.depth) >> 1
        let isTrailing = end.y > start.y || (end.y == start.y && end.x < start.x)
        if !isTrailing { plotPoint(middle, row: row, setup: setup, into: &framebuffer) }
        subdivide(opposite, start, middle, row: row, setup: setup, into: &framebuffer)
        subdivide(opposite, middle, end, row: row, setup: setup, into: &framebuffer)
    }

    @inline(__always)
    private static func isLong(_ from: FinalVertex, _ to: FinalVertex) -> Bool {
        let x = to.x &- from.x
        let y = to.y &- from.y
        return x < -1 || x > 1 || y < -1 || y > 1
    }

    // One point: the depth's high half compared as a signed 16-bit value; s and t read unsigned (`shr`).
    @inline(__always)
    private static func plotPoint(
        _ vertex: FinalVertex, row: Int, setup: AliasDrawSetup, into framebuffer: inout IndexedFramebuffer
    ) {
        let offset = Int(vertex.y) * framebuffer.width + Int(vertex.x)
        guard vertex.x >= 0, vertex.y >= 0, offset < framebuffer.pixels.count else { return }
        let depth = Int16(truncatingIfNeeded: UInt32(bitPattern: vertex.depth) >> 16)
        guard depth >= framebuffer.depth[offset] else { return }
        let skinRow = Int(UInt32(bitPattern: vertex.t) >> 16)
        let column = Int(UInt32(bitPattern: vertex.s) >> 16)
        let texel = texel(skinRow * Int(setup.skinWidth) + column, setup: setup)
        plot(.point, at: offset, depth: depth, texel: texel, row: row, setup: setup, into: &framebuffer)
    }
}
