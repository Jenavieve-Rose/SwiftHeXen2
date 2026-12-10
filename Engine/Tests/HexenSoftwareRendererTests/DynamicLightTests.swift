// SPDX-License-Identifier: GPL-2.0-or-later
// R_AddDynamicLights' QUAKE2RJ branch in Raven's HeXen II R_SURF.C: bright, negative and dark lights.
import HexenClient
import Testing

@testable import HexenSoftwareRenderer

@Suite("Dynamic lights in the surface cache")
struct DynamicLightTests {
    private static func light(dark: Bool = false) -> DynamicLight {
        var light = DynamicLight()
        light.isDark = dark
        return light
    }

    @Test("A bright light adds (radius - distance) * 256")
    func brightLightAdds() {
        #expect(SoftwareRenderer.lit(1000, by: Self.light(), radius: 100, falloff: 40) == 1000 + 60 * 256)
    }

    @Test("A negative light adds (distance + radius) * 256, and empties a sample it would take below zero")
    func negativeLightDarkens() {
        // radius -100 at distance 20: -80 * 256 = -20,480.
        #expect(SoftwareRenderer.lit(30000, by: Self.light(), radius: -100, falloff: 20) == 30000 - 20480)
        #expect(SoftwareRenderer.lit(20000, by: Self.light(), radius: -100, falloff: 20) == 0)
        // Past its reach the sum is positive and brightens, as in C.
        #expect(SoftwareRenderer.lit(500, by: Self.light(), radius: -10, falloff: 30) == 500 + 20 * 256)
    }

    @Test("A dark light (EF_DARKLIGHT) subtracts (radius - distance) * 256, down to zero")
    func darkLightSubtracts() {
        #expect(SoftwareRenderer.lit(30000, by: Self.light(dark: true), radius: 100, falloff: 40) == 30000 - 60 * 256)
        #expect(SoftwareRenderer.lit(1000, by: Self.light(dark: true), radius: 100, falloff: 40) == 0)
    }
}
