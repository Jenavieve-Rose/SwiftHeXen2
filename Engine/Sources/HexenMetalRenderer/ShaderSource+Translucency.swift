// SPDX-License-Identifier: GPL-2.0-or-later
// The translucent world follows Raven's HeXen II r_main.c (R_EdgeDrawing (true), after every model) and the
// assembly the game ran: r_edgeb.asm (R_GenerateTSpans: a translucent surface gets a span only where it is the
// nearest surface), d_draw.asm (D_DrawSingleZSpans: drawn only in front of the depth buffer, which it never
// writes), d_draw16t.asm (D_DrawSpans16T) and d_scana.asm (D_DrawTurbulent8TSpan), each blending through
// mainTransTable. Reference/translated/ holds their scalar translations.

extension ShaderSource {
    static let translucentWorldShaders = """
        // The first draw of the translucent faces keeps, per pixel, the depth of the nearest one in front of
        // the depth buffer. It reads and writes the pass's own scratch attachment, never the depth buffer.
        struct NearestTranslucent {
            float depth [[color(2)]];
        };

        fragment NearestTranslucent translucentDepthFragment(WorldVarying in [[stage_in]],
                                                             float nearest [[color(2)]]) {
            return { min(nearest, in.position.z) };
        }

        struct TranslucentOutput {
            uint index [[color(0)]];
            uint object [[color(1)]];
            float nearest [[color(2)]];
        };

        // The second draw blends the nearest translucent face over the pixel below, once: the pixel's nearest
        // depth is then spent (-1), so a face at the same depth cannot blend a second time. `*BLACK` faces and,
        // with r_transwater off, turbulent ones are written rather than blended.
        fragment TranslucentOutput worldTranslucentFragment(WorldVarying in [[stage_in]], WORLD_BINDINGS,
                                                            texture2d<uint> surfaceTints [[texture(2)]],
                                                            uint destination [[color(0)]],
                                                            float nearest [[color(2)]]) {
            if (in.position.z != nearest) discard_fragment();
            FaceRecord face = faces[in.face];
            FaceFrame state = frames[in.face - draw.identity.y];
            uint source = surfaceIndex(in, face, state, textures, texels, lighting, styles, colormap, lights, scene,
                                       skyTile, ripple, draw);
            bool written = face.lighting.z == 3 || (face.lighting.z == 2 && (draw.identity.z & 2u) != 0);
            TranslucentOutput out;
            out.index = written ? source : tint(surfaceTints, source, destination);
            out.object = draw.identity.x | in.face;
            out.nearest = -1.0f;
            return out;
        }
        """
}
