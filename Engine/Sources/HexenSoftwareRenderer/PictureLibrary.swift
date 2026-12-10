// SPDX-License-Identifier: GPL-2.0-or-later
// Picture loading follows Raven's HeXen II DRAW.C (Draw_Init, Draw_PicFromWad, Draw_CachePic and the version
// number Draw_ConsoleBackground stamps into the console background) and WAD.C.
import HexenAssets
import HexenFoundation

/// The 2D layer's images: every picture in `gfx.wad`, the character sheet, and `.lmp` files.
public struct PictureLibrary: Sendable {
    /// The character sheet's width in pixels: 32 glyphs of 8 by 8 to a row (`ConsoleFont`).
    static let characterSheetSize = ConsoleFont.sheetWidth
    /// The number Draw_ConsoleBackground writes at the bottom right of the console: `HEXEN2_VERSION`, 1.12 in
    /// both programs, printed `%4.2f`.
    static let versionText = "1.12"

    /// `gfx/menu/conchars.lmp`: 512 glyphs; index 0 is transparent.
    public let characters: [UInt8]
    /// `tinyfont` in `gfx.wad`: 64 glyphs of the small capitals, raw 128 by 32 pixels.
    public let smallCharacters: [UInt8]
    /// `gfx/menu/skull0.lmp` to `skull17.lmp`: the skull Draw_BeginDisc spins while a level loads.
    public let loadingDisc: [IndexedImage]
    /// The text tables the status bar, plaques and intermissions show.
    public let texts: ScreenTexts
    let wadPictures: [String: IndexedImage]
    private var files: [String: IndexedImage] = [:]
    private let assets: GameAssets

    public init(assets: GameAssets) throws {
        let wad = try assets.wad()
        var pictures: [String: IndexedImage] = [:]
        for lump in wad.lumps where lump.kind == .picture {
            pictures[lump.name] = try wad.picture(named: lump.name)
        }
        wadPictures = pictures
        // Draw_Init: HeXen II reads the font from a file, not from gfx.wad.
        characters = try assets.consoleFont().sheet.pixels
        smallCharacters = wad.lump(named: MenuPictures.smallFontLump).map { Array($0.contents) } ?? []
        loadingDisc = (0..<MenuPictures.loadingDiscFrameCount).compactMap { frame in
            MenuPictures.loadingDiscFrame(frame).flatMap { try? assets.picture(at: $0) }
        }
        self.assets = assets
        texts = ScreenTexts(assets: assets)
        for path in Self.screenPictures { files[path] = try? assets.picture(at: path) }
        if let background = files[Self.consoleBackground] {
            files[Self.consoleBackground] = stampVersion(on: background)
        }
    }

    /// The `.lmp` pictures the screen and status bar draw, loaded up front so drawing never touches the disk.
    static let consoleBackground = "gfx/menu/conback.lmp"
    static let screenPictures = [
        consoleBackground, MenuPictures.backgroundTile, "gfx/menu/paused.lmp", "gfx/menu/loading.lmp",
    ]

    /// Draw_PicFromWad: a picture from `gfx.wad`, by case-insensitive name.
    public func wadPicture(_ name: String) -> IndexedImage? { wadPictures[name.lowercased()] }

    /// Draw_CachePic: a `.lmp` picture from the game files, loaded once.
    public mutating func picture(at path: String) -> IndexedImage? {
        if let cached = files[path] { return cached }
        guard let loaded = try? assets.picture(at: path) else { return nil }
        files[path] = loaded
        return loaded
    }

    /// Draw_Character: where a character's top-left pixel is in the sheet, after its low nine bits are kept.
    static func characterOrigin(_ character: Int) -> Int {
        let glyph = character & (ConsoleFont.characterCount - 1)
        return (glyph >> 5) * characterSheetSize * ConsoleFont.characterSize + (glyph & 31) * ConsoleFont.characterSize
    }

    /// A preloaded `.lmp` picture.
    public func loadedPicture(at path: String) -> IndexedImage? { files[path] }

    // Draw_CharToConback: the version in glyphs offset by 0x60, 43 pixels from the right on row 186.
    private func stampVersion(on background: IndexedImage) -> IndexedImage {
        var pixels = background.pixels
        let origin = background.width * 186 + background.width - 43
        for (position, scalar) in Self.versionText.unicodeScalars.enumerated() {
            let source = Self.characterOrigin(Int(scalar.value & 0xFF))
            for row in 0..<8 {
                for column in 0..<8 {
                    let texel = characters[source + row * Self.characterSheetSize + column]
                    let target = origin + position * 8 + row * background.width + column
                    if texel != 0 && pixels.indices.contains(target) { pixels[target] = 0x60 &+ texel }
                }
            }
        }
        return IndexedImage(width: background.width, height: background.height, pixels: pixels)
    }
}
