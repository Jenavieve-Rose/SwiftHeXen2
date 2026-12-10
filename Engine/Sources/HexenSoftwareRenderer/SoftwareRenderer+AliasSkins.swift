// SPDX-License-Identifier: GPL-2.0-or-later
// Skins and colormaps follow Raven's HeXen II r_alias.c (R_AliasSetupSkin: EF_MIP_MAP and the gfx/skin%d.lmp
// stone skins; R_AliasDrawModel: `colorshade` through transTable into `globalcolormap`), cl_parse.c
// (CL_NewTranslation, the entity's `sourcecolormap`) and view.c (V_CalcRefdef, the weapon's colormap).
import HexenAssets
import HexenClient
import HexenFoundation

/// A player's colormap: their class and their shirt and pants colours.
struct PlayerColormapKey: Hashable {
    let playerClass: PlayerClass
    let colors: Int
}

/// A tinted colormap: the tint row of `transTable` and the colormap it tints, `nil` for the game's own.
struct TintedColormapKey: Hashable {
    let shade: Int
    let source: PlayerColormapKey?
}

extension SoftwareRenderer {
    /// Skin numbers from this one up name a picture, `gfx/skin<number>.lmp`, instead of a model skin.
    static let firstPictureSkin = 100

    /// R_AliasSetupSkin: the entity's skin, or the next one when the model has a far skin and the last bounding
    /// box check found it far away, or a picture skin such as stone.
    func setAliasSkin(_ model: AliasModel, pose entity: EntityPose, into setup: inout AliasDrawSetup) {
        var number = entity.skin >= Self.firstPictureSkin ? 0 : entity.skin
        if !model.skins.indices.contains(number) { number = 0 }
        let isFar = aliasState.usesFarSkin[entity.model] ?? model.flags.contains(.usesFarMipMap)
        if model.flags.contains(.hasFarMipMap) && isFar && number + 1 < model.skins.count { number += 1 }
        if entity.skin >= Self.firstPictureSkin,
            let picture = screenOverlay.pictures.picture(at: "gfx/skin\(entity.skin).lmp")
        {
            setup.skin = picture.pixels
            setup.skinWidth = Int32(picture.width)
        } else {
            setup.skin = model.skins[number].element(clientTime: time, syncBase: entity.syncBase)
            setup.skinWidth = Int32(model.skinWidth)
        }
        setup.seamAdjust = (setup.skinWidth >> 1) << 16
    }

    /// The colormap an entity's skin is shaded through: a player's class colours or the game's own, tinted
    /// through `transTable` when the entity has a `colorshade`. The weapon has no player colours.
    func aliasColormap(forEntity entity: EntityPose, isViewModel: Bool) -> [UInt8] {
        let player = isViewModel ? nil : playerColormapKey(entity)
        guard entity.colorShade != 0 else { return player.map(playerColormap) ?? colormap }
        let key = TintedColormapKey(shade: entity.colorShade & 0xFF, source: player)
        if let cached = aliasState.tintedColormaps[key] { return cached }
        let source = player.map(playerColormap) ?? colormap
        let row = key.shade * Palette.colorCount
        let tints = aliasState.tints.models
        let tinted = source.map { tints[row + Int($0)] }
        aliasState.tintedColormaps[key] = tinted
        return tinted
    }

    // Entities 1 to maxclients draw through their slot's translation once the player has a class.
    private func playerColormapKey(_ entity: EntityPose) -> PlayerColormapKey? {
        guard let slot = entity.playerSlot, scores.indices.contains(slot),
            let playerClass = PlayerClass(rawValue: scores[slot].playerClass), aliasState.classColors != nil
        else { return nil }
        return PlayerColormapKey(playerClass: playerClass, colors: scores[slot].colors)
    }

    // CL_NewTranslation: each light row reads the game's colormap at the class's remapped index.
    private func playerColormap(_ key: PlayerColormapKey) -> [UInt8] {
        if let cached = aliasState.playerColormaps[key] { return cached }
        guard let classColors = aliasState.classColors else { return colormap }
        let remapping = classColors.remapping(
            for: key.playerClass, top: (key.colors & 0xF0) >> 4, bottom: key.colors & 15)
        var table = colormap
        for row in stride(from: 0, to: Colormap.lightLevelCount * Palette.colorCount, by: Palette.colorCount) {
            for index in 0..<Palette.colorCount { table[row + index] = colormap[row + Int(remapping[index])] }
        }
        aliasState.playerColormaps[key] = table
        return table
    }
}
