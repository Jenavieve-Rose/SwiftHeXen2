// SPDX-License-Identifier: GPL-2.0-or-later
// HeXen II's translucent surfaces follow Raven's D_EDGE.C (D_DrawSurfaces (true)) and D_SCAN.C (Turbulent8).

extension SoftwareRenderer {
    /// D_DrawSurfaces (true): each translucent surface with spans, in surface order. A `*BLACK` surface is
    /// filled and writes depth; nothing else does, so what is drawn later tests against what lies behind.
    /// Liquids blend through Turbulent8 when translucent water is on and are drawn opaque, untested, when it
    /// is off; anything else blends its lit surface with D_DrawSpans16T.
    ///
    /// Each surface's fill is worked out in surface order, then the screen's bands draw them at once, each
    /// band its own rows and every surface in order, so overlapping blends come out as one thread's would.
    func drawTranslucentSurfaces() {
        let bands = IndexedFramebuffer.bands(for: projection.rect.y..<projection.rect.bottom)
        let fills = translucentFills(bands: bands)
        guard !fills.isEmpty else { return }
        let spans = scan.spans
        let table = aliasState.tints.surfaces
        let turbulence = turbulence
        let time = time
        framebuffer.withBands(bands) { index, band in
            var visibility = TranslucentSpans.Visibility(width: band.rowWidth)
            for fill in fills {
                fill.draw(
                    band: index, band, spans: spans, table: table, turbulence: turbulence, time: time,
                    visibility: &visibility)
            }
        }
    }

    // How each translucent surface with spans is drawn, in surface order.
    private func translucentFills(bands: [Range<Int32>]) -> [TranslucentFill] {
        let worldOrigin = view.transform(view.modelOrigin)
        var fills: [TranslucentFill] = []
        for index in SurfaceSlot.firstFace..<scan.surfaceCount {
            let surface = scan.surfaces[index]
            guard let first = surface.spans, surface.flags.contains(.translucent) else { continue }
            var gradients = SpanGradients(surface: surface)
            var kind: TranslucentFill.Kind?
            if surface.flags.contains(.drawBlack) {
                kind = .black
            } else {
                let blends = settings.translucentWater
                drawFace(
                    surface, gradients: &gradients, worldOrigin: worldOrigin,
                    turbulent: { _, texture in kind = .liquid(texture: texture, blends: blends) },
                    textured: { _, lookup in
                        let cached: CachedSurface
                        switch lookup {
                        case .cached(let found): cached = found
                        case .build(let build): cached = store(build, pixels: build.pixels())
                        }
                        kind = .textured(texture: cached.pixels, width: cached.width)
                    })
            }
            guard let kind else { continue }
            fills.append(
                TranslucentFill(kind: kind, gradients: gradients, first: first, spans: scan.spans, bands: bands))
        }
        return fills
    }
}
