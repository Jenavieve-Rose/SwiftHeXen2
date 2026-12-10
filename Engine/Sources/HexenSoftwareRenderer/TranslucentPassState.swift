// SPDX-License-Identifier: GPL-2.0-or-later
// The state HeXen II keeps between its two edge passes: Raven's R_MAIN.C (R_EdgeDrawing, SaveEdges,
// SaveSurfaces) and R_EDGE.C (R_ScanEdges, TransList, TransCount, FoundTrans).

/// What the opaque edge pass leaves for the translucent one.
struct TranslucentPassState: Sendable {
    /// The edges and surfaces as they stood before the first scan, which the second scan starts from again.
    /// Allocated once at their full size, so saving and restoring copies without allocating.
    var savedEdges: [ScanEdge]
    var savedSurfaces: [ScanSurface]
    /// The rows where the first pass met a translucent surface (`TransList`); only they are scanned again.
    var rows: [Bool]
    /// How many rows met one (`TransCount`); with none the second pass is skipped.
    var rowCount = 0
    /// Whether the row being scanned has met one (`FoundTrans`).
    var isFoundOnRow = false
    /// Which pixels of a translucent span are in front (`scanList`).
    var visibility: TranslucentSpans.Visibility

    init(screenHeight: Int) {
        savedEdges = Array(repeating: ScanEdge(), count: ScanLimits.edgeCapacity + EdgeNode.firstEmitted)
        savedSurfaces = Array(repeating: ScanSurface(), count: ScanLimits.surfaceCapacity + SurfaceSlot.firstFace)
        rows = Array(repeating: false, count: screenHeight + 1)
        visibility = TranslucentSpans.Visibility(width: ScreenGeometry.maximumWidth)
    }
}
