// SPDX-License-Identifier: GPL-2.0-or-later
// The scan-line edge sorter's frame and row loop follows Raven's HeXen II R_EDGE.C (R_BeginEdgeFrame,
// R_ScanEdges), WinQuake's with a second, translucent pass (SoftwareRenderer+TranslucentScan.swift). The
// per-edge work is `ScanState`'s, one mutating call per row.

extension SoftwareRenderer {
    /// R_BeginEdgeFrame: empties the edge and surface pools and the per-row edge lists.
    func beginEdgeFrame() {
        scan.beginFrame(rows: projection.rect.y..<projection.rect.bottom)
        currentKey = 0
    }

    /// R_ScanEdges: walks the view row by row, turning the active edges into spans on each surface, and
    /// draws the surfaces whenever the span pool fills and once at the end. The first pass notes the rows
    /// with a translucent surface; the second generates spans on those rows only.
    func scanEdges(translucent: Bool = false) {
        let rect = projection.rect
        scan.spanCount = 0
        if !translucent { translucentPass.rowCount = 0 }
        let spanLimit = ScanLimits.spanCapacity - rect.width
        scan.resetActiveEdgeTable(for: rect)
        let lastRow = max(rect.y, rect.bottom - 1)
        for row in rect.y..<lastRow {
            scanRow(row, translucent: translucent)
            if scan.spanCount >= spanLimit {
                drawSurfaces(translucent: translucent)
                scan.clearSpans()
            }
            scan.endRow(row)
        }
        scanRow(lastRow, translucent: translucent)
        drawSurfaces(translucent: translucent)
    }

    private func scanRow(_ row: Int, translucent: Bool) {
        scan.beginRow(row)
        if !translucent {
            scan.generateSpans()
            let isFound = scan.isTranslucentFoundOnRow
            translucentPass.rows[row] = isFound
            if isFound { translucentPass.rowCount += 1 }
        } else if translucentPass.rows[row] {
            scan.generateTranslucentSpans()
        }
    }
}
