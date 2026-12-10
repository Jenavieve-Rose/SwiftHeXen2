// SPDX-License-Identifier: GPL-2.0-or-later
// Models follow Raven's HeXen II d_polysa.asm to d_polysa5.asm (affine skins, Gouraud light through the
// entity's colormap, and the pixel rule of each draw mode), d_sprite.c with d_spr8t.asm (D_SpriteDrawSpans and
// D_SpriteDrawSpansT: index 255 is clear) and d_parta.asm (D_DrawParticle: a square drawn over equal depth,
// blended through transTable when bits 8 to 15 of its colour are set). Reference/translated/ holds the scalar
// translations of the assembly.

extension ShaderSource {
    static let modelShaders = """
        // Skin positions and light step evenly across the screen, as WinQuake's affine triangle drawer does.
        struct ModelVarying {
            float4 position [[position]];
            float2 skin [[center_no_perspective]];
            float light [[center_no_perspective]];
        };

        // R_AliasProjectFinalVert truncates each vertex to a whole screen pixel, and the triangle drawer steps
        // skin and light from there, reading pixel x at x. A screen pixel's centre is half a pixel past the
        // coordinate WinQuake gives it (`ClipSpace`), so the vertex goes to the centre of the pixel it truncates
        // to, and each pixel centre then reads what WinQuake reads for that pixel.
        static float4 snappedToScreenPixel(float4 clip, constant SceneUniforms &scene) {
            if (clip.w <= 0) return clip;
            float2 ndc = clip.xy / clip.w;
            float2 render = scene.viewRect.xy + float2(ndc.x * 0.5f + 0.5f, 0.5f - ndc.y * 0.5f) * scene.viewRect.zw;
            float2 screen = render * scene.sky.zw;
            float2 snapped = (floor(screen - 0.5f) + 0.5f) / scene.sky.zw;
            float2 local = (snapped - scene.viewRect.xy) / scene.viewRect.zw;
            return float4(float2(local.x * 2 - 1, 1 - local.y * 2) * clip.w, clip.zw);
        }

        vertex ModelVarying modelVertex(uint id [[vertex_id]], device const ModelVertex *vertices [[buffer(0)]],
                                        constant ModelUniforms &model [[buffer(1)]],
                                        constant SceneUniforms &scene [[buffer(2)]]) {
            ModelVertex v = vertices[id];
            return { snappedToScreenPixel(model.modelToClip * v.position, scene), v.skin, v.light };
        }

        static uint skinIndex(float2 skin, uint4 info, device const uchar *texels) {
            int2 texel = clamp(int2(floor(skin)), int2(0), int2(info.xy) - 1);
            return texels[uint(texel.y) * info.x + uint(texel.x)];
        }

        // The colormap row of the interpolated light: bright is low.
        static uint litIndex(uint texel, float light, device const uchar *colormap) {
            uint row = uint(max(light, 0.0f)) & 0xFF00u;
            return colormap[min(row, 63u << 8) + texel];
        }

        // d_polysa.asm and d_polysa4.asm: opaque, and holey (index 0 is a hole).
        fragment IndexOutput modelFragment(ModelVarying in [[stage_in]], device const uchar *texels [[buffer(0)]],
                                           constant ModelUniforms &model [[buffer(1)]],
                                           device const uchar *colormap [[buffer(6)]]) {
            uint texel = skinIndex(in.skin, model.skin, texels);
            if (model.skin.z == 1 && texel == 0) discard_fragment();
            return { litIndex(texel, in.light, colormap), model.identity.x };
        }

        // d_polysa3.asm (transparent: odd texels blend), d_polysa2.asm (translucent: the lit texel blends
        // through mainTransTable) and d_polysa5.asm (special: the unlit texel blends through transTable).
        // Index 0 is a hole in all three.
        fragment IndexOutput modelBlendFragment(ModelVarying in [[stage_in]], device const uchar *texels [[buffer(0)]],
                                                constant ModelUniforms &model [[buffer(1)]],
                                                device const uchar *colormap [[buffer(6)]],
                                                texture2d<uint> surfaceTints [[texture(2)]],
                                                texture2d<uint> modelTints [[texture(3)]],
                                                uint destination [[color(0)]]) {
            uint texel = skinIndex(in.skin, model.skin, texels);
            if (texel == 0) discard_fragment();
            uint index;
            if (model.skin.z == 4) {
                index = tint(modelTints, texel, destination);
            } else {
                uint lit = litIndex(texel, in.light, colormap);
                bool blends = model.skin.z == 3 || (texel & 1u) != 0;
                index = blends ? tint(surfaceTints, lit, destination) : lit;
            }
            return { index, model.identity.x };
        }

        // Sprites are textured with perspective, unlit, and clear where the index is 255.
        struct SpriteVarying {
            float4 position [[position]];
            float2 skin;
        };

        vertex SpriteVarying spriteVertex(uint id [[vertex_id]], device const ModelVertex *vertices [[buffer(0)]],
                                          constant ModelUniforms &model [[buffer(1)]]) {
            ModelVertex v = vertices[id];
            return { model.modelToClip * v.position, v.skin };
        }

        fragment IndexOutput spriteFragment(SpriteVarying in [[stage_in]], device const uchar *texels [[buffer(0)]],
                                            constant ModelUniforms &model [[buffer(1)]]) {
            uint index = skinIndex(in.skin, model.skin, texels);
            if (index == 255) discard_fragment();
            return { index, model.identity.x };
        }

        // D_SpriteDrawSpansT: a DRF_TRANSLUCENT sprite's texel blends through mainTransTable.
        fragment IndexOutput spriteBlendFragment(SpriteVarying in [[stage_in]],
                                                 device const uchar *texels [[buffer(0)]],
                                                 constant ModelUniforms &model [[buffer(1)]],
                                                 texture2d<uint> surfaceTints [[texture(2)]],
                                                 uint destination [[color(0)]]) {
            uint index = skinIndex(in.skin, model.skin, texels);
            if (index == 255) discard_fragment();
            return { tint(surfaceTints, index, destination), model.identity.x };
        }

        struct PointVarying {
            float4 position [[position]];
            float size [[point_size]];
            uint color [[flat]];
            uint object [[flat]];
        };

        // Particles arrive placed on screen already; only the view rectangle maps them to clip space.
        vertex PointVarying particleVertex(uint id [[vertex_id]], device const ScreenPoint *points [[buffer(0)]],
                                           constant SceneUniforms &scene [[buffer(1)]]) {
            ScreenPoint point = points[id];
            float2 local = (point.placement.xy - scene.viewRect.xy) / scene.viewRect.zw;
            float4 position = float4(local.x * 2 - 1, 1 - local.y * 2, point.placement.z, 1);
            return { position, point.placement.w, point.color.x, point.color.y };
        }

        fragment IndexOutput particleFragment(PointVarying in [[stage_in]], texture2d<uint> modelTints [[texture(3)]],
                                              uint destination [[color(0)]]) {
            uint index = in.color & 255u;
            bool translucent = ((in.color >> 8) & 255u) != 0;
            return { translucent ? tint(modelTints, index, destination) : index, in.object };
        }
        """

    static let calibrationShaders = """
        struct CalibrationVarying {
            float4 position [[position]];
            uint index [[flat]];
            uint object [[flat]];
        };

        vertex CalibrationVarying calibrationVertex(uint id [[vertex_id]],
                                                    device const CalibrationVertex *vertices [[buffer(0)]],
                                                    constant SceneUniforms &scene [[buffer(1)]]) {
            CalibrationVertex v = vertices[id];
            return { scene.worldToClip * v.position, v.identity.x, v.identity.y };
        }

        fragment IndexOutput calibrationFragment(CalibrationVarying in [[stage_in]]) {
            return { in.index, in.object };
        }

        // Every entry of both tint tables through the lookup every blend uses: mainTransTable's 65,536, then
        // transTable's, each at source * 256 + destination.
        kernel void tintProbe(texture2d<uint> surfaceTints [[texture(0)]], texture2d<uint> modelTints [[texture(1)]],
                              device uchar *values [[buffer(0)]], uint2 cell [[thread_position_in_grid]]) {
            uint entry = cell.y * 256 + cell.x;
            values[entry] = uchar(tint(surfaceTints, cell.y, cell.x));
            values[65536 + entry] = uchar(tint(modelTints, cell.y, cell.x));
        }
        """
}
