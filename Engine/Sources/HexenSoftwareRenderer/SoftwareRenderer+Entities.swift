// SPDX-License-Identifier: GPL-2.0-or-later
// Entity drawing follows Raven's HeXen II r_main.c (R_DrawEntitiesOnList, R_PrepareAlias, R_DrawViewModel).
import HexenAssets
import HexenClient
import HexenFoundation

extension SoftwareRenderer {
    /// R_DrawEntitiesOnList: opaque alias models and sprites first, then, in a second pass, the translucent,
    /// transparent and holey ones, so they blend over everything solid.
    func drawEntities() {
        guard settings.drawsEntities else { return }
        for isSecondPass in [false, true] {
            for index in entities.indices.dropFirst() {
                let entity = entities[index]
                guard models.indices.contains(entity.model), let model = models[entity.model] else { continue }
                switch model {
                case .sprite(let sprite):
                    // Sprite model flags are not read here: only the entity's translucency defers a sprite.
                    if entity.drawFlags.isTranslucent == isSecondPass { drawSprite(sprite, pose: entity) }
                case .alias(let alias):
                    let mode = AliasDrawMode(modelFlags: alias.flags, drawFlags: entity.drawFlags)
                    if mode.drawsInSecondPass == isSecondPass { prepareAlias(alias, pose: entity) }
                case .worldBrush, .brush:
                    continue
                }
            }
        }
        drawRecordedRows()
    }

    /// Draws the model rows and points recorded since the last call, each band of rows on its own core, in
    /// the order they were made. Called before anything else draws over the models.
    func drawRecordedRows() {
        guard !bandDraws.isEmpty else { return }
        do {
            let draws = bandDraws
            framebuffer.withBands(draws.bands) { index, band in draws.draw(band: index, into: band) }
        }
        bandDraws.removeAll()
    }

    /// R_PrepareAlias: the bounding-box test, then the light halfway up the model's box.
    private func prepareAlias(_ model: AliasModel, pose entity: EntityPose) {
        guard let acceptance = aliasAcceptance(model, pose: entity) else { return }
        var lightOrigin = entity.origin
        lightOrigin.z += (model.bounds.minimum.z + model.bounds.maximum.z) / 2
        let lighting = Self.modelLighting(
            lightLevel: lightLevel(at: lightOrigin), origin: entity.origin, lights: lights, time: time,
            isViewModel: false)
        drawAliasModel(model, pose: entity, lighting: lighting, acceptance: acceptance, isViewModel: false)
    }

    /// R_DrawViewModel: the weapon, lit at least a little, always through the clipping path.
    func drawViewModel(_ weapon: EntityPose, fieldOfView: Float) {
        guard settings.drawsViewModel, fieldOfView <= 90 else { return }
        guard models.indices.contains(weapon.model), case .alias(let alias) = models[weapon.model] else { return }
        let lighting = Self.modelLighting(
            lightLevel: lightLevel(at: weapon.origin), origin: weapon.origin, lights: lights, time: time,
            isViewModel: true)
        drawAliasModel(alias, pose: weapon, lighting: lighting, acceptance: [], isViewModel: true)
        drawRecordedRows()
    }

    /// The lighting R_PrepareAlias and R_DrawViewModel give a model: the light below it, at least 24 for the
    /// weapon, plus every live dynamic light within reach (a negative radius darkens), capped so models do not
    /// overbrighten.
    package static func modelLighting(
        lightLevel: Int, origin: SIMD3<Float>, lights: [DynamicLight], time: Double, isViewModel: Bool
    ) -> AliasLighting {
        let level = Int32(lightLevel)
        var lighting = AliasLighting(ambient: isViewModel ? max(level, 24) : level, shade: 0)
        lighting.shade = lighting.ambient
        for light in lights where Double(light.dieTime) >= time && light.radius != 0 {
            let distance = CMath.length(origin - light.origin)
            let add = light.radius > 0 ? light.radius - distance : distance + light.radius
            let reaches = light.radius > 0 ? add > 0 : add < 0
            if reaches { lighting.ambient = Int32(saturating: Float(lighting.ambient) + add) }
        }
        return clampedModelLight(lighting)
    }

    // Lighting is capped so models do not overbrighten.
    private static func clampedModelLight(_ lighting: AliasLighting) -> AliasLighting {
        var result = lighting
        if result.ambient > 128 { result.ambient = 128 }
        if result.ambient < 0 { result.ambient = 0 }
        if result.ambient + result.shade > 192 { result.shade = 192 - result.ambient }
        return result
    }
}
