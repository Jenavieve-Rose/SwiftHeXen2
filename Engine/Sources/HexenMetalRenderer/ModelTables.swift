// SPDX-License-Identifier: GPL-2.0-or-later
// The tables HeXen II's model and translucency drawers read: r_main.c (mainTransTable, gfx/tinttab2.lmp),
// r_part.c (transTable, gfx/tinttab.lmp), r_alias.c (EF_MIP_MAP_FAR kept on the shared model, the colour-shaded
// `globalcolormap`) and cl_parse.c (CL_NewTranslation's class colours).
import HexenAssets
import HexenClient
import HexenSoftwareRenderer
import Metal

/// What the renderer keeps across frames for drawing models and blends: the two tint tables as 256 by 256
/// textures (row: the colour drawn; column: the colour on screen), every colormap a model has been shaded
/// through, and which models last chose their far skin.
@MainActor
final class ModelTables {
    /// `mainTransTable`: translucent surfaces, water, models and sprites.
    let surfaceTints: any MTLTexture
    /// `transTable`: special translucency and translucent particles.
    let modelTints: any MTLTexture
    private var colormaps: AliasColormaps
    private var colormapBuffers: [AliasColormapKey: any MTLBuffer] = [:]
    private let device: any MTLDevice
    private let residency: ResidencyGroup
    /// The pictures `gfx/skin<N>.lmp` skins come from.
    private(set) var pictures: PictureLibrary
    /// R_AliasCheckBBox's `EF_MIP_MAP_FAR`, by model number. It lives on the shared model, so the weapon
    /// reads whatever the last entity drawn with its model left.
    var usesFarSkin: [Int: Bool] = [:]

    init(assets: GameAssets, pictures: PictureLibrary, device: any MTLDevice, residency: ResidencyGroup)
        throws(MetalRendererError)
    {
        let tints = AliasTintTables(assets: assets)
        surfaceTints = try Self.tintTexture(tints.surfaces, device: device, label: "mainTransTable")
        modelTints = try Self.tintTexture(tints.models, device: device, label: "transTable")
        colormaps = AliasColormaps(
            game: assets.colormap.table, tints: tints.models, classColors: try? assets.classColorTranslation())
        self.pictures = pictures
        self.device = device
        self.residency = residency
        residency.add([surfaceTints, modelTints])
    }

    /// The colormap buffer an entity's skin is shaded through, uploaded the first time it is used.
    func colormap(for entity: EntityPose, isViewModel: Bool, scores: [PlayerScore]) throws(MetalRendererError)
        -> any MTLBuffer
    {
        let (key, table) = colormaps.colormap(for: entity, isViewModel: isViewModel, scores: scores)
        if let buffer = colormapBuffers[key] { return buffer }
        let buffer = try device.makeSharedBuffer(table, label: "Colormap \(key)")
        colormapBuffers[key] = buffer
        residency.add([buffer])
        return buffer
    }

    /// A picture skin such as `gfx/skin100.lmp` (stone), if the game has it.
    func pictureSkin(_ number: Int) -> IndexedImage? {
        pictures.picture(at: "gfx/skin\(number).lmp")
    }

    private static func tintTexture(_ entries: [UInt8], device: any MTLDevice, label: String)
        throws(MetalRendererError) -> any MTLTexture
    {
        let side = Palette.colorCount
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .r8Uint, width: side, height: side, mipmapped: false)
        descriptor.storageMode = .shared
        descriptor.usage = .shaderRead
        guard entries.count == side * side, let texture = device.makeTexture(descriptor: descriptor) else {
            throw .unavailable("the \(label) texture")
        }
        texture.label = label
        entries.withUnsafeBytes { bytes in
            guard let base = bytes.baseAddress else { return }
            texture.replace(
                region: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0, withBytes: base, bytesPerRow: side)
        }
        return texture
    }
}
