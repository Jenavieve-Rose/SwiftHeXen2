// SPDX-License-Identifier: GPL-2.0-or-later
import HexenFoundation
import Testing

/// The effect numbers and slot lifetimes of CL_EFFECT.C.
@Suite("Effect kinds")
struct EffectKindTests {
    @Test("Kinds take CL_EFFECT.C's numbers, with 52 to 54 and no 0")
    func numbers() {
        #expect(EffectKind.allCases.count == 62)
        #expect(EffectKind(rawValue: 0) == nil)
        #expect(EffectKind.rain.rawValue == 1)
        #expect(EffectKind.boneShrapnel.rawValue == 41)
        #expect(EffectKind.acidSplat.rawValue == 52)
        #expect(EffectKind.chunk.rawValue == 55)
        #expect(EffectKind.onFire.rawValue == 62)
        #expect(EffectKind(rawValue: 63) == nil)
    }

    @Test("Lasting effects hold their slot until ended; the rest expire")
    func lifetimes() {
        let lasting: [EffectKind] = [.rain, .fountain, .quake, .riderDeath, .snow, .gravityWell]
        #expect(EffectKind.allCases.filter { $0.lifetime == nil } == lasting)
        #expect(EffectKind.boneShard.lifetime == 10)
        #expect(EffectKind.chunk.lifetime == 3)
        #expect(EffectKind.whiteSmoke.lifetime == 1)
    }
}
