// SPDX-License-Identifier: GPL-2.0-or-later
// The flags a face takes from its texture's name follow Raven's HeXen II MODEL.C (Mod_LoadFaces) and R_DRAW.C
// (R_RenderFace, R_RenderBmodelFace).
import HexenClient
import HexenFoundation

extension SurfaceFlags {
    /// Mod_LoadFaces: sky, liquids, `*BLACK` vis-breakers and the two translucent liquids.
    package static func loaded(textureNamed name: String) -> SurfaceFlags {
        if name.hasPrefix("sky") { return [.sky, .tiled] }
        guard name.hasPrefix("*") else { return [] }
        // `strncmp`, so only upper-case `*BLACK` (its extents are not widened like a liquid's).
        if name.hasPrefix("*BLACK") { return [.tiled, .drawBlack] }
        var flags: SurfaceFlags = [.turbulent, .tiled]
        let lowercased = name.lowercased()
        // The test reads `r_transwater && *rtex078 || *lowlight` for want of brackets, so `*lowlight` is
        // translucent whatever `r_transwater` is. `*rtex078` waits for the setting (`resolved(for:in:)`).
        if lowercased.hasPrefix("*lowlight") { flags.insert(.translucent) }
        if lowercased.hasPrefix("*rtex078") { flags.insert(.translucentWater) }
        return flags
    }

    /// R_RenderFace and R_RenderBmodelFace: every face of a `DRF_TRANSLUCENT` entity is translucent, as is
    /// `*rtex078` while translucent water is on.
    package func resolved(for entity: EntityPose, translucentWater: Bool) -> SurfaceFlags {
        var flags = self
        if entity.drawFlags.isTranslucent || (translucentWater && contains(.translucentWater)) {
            flags.insert(.translucent)
        }
        return flags
    }
}
