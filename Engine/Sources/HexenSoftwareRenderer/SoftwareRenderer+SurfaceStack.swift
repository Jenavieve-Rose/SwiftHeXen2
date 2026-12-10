// SPDX-License-Identifier: GPL-2.0-or-later
// Keeping the surfaces under the scan position sorted front to back follows Raven's HeXen II R_EDGE.C
// (R_LeadingEdge, R_TrailingEdge): WinQuake's, with translucent surfaces left out of the first pass.

extension SoftwareRenderer {
    /// R_TrailingEdge: a surface ends here; if it was in front, its span closes and the next one's starts.
    /// HeXen II resets the count of a surface that does not close (an inverted span, or a translucent
    /// surface that never opened) to 0 rather than leaving it below zero.
    func trailingEdge(surface: Int, edge: Int) {
        surfaces[surface].spanState -= 1
        guard surfaces[surface].spanState == 0 else {
            surfaces[surface].spanState = 0
            return
        }
        if surface == surfaces[SurfaceSlot.background].next {
            let column = edges[edge].u >> 20
            if column > surfaces[surface].lastU, !surfaces[surface].flags.contains(.translucent) {
                addSpan(to: surface, from: surfaces[surface].lastU, to: column)
            }
            surfaces[surfaces[surface].next].lastU = column
        }
        surfaces[surfaces[surface].previous].next = surfaces[surface].next
        surfaces[surfaces[surface].next].previous = surfaces[surface].previous
    }

    /// R_LeadingEdge: a surface starts here; it is inserted by key, and if it lands in front the span of
    /// the surface it covers closes. A translucent surface is not inserted: the row is marked for the
    /// second pass (`FoundTrans`).
    func leadingEdge(_ edge: Int) {
        let surface = edges[edge].leadingSurface
        guard surface != 0 else { return }
        guard !surfaces[surface].flags.contains(.translucent) else {
            translucentPass.isFoundOnRow = true
            return
        }
        surfaces[surface].spanState += 1
        guard surfaces[surface].spanState == 1 else { return }
        let key = surfaces[surface].key
        var other = surfaces[SurfaceSlot.background].next
        var isNewTop = key < surfaces[other].key
        if !isNewTop, surfaces[surface].isInSubmodel, key == surfaces[other].key {
            isNewTop = submodelSortsInFront(surface, of: other, at: edge)
        }
        if !isNewTop {
            search: while true {
                repeat { other = surfaces[other].next } while key > surfaces[other].key
                guard key == surfaces[other].key else { break search }
                if surfaces[surface].isInSubmodel, submodelSortsInFront(surface, of: other, at: edge) {
                    break search
                }
            }
        }
        if isNewTop {
            let column = edges[edge].u >> 20
            if column > surfaces[other].lastU, !surfaces[other].flags.contains(.translucent) {
                addSpan(to: other, from: surfaces[other].lastU, to: column)
            }
            surfaces[surface].lastU = column
        }
        surfaces[surface].next = other
        surfaces[surface].previous = surfaces[other].previous
        surfaces[surfaces[other].previous].next = surface
        surfaces[other].previous = surface
    }

    // Brush entities in one leaf share a key, so their order comes from depth at the edge: in front if
    // nearer by more than 1%, or within 1% and getting nearer faster to the right.
    private func submodelSortsInFront(_ surface: Int, of other: Int, at edge: Int) -> Bool {
        let column = Double(Float(edges[edge].u &- Self.fixed20Fraction)) * (1.0 / Double(Self.fixed20One))
        let newDepth = inverseDepth(of: surfaces[surface], column: column)
        let testDepth = inverseDepth(of: surfaces[other], column: column)
        if newDepth * 0.99 >= testDepth { return true }
        return newDepth * 1.01 >= testDepth
            && surfaces[surface].inverseDepthStepU >= surfaces[other].inverseDepthStepU
    }

    // `d_ziorigin + fv*d_zistepv` stays in float; adding `fu*d_zistepu` promotes to double.
    private func inverseDepth(of surface: ScanSurface, column: Double) -> Double {
        Double(surface.inverseDepthOrigin + currentRowFloat * surface.inverseDepthStepV)
            + column * Double(surface.inverseDepthStepU)
    }
}
