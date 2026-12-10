// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import HexenFoundation

/// Any file of the game's data, decoded by what its path says it is.
public enum DecodedAsset: Sendable {
    case map(BSPMap)
    case aliasModel(AliasModel)
    case spriteModel(SpriteModel)
    case sound(SoundEffect)
    case music(MusicSequence)
    case picture(IndexedImage)
    case wad(WADArchive)
    case palette(Palette)
    case colormap(Colormap)
    case tintTable(TintTable)
    case classColors(ClassColorTranslation)
    case consoleFont(ConsoleFont)
    case bigFontKerning(BigFontKerning)
    case inversePalette(InversePalette)
    case registeredCheck
    case stringTable(StringTable)
    case objectives(ObjectiveList)
    case puzzleNames(PuzzleNames)
    case programMapList(ProgramMapList)
    /// A file with no decoder of its own, such as `default.cfg` or a demo.
    case uninterpreted(Data)
}

extension GameAssets {
    /// The `.lmp` files that are tables, not pictures, and the type that reads each.
    static let lumpTables: [String: @Sendable (Data, String) throws -> DecodedAsset] = [
        "gfx/palette.lmp": { .palette(try Palette(data: $0, file: $1)) },
        "gfx/colormap.lmp": { .colormap(try Colormap(data: $0, file: $1)) },
        TintTable.particlePath: { .tintTable(try TintTable(data: $0, file: $1)) },
        TintTable.surfacePath: { .tintTable(try TintTable(data: $0, file: $1)) },
        ClassColorTranslation.path: { .classColors(try ClassColorTranslation(data: $0, file: $1)) },
        ConsoleFont.path: { .consoleFont(try ConsoleFont(data: $0, file: $1)) },
        BigFontKerning.path: { .bigFontKerning(try BigFontKerning(data: $0, file: $1)) },
        InversePalette.path: { .inversePalette(try InversePalette(data: $0, file: $1)) },
        RegisteredCheck.path: { data, _ in
            _ = try RegisteredCheck.isRegistered(popData: data)
            return .registeredCheck
        },
    ]

    /// Decodes the file at `path` with the decoder its name and extension call for.
    public func decodeAsset(at path: String) throws -> DecodedAsset {
        let file = try files.file(path)
        let data = file.contents
        let name = path.lowercased()
        if let table = Self.lumpTables[name] { return try table(data, path) }
        switch (name as NSString).pathExtension {
        case "bsp": return .map(try BSPMap(data: data, file: path, source: file.source))
        case "mdl": return .aliasModel(try AliasModel(data: data, file: path))
        case "spr": return .spriteModel(try SpriteModel(data: data, file: path))
        case "wav": return .sound(try SoundEffect(data: data, file: path))
        case "mid": return .music(try MusicSequence(data: data, file: path))
        case "lmp": return .picture(try IndexedImage(data: data, file: path))
        case "wad": return .wad(try WADArchive(data: data, file: path))
        default: return try decodeText(data, named: name, path: path)
        }
    }

    private func decodeText(_ data: Data, named name: String, path: String) throws -> DecodedAsset {
        switch name {
        case StringTable.path: .stringTable(try StringTable(data: data, file: path))
        case ObjectiveList.path: .objectives(try ObjectiveList(data: data, file: path))
        case PuzzleNames.path: .puzzleNames(PuzzleNames(data: data))
        case ProgramMapList.path: .programMapList(ProgramMapList(data: data))
        default: .uninterpreted(data)
        }
    }
}
