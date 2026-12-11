// SPDX-License-Identifier: GPL-2.0-or-later
import Testing

@testable import HexenSoftwareRenderer

/// The light stepped across an alias triangle can end past the colormap's 64 rows. d_polysa.asm then reads
/// whatever memory follows the table; the Swift port reads the darkest row (design doc chunk 10.4, found by a
/// 1280 by 1024 timedemo of `paladin-demo1`, which stopped on an index out of range).
@Suite("Alias light rows past the colormap")
struct AliasLightRowTests {
    /// A colormap whose entry is its row number, so a lookup says which row it read.
    private static func setup(mode: AliasDrawMode) -> AliasDrawSetup {
        var setup = AliasDrawSetup()
        setup.colormap = (0..<(64 * 256)).map { UInt8($0 >> 8) }
        setup.mode = mode
        setup.skin = Array(repeating: 5, count: 64)
        setup.skinWidth = 8
        return setup
    }

    @Test("A row inside the table reads that row; a row past it reads the last", arguments: [0, 17, 63, 64, 255])
    func clampsRow(row: Int) {
        let setup = Self.setup(mode: .opaque)
        #expect(AliasRasterizer.lit(5, row: row << 8, setup: setup) == UInt8(min(row, 63)))
    }

    @Test("Every lit draw mode plots a pixel at row 64", arguments: [AliasDrawMode.opaque, .holey, .transparent])
    func plotsPastTheTable(mode: AliasDrawMode) {
        var framebuffer = IndexedFramebuffer(width: 4, height: 1)
        framebuffer.depth = Array(repeating: 0, count: 4)
        AliasRasterizer.plot(
            .span, at: 1, depth: 10, texel: 4, row: 64 << 8, setup: Self.setup(mode: mode), into: &framebuffer)
        #expect(framebuffer.pixels[1] == 63)
        #expect(framebuffer.depth[1] == 10)
    }

    @Test("A triangle lit past the table draws without trapping")
    func drawsTriangle() {
        var framebuffer = IndexedFramebuffer(width: 320, height: 200)
        framebuffer.depth = Array(repeating: 0, count: framebuffer.depth.count)
        let corners = [SIMD2<Int32>(10, 10), SIMD2(30, 10), SIMD2(10, 30)].map {
            FinalVertex(x: $0.x, y: $0.y, s: 0, t: 0, light: 0xFF00, depth: 1 << 20, flags: [])
        }
        var rasterizer = AliasRasterizer()
        rasterizer.drawSpans(
            corners[0], corners[1], corners[2], facesFront: true, setup: Self.setup(mode: .opaque), into: &framebuffer)
        #expect(framebuffer.pixels[15 * 320 + 12] == 63)
    }
}
