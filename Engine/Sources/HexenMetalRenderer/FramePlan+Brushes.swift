// SPDX-License-Identifier: GPL-2.0-or-later
// Brush drawing follows Raven's HeXen II r_main.c (R_DrawBEntitiesOnList, R_BmodelCheckBBox), r_draw.c
// (R_RenderFace, R_RenderBmodelFace: which faces are translucent), r_light.c (R_PushDlights, R_MarkLights),
// r_surf.c (R_TextureAnimation, R_BuildLightMap's absolute light) and r_edge.c (R_LeadingEdge: the first pass
// draws as if translucent faces were not there).
import HexenAssets
import HexenClient
import HexenSoftwareRenderer
import simd

/// A brush entity that survived culling: which model it draws and where.
struct BrushEntity {
    let brush: GPUBrush
    let faces: Range<Int>
    let pose: EntityPose
    let modelToWorld: simd_float4x4
    /// The model's own node tree, for dynamic lights; nil for a separate `.bsp` model.
    let lightRoot: BSPChild?
    let kind: ObjectID.Kind
}

extension FrameBuilder {
    /// The world, then each brush entity on the draw list, with dynamic lights marked on the world's faces.
    mutating func addBrushes() throws(MetalRendererError) {
        let worldMap = level.world.map
        let entities = settings.drawsEntities ? entityList.compactMap(brushEntity(of:)) : []
        var marks = DynamicLightMarks(faceCount: worldMap.faces.count)
        let lights = Array(frame.lights)
        marks.mark(lights, from: .node(0), in: worldMap)
        for entity in entities {
            if let root = entity.lightRoot { marks.mark(lights, from: root, in: worldMap) }
        }
        let worldFaces = FaceVisibility.worldFaces(of: worldMap, visible: frame.potentiallyVisibleSet, view: view)
        try addBrushDraw(
            level.world, faces: worldFaces, range: worldMap.world.faceRange, modelToWorld: matrix_identity_float4x4,
            pose: EntityPose(id: 0), kind: .worldFace, marks: marks)
        for entity in entities {
            let eye = ClipSpace.modelPoint(ofWorld: frame.camera.origin, modelToWorld: entity.modelToWorld)
            let faces = FaceVisibility.entityFaces(entity.faces, of: entity.brush.map, eye: eye)
            try addBrushDraw(
                entity.brush, faces: faces, range: entity.faces, modelToWorld: entity.modelToWorld,
                pose: entity.pose, kind: entity.kind, marks: entity.kind == .worldFace ? marks : nil)
        }
    }

    /// The model a draw-list entry draws, if it is a brush model the frustum and the PVS let through.
    private func brushEntity(of pose: EntityPose) -> BrushEntity? {
        let models = frame.world.models
        guard models.indices.contains(pose.model), let model = models[pose.model],
            let index = level.brushForModel[pose.model]
        else { return nil }
        let brush = level.brushes[index]
        let faces: Range<Int>
        let bounds: BSPBounds
        var lightRoot: BSPChild?
        switch model {
        case .worldBrush(let submodel):
            let info = brush.map.submodels[submodel]
            (faces, bounds) = (info.faceRange, info.cullingBounds)
            if info.faceRange.lowerBound != 0 { lightRoot = info.pointHullRoot }
        case .brush(let map):
            (faces, bounds) = (map.world.faceRange, map.world.cullingBounds)
        case .alias, .sprite:
            return nil
        }
        guard isVisible(pose: pose, bounds: bounds) else { return nil }
        return BrushEntity(
            brush: brush, faces: faces, pose: pose,
            modelToWorld: ClipSpace.brushModelToWorld(origin: pose.origin, angles: pose.angles),
            lightRoot: lightRoot, kind: index == 0 ? .worldFace : .modelFace)
    }

