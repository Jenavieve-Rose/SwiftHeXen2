// SPDX-License-Identifier: GPL-2.0-or-later
// The scene's draw calls, in the groups Raven's HeXen II r_main.c (R_RenderView_) draws them: brushes, alias
// models and sprites by draw mode (r_alias.c), and translucent world surfaces (r_surf.c, d_scan.c).
import HexenAssets
import HexenClient
import HexenSoftwareRenderer
import Metal

extension MetalRenderer {
    // The frame's light styles, lights, sky and ripple, which every brush draw reads.
    func bindWorldState(_ plan: FramePlan, arena: UploadArena) {
        let buffer = arena.buffer
        let fragment = fragmentArguments
        fragment.bind(buffer, offset: plan.stylesOffset, at: 5)
        fragment.bind(buffer, offset: plan.lightsOffset, at: 7)
        fragment.bind(buffer, offset: plan.sceneOffset, at: 8)
        fragment.bind(buffer, offset: plan.skyOffset, at: 9)
        fragment.bind(surfaceRipple, at: 10)
    }

    func encodeBrushes(_ draws: [BrushDraw], arena: UploadArena, encoder: any MTL4RenderCommandEncoder) {
        let buffer = arena.buffer
        let fragment = fragmentArguments
        fragment.bind(colormap, at: 6)
        for draw in draws {
            let brush = draw.brush
            vertexArguments.bind(brush.vertices, at: 0)
            vertexArguments.bind(buffer, offset: draw.drawOffset, at: 1)
            fragment.bind(brush.faces, at: 0)
            fragment.bind(buffer, offset: draw.frameOffset, at: 1)
            fragment.bind(brush.textures, at: 2)
            fragment.bind(brush.texels, at: 3)
            fragment.bind(brush.lighting, at: 4)
            fragment.bind(buffer, offset: draw.drawOffset, at: 11)
            encoder.drawIndexedPrimitives(
                primitiveType: .triangle, indexCount: draw.indexCount, indexType: .uint32,
                indexBuffer: buffer.gpuAddress + UInt64(draw.indexOffset),
                indexBufferLength: draw.indexCount * MemoryLayout<UInt32>.stride)
        }
    }

    /// R_EdgeDrawing (true): the nearest translucent face in front of everything drawn so far blends over it,
    /// once per pixel, and the depth buffer keeps what is behind the water. The first draw finds each pixel's
    /// nearest translucent face; the second blends it.
    func encodeTranslucentBrushes(
        _ plan: FramePlan, arena: UploadArena, encoder: any MTL4RenderCommandEncoder
    ) {
        guard !plan.translucentBrushDraws.isEmpty else { return }
        encoder.setDepthStencilState(pipelines.depthLessEqualReadOnly)
        for pipeline in [pipelines.translucentDepth, pipelines.translucentWorld] {
            encoder.setRenderPipelineState(pipeline)
            encodeBrushes(plan.translucentBrushDraws, arena: arena, encoder: encoder)
        }
        encoder.setDepthStencilState(pipelines.depthLess)
    }

    func encodeModels(
        _ draws: [ModelDraw], viewport: MTLViewport, arena: UploadArena, encoder: any MTL4RenderCommandEncoder
    ) {
        for draw in draws {
            var depthRange = viewport
            switch draw.kind {
            case .alias, .weapon:
                encoder.setRenderPipelineState(draw.rule.blends ? pipelines.modelBlend : pipelines.model)
                encoder.setCullMode(.back)
                if draw.kind == .weapon { depthRange.zfar = Double(ClipSpace.viewWeaponDepthRange) }
            case .sprite:
                encoder.setRenderPipelineState(draw.rule.blends ? pipelines.spriteBlend : pipelines.sprite)
                encoder.setCullMode(.none)
            }
            encoder.setDepthStencilState(draw.rule.writesDepth ? pipelines.depthLess : pipelines.depthLessReadOnly)
            encoder.setViewport(depthRange)
            vertexArguments.bind(arena.buffer, offset: draw.vertexOffset, at: 0)
            vertexArguments.bind(arena.buffer, offset: draw.uniformOffset, at: 1)
            fragmentArguments.bind(draw.texels, at: 0)
            fragmentArguments.bind(arena.buffer, offset: draw.uniformOffset, at: 1)
            fragmentArguments.bind(draw.colormap ?? colormap, at: 6)
            encoder.drawPrimitives(primitiveType: .triangle, vertexStart: 0, vertexCount: draw.vertexCount)
        }
        encoder.setCullMode(.back)
        encoder.setDepthStencilState(pipelines.depthLess)
        encoder.setViewport(viewport)
    }

    /// The view rectangle in render pixels, with Metal's full depth range.
}
