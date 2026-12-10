// SPDX-License-Identifier: GPL-2.0-or-later
// Follows Raven's Sbar.c (CalcAC and the AmuletAC, BracerAC, BreastplateAC and HelmetAC tables).
import HexenFoundation

extension PlayerStatus {
    /// Each armour piece's worth by class, Paladin to Demoness.
    private static let armorWorth: [(field: StatusField, byClass: [Int])] = [
        (.amulet, [8, 4, 2, 6, 6]), (.bracer, [6, 8, 4, 2, 2]), (.breastplate, [2, 6, 8, 4, 4]),
        (.helmet, [4, 2, 6, 8, 8]),
    ]

    /// CalcAC: for each armour piece worn, its class worth plus a fifth of its strength. The class comes from
    /// `_cl_playerclass`; one outside 1...5 counts as the Demoness. C adds each fifth to an `int` through float
    /// arithmetic, truncating after every piece.
    public func armorClass(playerClass: Float) -> Int {
        var index = Int(Int32(saturating: playerClass - 1))
        if !(0..<5).contains(index) { index = 4 }
        var total = 0
        for (field, byClass) in Self.armorWorth where self[field] > 0 {
            total += byClass[index]
            total = Int(Int32(saturating: Float(total) + self[field] / 5))
        }
        return total
    }
}
