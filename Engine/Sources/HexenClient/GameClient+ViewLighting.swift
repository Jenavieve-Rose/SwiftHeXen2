// SPDX-License-Identifier: GPL-2.0-or-later
// The light on the view weapon follows Raven's R_MAIN.C (R_DrawViewModel) and R_LIGHT.C (R_LightPoint).
import HexenAssets
import HexenFoundation

/// The console settings `R_DrawViewModel` reads before it lights the view weapon.
public struct ViewModelSettings: Sendable, Equatable {
    /// `r_drawviewmodel`.
    public var drawsViewModel = true
    /// `chase_active`.
    public var isChasing = false
    /// `fov`: above 90 the weapon is not drawn.
    public var fieldOfView: Float = 90
    /// `r_ambient`: the least light any point gets.
    public var ambientLight = 0

    public init() {}
}

extension GameClient {
    /// `R_DrawViewModel`'s lighting: the world's light at the weapon, at least 24, plus every live dynamic
    /// light within reach, clamped to 0–128. Under `QUAKE2RJ` this is `cl.light_level`, which each move
    /// reports and monsters read to see the player (`get_visibility`, MG_AI.HC). When the weapon is not
    /// drawn the level keeps its last value, as in C.
    mutating func measureViewLighting() {
        let settings = viewModelSettings
        guard settings.drawsViewModel, settings.fieldOfView <= 90, !state.items.contains(.invisibility),
            state.status[.health] > 0, !settings.isChasing, state.viewWeapon.model != 0,
            let map = state.world?.map
        else { return }
        let origin = state.viewWeapon.origin
        let worldLight = max(map.lightLevel(at: origin, styleValues: lightStyleValues()), settings.ambientLight)
        // `r_viewlighting.ambientlight` is an int, so each light's share is truncated as it is added.
        var ambient = max(worldLight, 24)
        for light in lights.shining(time: state.time) {
            let distance = CMath.length(origin - light.origin)
            let share = light.radius > 0 ? light.radius - distance : distance + light.radius
            if light.radius > 0 ? share > 0 : share < 0 { ambient = Int(Float(ambient) + share) }
        }
        lightLevel = UInt8(min(max(ambient, 0), 128))
    }
}
