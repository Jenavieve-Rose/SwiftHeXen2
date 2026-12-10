// SPDX-License-Identifier: GPL-2.0-or-later
// Numbers from Raven's HeXen II Server.h (CLASS_PALADIN … CLASS_DEMON) and hcode/stats.hc.

/// The character a player chooses. Raw values are the class numbers the game logic and the protocol use.
public enum PlayerClass: Int, Sendable, CaseIterable {
    case paladin = 1
    case crusader = 2
    case necromancer = 3
    case assassin = 4
    /// The mission pack's fifth class, the Demoness.
    case demoness = 5

    /// The four classes of the original game, without the mission pack.
    public static let originalClasses: [PlayerClass] = [.paladin, .crusader, .necromancer, .assassin]
}
