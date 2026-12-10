// SPDX-License-Identifier: GPL-2.0-or-later
// Models follow Raven's HeXen II r_main.c (R_DrawEntitiesOnList's two passes, R_PrepareAlias, R_DrawViewModel),
// r_alias.c (R_AliasSetUpTransform: scale, EF_FACE_VIEW, EF_ROTATE; R_AliasCheckBBox's far skin; R_AliasSetupSkin;
// R_AliasDrawModel's lighting and draw mode; R_AliasPreparePoints: each triangle's own texture coordinates and
// the seam fix on back-facing triangles) and r_sprite.c (R_DrawSprite, R_SetupAndDrawSprite). The rules both
// renderers share live in HexenSoftwareRenderer.
import HexenAssets
import HexenClient
import HexenFoundation
import HexenSoftwareRenderer
import Metal
import simd

extension FrameBuilder {
    /// R_DrawEntitiesOnList: opaque alias models and sprites in the first pass, everything else in the second.
    mutating func addEntities() throws(MetalRendererError) {
        let models = frame.world.models
        for pose in entityList {
            guard models.indices.contains(pose.model), let model = models[pose.model] else { continue }
            let draw: ModelDraw?
            switch model {
            case .alias(let alias): draw = try aliasDraw(alias, pose: pose, isWeapon: false)
            case .sprite(let sprite): draw = try spriteDraw(sprite, pose: pose)
            case .worldBrush, .brush: draw = nil
            }
            guard let draw else { continue }
            if draw.rule == .opaque {
                plan.opaqueModelDraws.append(draw)
            } else {
                plan.blendedModelDraws.append(draw)
            }
        }
    }

    /// R_DrawViewModel: the weapon, unless hidden or the field of view is wider than 90 degrees.
    mutating func addViewWeapon() throws(MetalRendererError) {
        guard frame.drawsViewWeapon, let weapon = frame.viewWeapon, frame.camera.fieldOfView.x <= 90 else { return }
        let models = frame.world.models
        guard models.indices.contains(weapon.model), case .alias(let alias) = models[weapon.model] else { return }
        plan.weaponDraw = try aliasDraw(alias, pose: weapon, isWeapon: true)
    }

    private func aliasDraw(_ model: AliasModel, pose: EntityPose, isWeapon: Bool) throws(MetalRendererError)
        -> ModelDraw
    {
        let time = frame.hud.time
        let axes = SoftwareRenderer.aliasAxes(model, pose: pose, viewOrigin: frame.camera.origin, time: time)
        let placement = SoftwareRenderer.aliasPlacement(model, pose: pose, axes: axes, time: time)
        if !isWeapon { tables.usesFarSkin[pose.model] = usesFarSkin(model, pose: pose, placement: placement) }
        let shading = SoftwareRenderer.aliasShading(
            model, pose: pose, lighting: lighting(model, pose: pose, isWeapon: isWeapon), axes: axes, time: time,
            lightStyleValues: frame.lightStyleValues)
        let skin = try skin(model, pose: pose)
        let frameIndex = model.frames.indices.contains(pose.frame) ? pose.frame : 0
        let posed = model.frames[frameIndex].poses.element(clientTime: time, syncBase: pose.syncBase)
        let vertices = Self.aliasVertices(
            model, pose: posed, placement: placement, shading: shading, seamAdjust: Float(skin.width >> 1))
        let object = isWeapon ? ObjectID(.viewWeapon, 0) : ObjectID(.aliasModel, pose.id)
        let rule = ModelDrawRule(AliasDrawMode(modelFlags: model.flags, drawFlags: pose.drawFlags))
        let uniforms = ModelUniforms(
            modelToClip: worldToClip, skin: SIMD4(UInt32(skin.width), UInt32(skin.height), rule.rawValue, 0),
            identity: SIMD4(object.rawValue, 0, 0, 0))
        return ModelDraw(
            kind: isWeapon ? .weapon : .alias, rule: rule, texels: skin.texels,
            colormap: try tables.colormap(for: pose, isViewModel: isWeapon, scores: frame.hud.scores),
            vertexOffset: try arena.append(vertices), vertexCount: vertices.count,
            uniformOffset: try arena.append(uniforms))
    }

    // R_PrepareAlias lights a model from halfway up its box; R_DrawViewModel lights the weapon at its origin.
    private func lighting(_ model: AliasModel, pose: EntityPose, isWeapon: Bool) -> AliasLighting {
        let sampler = LightPointSampler(
            map: level.world.map, surfaces: level.world.geometry.surfaces, styleValues: frame.lightStyleValues,
            ambientLight: settings.ambientLight)
        let point = isWeapon ? pose.origin : SoftwareRenderer.aliasLightPoint(model, pose: pose)
        return SoftwareRenderer.modelLighting(
            lightLevel: sampler.level(at: point), origin: pose.origin, lights: frame.lights, time: frame.hud.time,
            isViewModel: isWeapon)
    }

    /// R_AliasCheckBBox's far-skin test: the nearest corner of the frame's box, in front of the near plane and
    /// truncated, is at least `r_aliasmip` (80) away, and no corner is nearer than the near plane.
    private func usesFarSkin(_ model: AliasModel, pose: EntityPose, placement: AffineRows) -> Bool {
        let frame = model.frames.indices.contains(pose.frame) ? model.frames[pose.frame] : model.frames[0]
        let low = SIMD3<Float>(frame.boundsMinimum.position)
        let high = SIMD3<Float>(frame.boundsMaximum.position)
        var nearest: Int32 = 9999
        for corner in 0..<8 {
            let point = SIMD3(
                corner & 1 != 0 ? high.x : low.x, corner & 2 != 0 ? high.y : low.y, corner & 4 != 0 ? high.z : low.z)
            let world = SoftwareRenderer.apply(placement, to: point)
            let depth = dot(world - self.frame.camera.origin, view.orientation.forward)
            if depth < SoftwareRenderer.aliasNearPlane { return false }
            nearest = min(nearest, Int32(saturating: depth))
        }
        return nearest >= SoftwareRenderer.farMipDistance
    }

