// SPDX-License-Identifier: GPL-2.0-or-later
// HeXen II's second, translucent edge pass follows Raven's R_MAIN.C (R_EdgeDrawing (true)) and r_edgeb.asm
// (_R_GenerateTSpans and its TrailingEdge), which exists only as assembly; Reference/translated/r_edgeb.c is
// the scalar translation this follows line for line.

extension SoftwareRenderer {
    /// R_EdgeDrawing (false), after the brush entities: the edges and surfaces the second pass starts from.
    func saveEdgesForTranslucency() {
        for index in 0..<edgeCount { translucentPass.savedEdges[index] = edges[index] }
        for index in 0..<surfaceCount { translucentPass.savedSurfaces[index] = surfaces[index] }
    }

    /// R_EdgeDrawing (true): the same edges scanned again, drawing only the translucent surfaces on top.
    /// Raven's copy is sized to hold every edge and surface, so `AllowTranslucency` is never false.
    func scanTranslucentEdges() {
        guard translucentPass.rowCount > 0 else { return }
        for index in 0..<edgeCount { edges[index] = translucentPass.savedEdges[index] }
        for index in 0..<surfaceCount { surfaces[index] = translucentPass.savedSurfaces[index] }
        scanEdges(translucent: true)
    }

    /// _R_GenerateTSpans: one row's edges, sorting every surface as the first pass does, but emitting spans
    /// only for translucent ones. Unlike R_LeadingEdge it reads columns with a logical shift, sorts brush
    /// entities on one plane with single-precision 0.999 and 1.001, and takes an edge with no trailing
    /// surface as leading without testing it has one.
    func generateTranslucentSpans() {
        let background = SurfaceSlot.background
        surfaces[background].next = background
        surfaces[background].previous = background
        surfaces[background].lastU = edges[EdgeNode.head].u >> 20
        var edge = edges[EdgeNode.head].next
        while edge != EdgeNode.tail {
            let trailing = edges[edge].trailingSurface
            if trailing != 0 {
                translucentTrailingEdge(surface: trailing, edge: edge)
                if edges[edge].leadingSurface == 0 {
                    edge = edges[edge].next
                    continue
                }
            }
            translucentLeadingEdge(edge)
            edge = edges[edge].next
        }
        closeTranslucentRow()
    }

    // r_edgeb.asm TrailingEdge: an inverted span keeps its decremented count (R_TrailingEdge sets 0).
    private func translucentTrailingEdge(surface: Int, edge: Int) {
        surfaces[surface].spanState -= 1
        guard surfaces[surface].spanState == 0 else { return }
        if surface == surfaces[SurfaceSlot.background].next {
            let column = logicalColumn(of: edge)
            let lastU = surfaces[surface].lastU
            if column > lastU, surfaces[surface].flags.contains(.translucent) {
                addSpan(to: surface, from: lastU, to: column)
            }
            surfaces[surfaces[surface].next].lastU = column
        }
        surfaces[surfaces[surface].previous].next = surfaces[surface].next
        surfaces[surfaces[surface].next].previous = surfaces[surface].previous
    }

    // Lgs_leading: a surface met twice on the row (`spanstate` not 0) only counts up.
    private func translucentLeadingEdge(_ edge: Int) {
        let surface = edges[edge].leadingSurface
        guard surfaces[surface].spanState == 0 else {
            surfaces[surface].spanState += 1
            return
        }
        surfaces[surface].spanState = 1
        let key = surfaces[surface].key
        var other = surfaces[SurfaceSlot.background].next
        var isNewTop = key < surfaces[other].key
        if surfaces[surface].isInSubmodel {
            if !isNewTop, key == surfaces[other].key {
                isNewTop = translucentSortsInFront(surface, of: other, at: edge)
            }
            if !isNewTop { other = submodelPosition(of: surface, after: other, at: edge) }
        } else if !isNewTop {
            repeat { other = surfaces[other].next } while key >= surfaces[other].key
        }
        if isNewTop {
            let column = logicalColumn(of: edge)
            let lastU = surfaces[other].lastU
            surfaces[surface].lastU = column
            if column > lastU, surfaces[other].flags.contains(.translucent) {
                addSpan(to: other, from: lastU, to: column)
            }
        }
        surfaces[surface].next = other
        surfaces[surface].previous = surfaces[other].previous
        surfaces[surfaces[other].previous].next = surface
        surfaces[other].previous = surface
    }

    // Lsortloop: past every surface with a smaller key, and past brush surfaces on the same plane that are
    // in front.
    private func submodelPosition(of surface: Int, after start: Int, at edge: Int) -> Int {
        let key = surfaces[surface].key
        var other = start
        while true {
            repeat { other = surfaces[other].next } while key > surfaces[other].key
            guard key == surfaces[other].key else { return other }
            if translucentSortsInFront(surface, of: other, at: edge) { return other }
        }
    }

    // Two brush surfaces on one plane, sorted on 1/z in single precision: in front if nearer by 0.1%,
    // behind if further by 0.1%, otherwise in front when getting nearer faster to the right.
    private func translucentSortsInFront(_ surface: Int, of other: Int, at edge: Int) -> Bool {
        let column = Float(edges[edge].u &- Self.fixed20Fraction) * Float(1.0 / 1_048_576.0)
        let newDepth = translucentInverseDepth(surfaces[surface], column: column)
        let testDepth = translucentInverseDepth(surfaces[other], column: column)
        if newDepth * Float(0.999) >= testDepth { return true }
        if testDepth > newDepth * Float(1.001) { return false }
        return surfaces[surface].inverseDepthStepU >= surfaces[other].inverseDepthStepU
    }

    // (fu × zistepu + ziorigin) + fv × zistepv, the assembly's order.
    private func translucentInverseDepth(_ surface: ScanSurface, column: Float) -> Float {
        (column * surface.inverseDepthStepU + surface.inverseDepthOrigin) + currentRowFloat * surface.inverseDepthStepV
    }

    // `shr eax,20`.
    private func logicalColumn(of edge: Int) -> Int32 {
        Int32(bitPattern: UInt32(bitPattern: edges[edge].u) >> 20)
    }

    // Lgs_lastspan: the front surface's span to the right edge if it is translucent, then every surface on
    // the stack starts the next row closed.
    private func closeTranslucentRow() {
        let background = SurfaceSlot.background
        let front = surfaces[background].next
        let right = edges[EdgeNode.tail].u >> 20
        if right > surfaces[front].lastU, surfaces[front].flags.contains(.translucent) {
            addSpan(to: front, from: surfaces[front].lastU, to: right)
        }
        var surface = front
        repeat {
            surfaces[surface].spanState = 0
            surface = surfaces[surface].next
        } while surface != background
    }
}
