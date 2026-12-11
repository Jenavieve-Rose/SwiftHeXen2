// SPDX-License-Identifier: GPL-2.0-or-later
// What D_DrawSurfaces (true) (Raven's D_EDGE.C) does with each translucent surface, decided before any pixel is
// drawn so the blending can run in bands of rows (ScreenBand.swift). Surfaces may overlap here, so every band
// draws them in surface order.

/// How one translucent surface's spans are drawn, and where each band starts in its span list.
struct TranslucentFill: Sendable {
    enum Kind: Sendable {
        /// A `*BLACK` surface: filled with colour 0, and its depth written.
        case black
        /// A liquid, blended through Turbulent8 with translucent water on and drawn opaque with it off.
        case liquid(texture: [UInt8], blends: Bool)
        /// A lit surface from the cache, blended through D_DrawSpans16T.
        case textured(texture: [UInt8], width: Int)
    }

    let kind: Kind
    let gradients: SpanGradients
    let bandStarts: [Int?]

    init(kind: Kind, gradients: SpanGradients, first: Int, spans: [Span], bands: [Range<Int32>]) {
        self.kind = kind
        self.gradients = gradients
        bandStarts = SurfaceFill.bandStarts(first: first, spans: spans, bands: bands)
    }

    /// Draws this surface's spans in band `index`, blending through `table`. `visibility` is the band's own.
    func draw(
        band index: Int, _ band: ScreenBand, spans: [Span], table: [UInt8], turbulence: TurbulenceTables,
        time: Double, visibility: inout TranslucentSpans.Visibility
    ) {
        guard let first = bandStarts[index] else { return }
        var target = TranslucentSpans.Target(band: band, table: table)
        switch kind {
        case .black:
            SpanDrawing.drawSolid(spans: spans, first: first, color: 0, into: band)
            SpanDrawing.drawDepth(spans: spans, first: first, gradients: gradients, into: band)
        case .liquid(let texture, let blends):
            if blends {
                TurbulentSpans.drawTranslucent(
                    spans: spans, first: first, gradients: gradients, texture: texture, tables: turbulence, time: time,
                    target: &target, visibility: &visibility)
            } else {
                // Turbulent8 with `r_transwater` off still reaches a translucent liquid (`*lowlight`, or water of
                // a translucent brush entity) and draws it opaque, over anything in front.
                TurbulentSpans.draw(
                    spans: spans, first: first, gradients: gradients, texture: texture, tables: turbulence, time: time,
                    into: band)
            }
        case .textured(let texture, let width):
            TranslucentSpans.drawTextured(
                spans: spans, first: first, gradients: gradients, texture: texture, textureWidth: width,
                target: &target, visibility: &visibility)
        }
    }
}
