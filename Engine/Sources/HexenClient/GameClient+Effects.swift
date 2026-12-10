// SPDX-License-Identifier: GPL-2.0-or-later
// What Raven's client effects share: CL_LinkEntity (cl_effect.c), Mod_ForName and Mod_PointInLeaf (MODEL.C)
// and S_StartSound for sounds an effect starts itself.
import HexenAssets
import HexenFoundation

extension GameClient {
    /// Static entities are numbered from here so they never collide with server entities.
    static let staticEntityBase = maximumEntities
    /// Effect entities (`EffectEntities`) are numbered from here.
    static let effectEntityBase = staticEntityBase + ClientState.maximumStaticEntities
    /// Stream segments are numbered from here.
    static let streamEntityBase = effectEntityBase + 1024
    /// The most entities drawn in one frame (`MAX_VISEDICTS`).
    static let maximumVisibleEntities = 256

    /// Seconds since the previous frame on the client clock (`cl.time - cl.oldtime`).
    var frameTime: Float { Float(state.time - state.oldTime) }

    /// `CL_LinkEntity` and the other `cl_visedicts` appends: draws `pose` this frame if there is room.
    mutating func link(_ pose: EntityPose) {
        if visibleEntities.count < Self.maximumVisibleEntities { visibleEntities.append(pose) }
    }

    /// `Mod_ForName(path, true)`: the model's index, loaded now if no precache named it; 0 when it cannot be
    /// loaded.
    mutating func modelIndex(loading path: String) -> Int {
        let assets = self.assets
        return state.world?.loadModel(path, from: assets) ?? 0
    }

    /// `Mod_PointInLeaf(point, cl.worldmodel)->contents`.
    func contents(at point: SIMD3<Float>) -> BSPContents {
        guard let map = state.world?.map else { return .empty }
        return map.leaves[map.leafIndex(containing: point)].contents
    }

    /// A sound an effect starts itself, by path, at a point.
    mutating func playSound(_ path: String, at origin: SIMD3<Float>) {
        state.sounds.append(.local(path: path, origin: origin))
    }

    /// `rand()`: the shared generator's next value, 0 to 32767.
    mutating func randomNumber() -> Int {
        random.next()
    }
}
