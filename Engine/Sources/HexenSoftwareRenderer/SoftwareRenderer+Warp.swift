// SPDX-License-Identifier: GPL-2.0-or-later
// The underwater warp follows id Software's WinQuake d_warp.c (D_WarpScreen), unchanged in HeXen II.
import HexenFoundation

/// D_WarpScreen's `rowptr` and `column` tables: where each displaced row and column of the view starts.
struct WarpLookup {
    private(set) var rect = PixelRect(x: 0, y: 0, width: 0, height: 0)
    private(set) var rows: [Int] = []
    private(set) var columns: [Int] = []

    /// Builds the tables for `rect` unless they are already for it.
    mutating func prepare(for rect: PixelRect, rowWidth: Int) {
        guard rect != self.rect || rows.isEmpty else { return }
        self.rect = rect
        let amplitude = TurbulenceTables.screenAmplitude
        let width = rect.width
        let height = rect.height
        let widthRatio = Float(width) / Float(rect.width)
        let heightRatio = Float(height) / Float(rect.height)
        rows = (0..<(height + amplitude * 2)).map { v in
            let row = Int32(saturating: Float(v) * heightRatio * Float(height) / Float(height + amplitude * 2))
            return rect.y * rowWidth + rowWidth * Int(row)
        }
        columns = (0..<(width + amplitude * 2)).map { u in
            rect.x + Int(Int32(saturating: Float(u) * widthRatio * Float(width) / Float(width + amplitude * 2)))
        }
    }
}

extension SoftwareRenderer {
    /// D_WarpScreen: the underwater view, each row and column displaced by the screen sine table.
    package func warpScreen() {
        let rect = projection.rect
        let rowWidth = framebuffer.width
        warpLookup.prepare(for: rect, rowWidth: rowWidth)
        let rows = warpLookup.rows
        let columns = warpLookup.columns
        let phase = TurbulenceTables.phase(time: time)
        let ripple = turbulence.screen
        warpSource.replaceSubrange(warpSource.indices, with: framebuffer.pixels)
        // Each band writes only its own rows and reads the copy, so the bands cannot disturb one another.
        let source = warpSource
        let bands = IndexedFramebuffer.bands(for: rect.y..<(rect.y + rect.height))
        framebuffer.withBands(bands) { _, band in
            for row in band.rows {
                let v = Int(row) - rect.y
                let destination = Int(row) * rowWidth + rect.x
                let columnBase = ripple[phase + v]
                for u in 0..<rect.width {
                    band.pixels[destination + u] = source[rows[v + ripple[phase + u]] + columns[columnBase + u]]
                }
            }
        }
    }
}
