// SPDX-License-Identifier: GPL-2.0-or-later
// The status bar's sliding parts follow Raven's Sbar.c: SB_Draw's BarHeight step and SetChainPosition. Both
// are static floats in C, stepped once per SB_Draw by `host_frametime`, a double; the arithmetic keeps C's
// order of float and double operations.

/// The bar's height and the health chain's gem, which move a little each frame the bar is drawn.
struct StatusBarMotion: Sendable, Equatable {
    /// `BarHeight`: rows of bar above the bottom of the screen, 46 at SB_Init.
    var barHeight: Float = 46
    /// `ChainPosition`: the gem's distance along the chain, 0 to 195.
    var chainPosition: Float = 0

    /// SB_Draw: the bar moves toward its target by `difference × barspeed × frame time`, at least half a
    /// row, and stops there.
    mutating func slideBar(toward target: Float, speed: Float, frameTime: Double) {
        barHeight = Self.step(barHeight, toward: target, rate: speed, frameTime: frameTime)
    }

    /// SetChainPosition: the gem moves toward `health × 195 / maximum` at five times the distance a second,
    /// at least half a pixel, and rests within a tenth of a pixel. A maximum of 0 makes the target NaN, and
    /// the gem stays where it is, as in C.
    mutating func moveChain(health: Float, maximumHealth: Float, frameTime: Double) {
        let clamped = health < 0 ? 0 : (health > maximumHealth ? maximumHealth : health)
        let target = (clamped * 195) / maximumHealth
        guard !(abs(chainPosition - target) < 0.1) else { return }
        chainPosition = Self.step(chainPosition, toward: target, rate: 5, frameTime: frameTime)
    }

    private static func step(_ value: Float, toward target: Float, rate: Float, frameTime: Double) -> Float {
        if value < target {
            let delta = max(Float(Double((target - value) * rate) * frameTime), 0.5)
            return min(value + delta, target)
        }
        if value > target {
            let delta = max(Float(Double((value - target) * rate) * frameTime), 0.5)
            return max(value - delta, target)
        }
        return value
    }
}
