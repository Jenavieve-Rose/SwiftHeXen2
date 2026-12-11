// SPDX-License-Identifier: GPL-2.0-or-later
// The draw modes follow Raven's HeXen II r_alias.c (the D_PolysetDraw…/D_PolysetDrawT… dispatch) and r_main.c
// (R_DrawEntitiesOnList's second pass). Each mode is one of the assembly files d_polysa.asm to d_polysa5.asm;
// the pixel rules are those of the project's scalar translation, Reference/translated/d_polysa.c (plot).
import HexenAssets
import HexenFoundation

/// How an alias model's texels reach the screen. Each mode was a separate copy of the triangle assembly that
/// differs only in what happens once a pixel passes the depth test.
package enum AliasDrawMode: Sendable {
    /// d_polysa.asm: lit texels, depth written.
    case opaque
    /// d_polysa2.asm (`DRF_TRANSLUCENT`): colour 0 is a hole; the lit texel blends through `mainTransTable`;
    /// depth is never written.
    case translucent
    /// d_polysa3.asm (`EF_TRANSPARENT`): colour 0 is a hole; texels with bit 0 set blend, others are opaque.
    case transparent
    /// d_polysa4.asm (`EF_HOLEY`): colour 0 is a hole; the rest is opaque.
    case holey
    /// d_polysa5.asm (`EF_SPECIAL_TRANS`): colour 0 is a hole; the unlit texel blends through `transTable`;
    /// depth is never written.
    case specialTranslucent

    /// r_alias.c's precedence: the model's special translucency, then the entity's translucency, then the
    /// model's transparency and holes.
    package init(modelFlags: ModelFlags, drawFlags: DrawFlags) {
        if modelFlags.contains(.specialTranslucent) {
            self = .specialTranslucent
        } else if drawFlags.isTranslucent {
            self = .translucent
        } else if modelFlags.contains(.transparent) {
            self = .transparent
        } else if modelFlags.contains(.holey) {
            self = .holey
        } else {
            self = .opaque
        }
    }

    /// R_DrawEntitiesOnList draws every model that is not opaque in a second pass, after the opaque ones.
    package var drawsInSecondPass: Bool { self != .opaque }
}

/// Where a pixel comes from. The holey and transparent copies write depth at different moments on the two
/// paths: before the colour 0 test for a single point, after it in the span loop.
enum AliasPlotPath: Sendable {
    case point
    case span
}

extension AliasRasterizer {
    /// d_polysa.c's plot: the mode's pixel rule once the depth test has passed. `row` is the colormap offset of
    /// the pixel's light; the special mode reads no light.
    @inline(__always)
    static func plot<Pixels: ScreenPixels>(
        _ path: AliasPlotPath, at offset: Int, depth: Int16, texel: UInt8, row: Int, setup: AliasDrawSetup,
        into framebuffer: inout Pixels
    ) {
        switch setup.mode {
        case .opaque:
            framebuffer[depth: offset] = depth
            framebuffer[pixel: offset] = lit(texel, row: row, setup: setup)
        case .translucent:
            guard texel != 0 else { return }
            let shaded = Int(lit(texel, row: row, setup: setup))
            framebuffer[pixel: offset] = setup.tints.surfaces[(shaded << 8) + Int(framebuffer[pixel: offset])]
        case .transparent, .holey:
            if path == .point { framebuffer[depth: offset] = depth }
            guard texel != 0 else { return }
            if path == .span { framebuffer[depth: offset] = depth }
            var color = lit(texel, row: row, setup: setup)
            if setup.mode == .transparent && texel & 1 != 0 {
                color = setup.tints.surfaces[(Int(color) << 8) + Int(framebuffer[pixel: offset])]
            }
            framebuffer[pixel: offset] = color
        case .specialTranslucent:
            guard texel != 0 else { return }
            framebuffer[pixel: offset] = setup.tints.models[(Int(texel) << 8) + Int(framebuffer[pixel: offset])]
        }
    }

    /// The texel through the light's colormap row. The light steps across a triangle from vertex values of at
    /// most row 63 (R_ALIAS.C: `(255 - light) << VID_CBITS`), but the stepping can end a row past the table, which
    /// d_polysa.asm reads from whatever memory follows the colormap; the Swift port reads the darkest row
    /// instead (design doc chunk 10.4: a 1280 by 1024 timedemo of `paladin-demo1` reached row 64).
    @inline(__always)
    static func lit(_ texel: UInt8, row: Int, setup: AliasDrawSetup) -> UInt8 {
        setup.colormap[min(row, setup.colormap.count - 256) + Int(texel)]
    }
}
