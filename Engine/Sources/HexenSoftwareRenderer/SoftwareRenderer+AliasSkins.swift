// SPDX-License-Identifier: GPL-2.0-or-later
// Skins and colormaps follow Raven's HeXen II r_alias.c (R_AliasSetupSkin: EF_MIP_MAP and the gfx/skin%d.lmp
// stone skins; R_AliasDrawModel: `colorshade` through transTable into `globalcolormap`), cl_parse.c
// (CL_NewTranslation, the entity's `sourcecolormap`) and view.c (V_CalcRefdef, the weapon's colormap).
import HexenAssets
import HexenClient
import HexenFoundation

/// A player's colormap: their class and their shirt and pants colours.
package struct PlayerColormapKey: Hashable, Sendable {
    let playerClass: PlayerClass
    let colors: Int
}

/// A tinted colormap: the tint row of `transTable` and the colormap it tints, `nil` for the game's own.
package struct TintedColormapKey: Hashable, Sendable {
    let shade: Int
    let source: PlayerColormapKey?
}

/// Which colormap an alias model is shaded through.
package enum AliasColormapKey: Hashable, Sendable {
    /// `gfx/colormap.lmp` itself.
    case game
    case player(PlayerColormapKey)
    case tinted(TintedColormapKey)
}

/// The colormaps alias models are shaded through, built once per player class and colours and per tint, and
/// kept for the renderer's life. Both renderers choose and build them here.
package struct AliasColormaps: Sendable {
    package let game: [UInt8]
    /// `transTable`, whose rows tint a colormap for `colorshade`.
    let tints: [UInt8]
    /// `gfx/player.lmp`, when the game has it.
    let classColors: ClassColorTranslation?
    private var playerTables: [PlayerColormapKey: [UInt8]] = [:]
    private var tintedTables: [TintedColormapKey: [UInt8]] = [:]

    package init(game: [UInt8], tints: [UInt8], classColors: ClassColorTranslation?) {
        self.game = game
        self.tints = tints
        self.classColors = classColors
    }

    /// The colormap an entity's skin is shaded through: a player's class colours or the game's own, tinted
    /// through `transTable` when the entity has a `colorshade`. The weapon has no player colours.
    package mutating func colormap(for entity: EntityPose, isViewModel: Bool, scores: [PlayerScore])
        -> (key: AliasColormapKey, table: [UInt8])
    {
        let player = isViewModel ? nil : playerKey(entity, scores: scores)
        guard entity.colorShade != 0 else {
            guard let player else { return (.game, game) }
            return (.player(player), playerTable(player))
        }
        let key = TintedColormapKey(shade: entity.colorShade & 0xFF, source: player)
        if let cached = tintedTables[key] { return (.tinted(key), cached) }
        let source = player.map { playerTable($0) } ?? game
        let row = key.shade * Palette.colorCount
        let tinted = source.map { tints[row + Int($0)] }
        tintedTables[key] = tinted
        return (.tinted(key), tinted)
    }

    // Entities 1 to maxclients draw through their slot's translation once the player has a class.
    private func playerKey(_ entity: EntityPose, scores: [PlayerScore]) -> PlayerColormapKey? {
        guard let slot = entity.playerSlot, scores.indices.contains(slot),
            let playerClass = PlayerClass(rawValue: scores[slot].playerClass), classColors != nil
        else { return nil }
        return PlayerColormapKey(playerClass: playerClass, colors: scores[slot].colors)
    }

    // CL_NewTranslation: each light row reads the game's colormap at the class's remapped index.
    private mutating func playerTable(_ key: PlayerColormapKey) -> [UInt8] {
        if let cached = playerTables[key] { return cached }
        guard let classColors else { return game }
        let remapping = classColors.remapping(
            for: key.playerClass, top: (key.colors & 0xF0) >> 4, bottom: key.colors & 15)
        var table = game
        for row in stride(from: 0, to: Colormap.lightLevelCount * Palette.colorCount, by: Palette.colorCount) {
            for index in 0..<Palette.colorCount { table[row + index] = game[row + Int(remapping[index])] }
        }
        playerTables[key] = table
        return table
    }
}

extension SoftwareRenderer {
    /// Skin numbers from this one up name a picture, `gfx/skin<number>.lmp`, instead of a model skin.
    package static let firstPictureSkin = 100

    /// R_AliasSetupSkin's choice of model skin: the entity's, or the next one when the model has a far skin
    /// and the last bounding box check found it far away. A picture skin looks up skin 0.
    package static func aliasSkinNumber(_ model: AliasModel, pose entity: EntityPose, usesFarSkin: Bool?) -> Int {
        var number = entity.skin >= firstPictureSkin ? 0 : entity.skin
        if !model.skins.indices.contains(number) { number = 0 }
        let isFar = usesFarSkin ?? model.flags.contains(.usesFarMipMap)
        if model.flags.contains(.hasFarMipMap) && isFar && number + 1 < model.skins.count { number += 1 }
        return number
    }

    /// R_PrepareAlias lights a model from halfway up its box, not from its origin.
    package static func aliasLightPoint(_ model: AliasModel, pose entity: EntityPose) -> SIMD3<Float> {
        var point = entity.origin
        point.z += (model.bounds.minimum.z + model.bounds.maximum.z) / 2
        return point
    }

    /// R_AliasSetupSkin: the chosen model skin, or a picture skin such as stone.
    func setAliasSkin(_ model: AliasModel, pose entity: EntityPose, into setup: inout AliasDrawSetup) {
        let number = Self.aliasSkinNumber(model, pose: entity, usesFarSkin: aliasState.usesFarSkin[entity.model])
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

    /// The colormap an entity's skin is shaded through.
    func aliasColormap(forEntity entity: EntityPose, isViewModel: Bool) -> [UInt8] {
        aliasState.colormaps.colormap(for: entity, isViewModel: isViewModel, scores: scores).table
    }
}
