// SPDX-License-Identifier: GPL-2.0-or-later
// Tints follow Raven's VIEW.C (V_SetContentsColor, V_CalcPowerupCshift, the software V_UpdatePalette,
// V_BonusFlash_f, V_DarkFlash_f, V_WhiteFlash_f, V_cshift_f).
import HexenAssets
import HexenFoundation

/// Blends the five palette tints over the base palette, rebuilding it only when a tint changes.
struct PaletteBlender: Sendable {
    static let water = ColorShift(color: SIMD3(130, 80, 50), percent: 128)
    static let slime = ColorShift(color: SIMD3(0, 25, 5), percent: 150)
    static let lava = ColorShift(color: SIMD3(255, 80, 0), percent: 150)
    /// The bonus flash the `bf` command starts when an item is picked up.
    static let bonusFlash = ColorShift(color: SIMD3(215, 186, 69), percent: 50)
    /// `df` and `wf`: the screen goes black or white and fades back.
    static let darkFlash = ColorShift(color: SIMD3(0, 0, 0), percent: 255)
    static let whiteFlash = ColorShift(color: SIMD3(255, 255, 255), percent: 255)
    /// A percent above this turns the palette grey instead of tinting it.
    static let greyscaleThreshold = 10_000

    /// `ART_INVINCIBILITY`, `ART_INVISIBILITY` and the `ARTFLAG_*` bits of `cl.v.artifact_active`.
    private static let invincibility = 2
    private static let invisibility = 8
    private static let frozen = 128
    private static let stoned = 256
    private static let divineIntervention = 512

    /// The tint in open air (`cshift_empty`), which `v_cshift` can change.
    private(set) var emptyShift = ColorShift(color: SIMD3(130, 80, 50), percent: 0)
    /// RGB triples, 768 bytes; empty until the first update.
    private(set) var colors: [UInt8] = []

    mutating func setEmptyShift(words: ArraySlice<String>) {
        let values = words.map { HexenNumber.leadingInteger(of: $0) }
        func value(_ index: Int) -> Int { values.indices.contains(index) ? values[index] : 0 }
        emptyShift = ColorShift(color: SIMD3(value(0), value(1), value(2)), percent: value(3))
    }

    /// `V_SetContentsColor`: the tint of the leaf the camera is in.
    func contentsShift(_ contents: BSPContents) -> ColorShift {
        switch contents {
        case .empty, .solid: emptyShift
        case .lava: Self.lava
        case .slime: Self.slime
        default: Self.water
        }
    }

    /// `V_CalcPowerupCshift`: divine intervention whitens the bonus channel; the other artifacts tint the
    /// powerup channel, in priority order.
    static func applyPowerups(artifactsActive: Float, to shifts: inout [ColorShift]) {
        let active = Int(artifactsActive)
        if active & divineIntervention != 0 {
            shifts[ColorShiftChannel.bonus.rawValue] = ColorShift(color: SIMD3(255, 255, 255), percent: 256)
        }
        let powerup: ColorShift? =
            if active & frozen != 0 {
                ColorShift(color: SIMD3(20, 70, 255), percent: 65)
            } else if active & stoned != 0 {
                ColorShift(color: SIMD3(205, 205, 205), percent: 11_000)
            } else if active & invisibility != 0 {
                ColorShift(color: SIMD3(100, 100, 100), percent: 100)
            } else if active & invincibility != 0 {
                ColorShift(color: SIMD3(255, 255, 0), percent: 30)
            } else {
                nil
            }
        shifts[ColorShiftChannel.powerup.rawValue] =
            powerup ?? ColorShift(color: shifts[ColorShiftChannel.powerup.rawValue].color, percent: 0)
    }

    /// The software `V_UpdatePalette`: notes whether a tint changed since the last update, fades the damage
    /// and bonus flashes, and rebuilds the palette if anything changed.
    mutating func update(
        shifts: inout [ColorShift], previous: inout [ColorShift], artifactsActive: Float, frameTime: Double,
        base: Palette
    ) -> [UInt8] {
        Self.applyPowerups(artifactsActive: artifactsActive, to: &shifts)
        let changed = shifts != previous
        previous = shifts
        // `percent -= host_frametime * rate`: an int, so the double result is truncated.
        for (channel, rate) in [(ColorShiftChannel.damage, 150.0), (.bonus, 100.0)] {
            let faded = Int(Double(shifts[channel.rawValue].percent) - frameTime * rate)
            shifts[channel.rawValue].percent = max(0, faded)
        }
        if changed || colors.isEmpty { colors = Self.blend(base, with: shifts) }
        return colors
    }

    private static func blend(_ base: Palette, with shifts: [ColorShift]) -> [UInt8] {
        var blended: [UInt8] = []
        blended.reserveCapacity(Palette.colorCount * 3)
        for index in 0..<Palette.colorCount {
            var color = SIMD3<Int>(truncatingIfNeeded: base.colors[index])
            for shift in shifts {
                if shift.percent > greyscaleThreshold {
                    let grey = (color.x * 76 + color.y * 141 + color.z * 38) / 256
                    color = SIMD3(repeating: grey)
                } else {
                    for channel in 0..<3 {
                        color[channel] += (shift.percent * (shift.color[channel] - color[channel])) >> 8
                    }
                }
            }
            for channel in 0..<3 { blended.append(UInt8(clamping: color[channel])) }
        }
        return blended
    }
}
