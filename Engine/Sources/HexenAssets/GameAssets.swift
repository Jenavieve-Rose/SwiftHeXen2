// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import HexenFoundation

/// Decodes game data by path. Each call returns an independent value; nothing is cached here.
public struct GameAssets: Sendable {
    public let files: GameFileSystem
    public let palette: Palette
    public let colormap: Colormap

    public init(directory: URL) throws {
        try self.init(files: GameFileSystem(directory: directory))
    }

    public init(files: GameFileSystem) throws {
        self.files = files
        palette = try Palette(data: files.file("gfx/palette.lmp").contents)
        colormap = try Colormap(data: files.file("gfx/colormap.lmp").contents)
    }

    /// Loads `maps/<name>.bsp`.
    public func map(named name: String) throws -> BSPMap {
        let file = try files.file("maps/\(name).bsp")
        return try BSPMap(data: file.contents, file: file.path, source: file.source)
    }

    public func aliasModel(at path: String) throws -> AliasModel {
        try AliasModel(data: files.file(path).contents, file: path)
    }

    public func spriteModel(at path: String) throws -> SpriteModel {
        try SpriteModel(data: files.file(path).contents, file: path)
    }

    public func sound(at path: String) throws -> SoundEffect {
        try SoundEffect(data: files.file(path).contents, file: path)
    }

    public func music(at path: String) throws -> MusicSequence {
        try MusicSequence(data: files.file(path).contents, file: path)
    }

    public func wad(at path: String = "gfx.wad") throws -> WADArchive {
        try WADArchive(data: files.file(path).contents, file: path)
    }

    public func picture(at path: String) throws -> IndexedImage {
        try IndexedImage(data: files.file(path).contents, file: path)
    }

    // MARK: Tables

    /// `gfx/tinttab.lmp` (particles and models) or `gfx/tinttab2.lmp` (surfaces and sprites).
    public func tintTable(at path: String) throws -> TintTable {
        try TintTable(data: files.file(path).contents, file: path)
    }

    public func classColorTranslation() throws -> ClassColorTranslation {
        try ClassColorTranslation(data: files.file(ClassColorTranslation.path).contents)
    }

    public func consoleFont() throws -> ConsoleFont {
        try ConsoleFont(data: files.file(ConsoleFont.path).contents)
    }

    public func bigFontKerning() throws -> BigFontKerning {
        try BigFontKerning(data: files.file(BigFontKerning.path).contents)
    }

    public func inversePalette() throws -> InversePalette {
        try InversePalette(data: files.file(InversePalette.path).contents)
    }

    // MARK: Text

    public func stringTable() throws -> StringTable {
        try StringTable(data: files.file(StringTable.path).contents)
    }

    public func objectiveList() throws -> ObjectiveList {
        try ObjectiveList(data: files.file(ObjectiveList.path).contents)
    }

    public func puzzleNames() throws -> PuzzleNames {
        PuzzleNames(data: try files.file(PuzzleNames.path).contents)
    }

    /// The map list, or an empty one when the game has none (the mission pack ships without it).
    public func programMapList() throws -> ProgramMapList {
        ProgramMapList(
            data: files.contains(ProgramMapList.path) ? try files.file(ProgramMapList.path).contents : Data())
    }
}