    // R_BmodelCheckBBox (a sphere when rotated, the box otherwise), then a visible leaf the box reaches.
    private func isVisible(pose: EntityPose, bounds: BSPBounds) -> Bool {
        let placed = BSPBounds(minimum: pose.origin + bounds.minimum, maximum: pose.origin + bounds.maximum)
        if pose.angles != .zero {
            let radius = BrushSurfaces.radius(of: bounds)
            for index in 0..<4 {
                let plane = view.orientation.clipPlanes[index]
                if dot(pose.origin, plane.normal) - plane.distance <= -radius { return false }
            }
        } else if !view.mayShow(placed) {
            return false
        }
        return level.world.map.leaves(touching: placed).contains(where: frame.potentiallyVisibleSet.contains(leaf:))
    }

    /// Uploads one brush draw: the faces' triangles, split into opaque and translucent, a `FaceFrame` for every
    /// face of the model, and the transform and lighting the entity gives them.
    private mutating func addBrushDraw(
        _ brush: GPUBrush, faces: [Int], range: Range<Int>, modelToWorld: simd_float4x4, pose: EntityPose,
        kind: ObjectID.Kind, marks: DynamicLightMarks?
    ) throws(MetalRendererError) {
        guard !faces.isEmpty else { return }
        let geometry = brush.geometry
        var opaque: [UInt32] = []
        var translucent: [UInt32] = []
        var states = [FaceFrame](
            repeating: FaceFrame(texture: 0, mipLevel: 0, lightBits: 0), count: range.count)
        for face in faces {
            let surface = geometry.surfaces.surfaces[face]
            let flags = surface.flags.resolved(for: pose, translucentWater: settings.translucentWater)
            let triangles = geometry.indices[geometry.faceIndexRanges[face]]
            if flags.contains(.translucent) {
                translucent.append(contentsOf: triangles)
            } else {
                opaque.append(contentsOf: triangles)
            }
            let isLit = geometry.faces[face].lighting.z == FaceKind.lit.rawValue
            let mip =
                isLit
                ? FaceVisibility.mipLevel(
                    of: face, in: brush.map, surfaces: geometry.surfaces, modelToWorld: modelToWorld, view: view) : 0
            let texture = geometry.surfaces.animatedTexture(
                surface.textureIndex, time: frame.hud.time, entityFrame: pose.frame)
            states[face - range.lowerBound] = FaceFrame(
                texture: UInt32(texture), mipLevel: UInt32(mip), lightBits: marks?.bits[face] ?? 0)
        }
        guard !opaque.isEmpty || !translucent.isEmpty else { return }
        let frameOffset = try arena.append(states)
        let drawOffset = try arena.append(
            drawUniforms(modelToWorld: modelToWorld, pose: pose, kind: kind, range: range))
        for (indices, isTranslucent) in [(opaque, false), (translucent, true)] where !indices.isEmpty {
            let draw = BrushDraw(
                brush: brush, indexOffset: try arena.append(indices), indexCount: indices.count,
                frameOffset: frameOffset, drawOffset: drawOffset)
            if isTranslucent {
                plan.translucentBrushDraws.append(draw)
            } else {
                plan.brushDraws.append(draw)
            }
        }
    }

    // The transform, the object kind, and an entity's fixed light (`SurfaceLighting`).
    private func drawUniforms(modelToWorld: simd_float4x4, pose: EntityPose, kind: ObjectID.Kind, range: Range<Int>)
        -> DrawUniforms
    {
        var options: BrushDrawOptions = settings.translucentWater ? [] : .opaqueTurbulence
        let fixedShade = SurfaceLighting(pose).fixedShade
        if fixedShade != nil { options.insert(.fixedLight) }
        return DrawUniforms(
            modelToClip: worldToClip * modelToWorld,
            identity: SIMD4(
                ObjectID(kind, 0).rawValue, UInt32(range.lowerBound), options.rawValue,
                UInt32(bitPattern: fixedShade ?? 0)))
    }
}