    /// The skin a model draws with: a picture skin such as stone, or the model's chosen skin at the client time.
    private func skin(_ model: AliasModel, pose: EntityPose) throws(MetalRendererError)
        -> (texels: any MTLBuffer, width: Int, height: Int)
    {
        if pose.skin >= SoftwareRenderer.firstPictureSkin, let picture = tables.pictureSkin(pose.skin) {
            let texels = try level.picture(
                PictureKey(model: pose.model, group: pose.skin, element: 0), pixels: picture.pixels)
            return (texels, picture.width, picture.height)
        }
        let number = SoftwareRenderer.aliasSkinNumber(
            model, pose: pose, usesFarSkin: tables.usesFarSkin[pose.model])
        let skins = model.skins[number]
        let time = frame.hud.time
        let element = skins.elementIndex(clientTime: time, syncBase: pose.syncBase)
        let texels = try level.picture(
            PictureKey(model: pose.model, group: number, element: element),
            pixels: skins.element(clientTime: time, syncBase: pose.syncBase))
        return (texels, model.skinWidth, model.skinHeight)
    }

    /// The triangles in world space, wound for Metal's front faces. Each triangle reads its own texture
    /// coordinates; back-facing ones read the back half of the skin on seam vertices.
    static func aliasVertices(
        _ model: AliasModel, pose: AliasModel.Pose, placement: AffineRows, shading: AliasVertexShading,
        seamAdjust: Float
    ) -> [ModelVertex] {
        let lights = pose.vertices.map { Float(shading.light(normalIndex: $0.normalIndex)) }
        let positions = pose.vertices.map { SoftwareRenderer.apply(placement, to: SIMD3<Float>($0.position)) }
        var vertices: [ModelVertex] = []
        vertices.reserveCapacity(model.triangles.count * 3)
        for triangle in model.triangles {
            let corners = triangle.vertexIndices
            let coordinates = triangle.textureCoordinateIndices
            for corner in [2, 1, 0] {
                let coordinate = model.textureCoordinates[coordinates[corner]]
                var s = Float(coordinate.s)
                if !triangle.facesFront, coordinate.isOnSeam { s += seamAdjust }
                let vertex = corners[corner]
                vertices.append(
                    ModelVertex(
                        position: SIMD4(positions[vertex], 1), skin: SIMD2(s, Float(coordinate.t)),
                        light: lights[vertex]))
            }
        }
        return vertices
    }

    /// D_DrawSprite: `DRF_TRANSLUCENT` sprites blend through `mainTransTable`; sprite models have no flags.
    private func spriteDraw(_ sprite: SpriteModel, pose: EntityPose) throws(MetalRendererError) -> ModelDraw? {
        let time = frame.hud.time
        let frameNumber = sprite.frames.indices.contains(pose.frame) ? pose.frame : 0
        let frames = sprite.frames[frameNumber]
        let image = frames.element(clientTime: time, syncBase: pose.syncBase)
        guard var axes = SoftwareRenderer.spriteAxes(sprite.orientation, entity: pose, view: view.orientation)
        else { return nil }
        axes.origin = pose.origin
        if sprite.beamLength != 0 { axes.origin += axes.forward * -sprite.beamLength }
        guard dot(axes.forward, frame.camera.origin - axes.origin) < 0 else { return nil }
        let width = Float(image.image.width)
        let height = Float(image.image.height)
        let top = axes.up * Float(image.origin.y)
        let bottom = axes.up * Float(image.origin.y - image.image.height)
        let left = axes.right * Float(image.origin.x)
        let right = axes.right * Float(image.image.width + image.origin.x)
        let corners = [
            ModelVertex(position: SIMD4(axes.origin + top + left, 1), skin: SIMD2(0, 0), light: 0),
            ModelVertex(position: SIMD4(axes.origin + top + right, 1), skin: SIMD2(width, 0), light: 0),
            ModelVertex(position: SIMD4(axes.origin + bottom + right, 1), skin: SIMD2(width, height), light: 0),
            ModelVertex(position: SIMD4(axes.origin + bottom + left, 1), skin: SIMD2(0, height), light: 0),
        ]
        let vertices = [corners[0], corners[1], corners[2], corners[0], corners[2], corners[3]]
        let element = frames.elementIndex(clientTime: time, syncBase: pose.syncBase)
        let texels = try level.picture(
            PictureKey(model: pose.model, group: frameNumber, element: element), pixels: image.image.pixels)
        let rule: ModelDrawRule = pose.drawFlags.isTranslucent ? .translucent : .opaque
        let uniforms = ModelUniforms(
            modelToClip: worldToClip,
            skin: SIMD4(UInt32(image.image.width), UInt32(image.image.height), rule.rawValue, 0),
            identity: SIMD4(ObjectID(.sprite, pose.id).rawValue, 0, 0, 0))
        return ModelDraw(
            kind: .sprite, rule: rule, texels: texels, colormap: nil, vertexOffset: try arena.append(vertices),
            vertexCount: vertices.count, uniformOffset: try arena.append(uniforms))
    }
}
