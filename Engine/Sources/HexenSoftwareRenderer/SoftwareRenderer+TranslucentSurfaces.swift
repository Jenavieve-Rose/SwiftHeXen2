// SPDX-License-Identifier: GPL-2.0-or-later
// HeXen II's translucent surfaces follow Raven's D_EDGE.C (D_DrawSurfaces (true)) and D_SCAN.C (Turbulent8).

extension SoftwareRenderer {
    /// D_DrawSurfaces (true): each translucent surface with spans, in surface order. A `*BLACK` surface is
    /// filled and writes depth; nothing else does, so what is drawn later tests against what lies behind.
    /// Liquids blend through Turbulent8 when translucent water is on and are drawn opaque, untested, when it
    /// is off; anything else blends its lit surface with D_DrawSpans16T.
    func drawTranslucentSurfaces() {
        let worldOrigin = view.transform(view.modelOrigin)
        let rowWidth = framebuffer.width
        // The screen, depth and flag buffers move into the blend target and back, so nothing is copied.
        var target = TranslucentSpans.Target(
            pixels: [], depth: [], rowWidth: rowWidth, table: aliasState.tints.surfaces)
        var visibility = TranslucentSpans.Visibility()
        swap(&target.pixels, &framebuffer.pixels)
        swap(&target.depth, &framebuffer.depth)
        swap(&visibility, &translucentPass.visibility)
        defer {
            swap(&target.pixels, &framebuffer.pixels)
            swap(&target.depth, &framebuffer.depth)
            swap(&visibility, &translucentPass.visibility)
        }
        for index in SurfaceSlot.firstFace..<surfaceCount {
            let surface = surfaces[index]
            guard let first = surface.spans, surface.flags.contains(.translucent) else { continue }
            var gradients = SpanGradients(surface: surface)
            if surface.flags.contains(.drawBlack) {
                SpanDrawing.drawSolid(spans: spans, first: first, color: 0, pixels: &target.pixels, rowWidth: rowWidth)
                SpanDrawing.drawDepth(
                    spans: spans, first: first, gradients: gradients, depth: &target.depth, rowWidth: rowWidth)
                continue
            }
            drawFace(
                surface, gradients: &gradients, worldOrigin: worldOrigin,
                turbulent: { gradients, texture in
                    drawTranslucentLiquid(
                        first: first, gradients: gradients, texture: texture, target: &target, visibility: &visibility)
                },
                textured: { gradients, cached in
                    TranslucentSpans.drawTextured(
                        spans: spans, first: first, gradients: gradients, texture: cached.pixels,
                        textureWidth: cached.width, target: &target, visibility: &visibility)
                })
        }
    }

    // Turbulent8 with `r_transwater` off still reaches a translucent liquid (`*lowlight`, or water of a
    // translucent brush entity) and draws it opaque, over anything in front.
    private func drawTranslucentLiquid(
        first: Int, gradients: SpanGradients, texture: [UInt8], target: inout TranslucentSpans.Target,
        visibility: inout TranslucentSpans.Visibility
    ) {
        if settings.translucentWater {
            TurbulentSpans.drawTranslucent(
                spans: spans, first: first, gradients: gradients, texture: texture, tables: turbulence, time: time,
                target: &target, visibility: &visibility)
        } else {
            TurbulentSpans.draw(
                spans: spans, first: first, gradients: gradients, texture: texture, tables: turbulence, time: time,
                pixels: &target.pixels, rowWidth: target.rowWidth)
        }
    }
}
