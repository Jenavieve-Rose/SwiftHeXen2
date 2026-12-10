// SPDX-License-Identifier: GPL-2.0-or-later
import HexenAssets
import Testing

@Suite("A2.3 Asset values")
struct SendableAssetTests {
    private static func requireSendable(_ types: (any Sendable.Type)...) -> Int { types.count }

    /// Compiles only while every decoded asset type stays `Sendable`, so values can cross to renderers and audio.
    @Test("Decoded assets are Sendable values")
    func assetsAreSendable() {
        let checked = Self.requireSendable(
            GameFileSystem.self, PackFile.self, GameFile.self, GameAssets.self, Palette.self, Colormap.self,
            IndexedImage.self, WADArchive.self, WADLumpKind.self, SoundEffect.self, BSPMap.self, PlaneKind.self,
            BSPChild.self, ClipChild.self, PotentiallyVisibleSet.self, AliasModel.self, SpriteModel.self,
            PackedVertex.self, AnimationSequence<PackedVertex>.self, ClipHull.self, ModelFlags.self,
            AliasModel.Format.self, SpriteModel.Blend.self, TintTable.self, InversePalette.self,
            ClassColorTranslation.self, ConsoleFont.self, BigFontKerning.self, StringTable.self, ObjectiveList.self,
            PuzzleNames.self, ProgramMapList.self, MusicSequence.self, DecodedAsset.self, BSPContents.self)
        #expect(checked == 35)
    }
}
