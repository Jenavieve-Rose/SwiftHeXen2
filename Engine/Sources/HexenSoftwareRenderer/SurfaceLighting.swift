// SPDX-License-Identifier: GPL-2.0-or-later
// The entity's part in lighting a brush face: Raven's HeXen II R_SURF.C (R_BuildLightMap) and D_SURF.C
// (D_CacheSurface).
import HexenClient
import HexenFoundation

/// How the entity that owns a brush face changes its light map.
package struct SurfaceLighting: Sendable, Equatable {
    /// The entity's `abslight`, 0 to 255.
    package let absoluteLight: Int
    /// The shade every sample takes, when the entity is lit at a fixed level rather than by the world.
    package let fixedShade: Int32?

    package init(_ entity: EntityPose) {
        absoluteLight = entity.absoluteLight
        // R_BuildLightMap tests `drawflags & MLS_ABSLIGHT == MLS_ABSLIGHT`, which C reads as
        // `drawflags & (MLS_ABSLIGHT == MLS_ABSLIGHT)`, that is bit 0: the full-bright, torch and
        // absolute-light styles all light the face at `abslight`. The value goes in already inverted
        // (`(255 - abslight) << VID_CBITS`) and is not bounded.
        let isFixed = entity.drawFlags.rawValue & 1 != 0
        fixedShade = isFixed ? Int32(255 - entity.absoluteLight) << 6 : nil
    }
}
