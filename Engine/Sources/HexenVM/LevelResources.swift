// SPDX-License-Identifier: GPL-2.0-or-later
// Model bounds follow Raven's MODEL.C (Mod_LoadAliasModel, Mod_LoadAliasModelNew, Mod_LoadSpriteModel,
// Mod_LoadBrushModel), which `setmodel` copies into `mins` and `maxs`.
import Foundation
import HexenAssets

/// Loads what precaching needs from the game data: each model's bounds.
public protocol LevelResourceProvider: Sendable {
    /// The bounds Raven's model loader gives the model at `path`. Throws when it is missing
    /// or malformed, which in C ends the level (`Mod_ForName` with `crash` set).
    func modelBounds(at path: String) throws -> BSPBounds
    /// The lines of `strings.txt`, which `getstring` and `plaque_draw` read by number. C loads them once
    /// at start-up (`PR_LoadStrings`, called from CONSOLE.C's `Con_Init`) and stops if the file is missing.
    func localizedStrings() throws -> [String]
}

extension LevelResourceProvider {
    /// A provider without text: messages cannot be looked up, as in a level spawned for its entities alone.
    public func localizedStrings() throws -> [String] { [] }
}

extension GameAssets: LevelResourceProvider {
    public func localizedStrings() throws -> [String] { try stringTable().lines }

    /// Alias models, in either format, span every vertex of every pose (WinQuake used ±16 whatever
    /// the shape); sprites span their largest frame; brush models span their world submodel, grown
    /// by one unit.
    public func modelBounds(at path: String) throws -> BSPBounds {
        let file = try files.file(path)
        switch file.contents.prefix(4) {
        case Data("IDPO".utf8), Data("RAPO".utf8):
            return try AliasModel(data: file.contents, file: path).bounds
        case Data("IDSP".utf8):
            let sprite = try SpriteModel(data: file.contents, file: path)
            // C negates and halves the integer sizes before converting, truncating toward zero, so a
            // sprite with no size spans +0, never -0.
            let (width, height) = (sprite.maximumWidth, sprite.maximumHeight)
            return BSPBounds(
                minimum: SIMD3(Float(-width / 2), Float(-width / 2), Float(-height / 2)),
                maximum: SIMD3(Float(width / 2), Float(width / 2), Float(height / 2)))
        default:
            return try BSPMap(data: file.contents, file: file.path, source: file.source).world.cullingBounds
        }
    }
}
