// SPDX-License-Identifier: GPL-2.0-or-later
// HeXen II's second, translucent edge pass follows Raven's R_MAIN.C (R_EdgeDrawing (true)); its span
// generation is in ScanState+TranslucentSpans.swift.

extension SoftwareRenderer {
    /// R_EdgeDrawing (false), after the brush entities: the edges and surfaces the second pass starts from.
    func saveEdgesForTranslucency() {
        translucentPass.savedEdges.replaceSubrange(0..<scan.edgeCount, with: scan.edges[0..<scan.edgeCount])
        translucentPass.savedSurfaces.replaceSubrange(
            0..<scan.surfaceCount, with: scan.surfaces[0..<scan.surfaceCount])
    }

    /// R_EdgeDrawing (true): the same edges scanned again, drawing only the translucent surfaces on top.
    /// Raven's copy is sized to hold every edge and surface, so `AllowTranslucency` is never false.
    func scanTranslucentEdges() {
        guard translucentPass.rowCount > 0 else { return }
        scan.edges.replaceSubrange(0..<scan.edgeCount, with: translucentPass.savedEdges[0..<scan.edgeCount])
        scan.surfaces.replaceSubrange(
            0..<scan.surfaceCount, with: translucentPass.savedSurfaces[0..<scan.surfaceCount])
        scanEdges(translucent: true)
    }
}
