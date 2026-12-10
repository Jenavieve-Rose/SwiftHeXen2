// SPDX-License-Identifier: GPL-2.0-or-later
import HexenTestSupport
import HexenVM
import Testing

@testable import HexenServer

/// T6.3: a push-pull barrel (MOVETYPE_PUSHPULL) on retail `demo1`. The player runs into it from the west;
/// `obj_push` (OBJECT.HC) walks it along the player's velocity, scaled by the player's strength and the
/// barrel's mass, and SV_Physics (SV_PHYS.C) runs it as a stepping entity.
@Suite("Push-pull objects", .tags(.retailData), .enabled(if: RetailData.isAvailable))
struct PushPullTests {
    static let player = EntityID(1)

    /// The level with the player standing just west of the first barrel, both on its floor.
    static func playerBesideBarrel() throws -> (level: RetailServer, barrel: EntityID) {
        var level = try RetailServer()
        try level.signOn()
        let barrel = try #require(level.server.entities(ofClass: "barrel").first)
        #expect(level.server[barrel, \.moveType] == Float(MoveType.pushPull.rawValue))
        let origin = level.server[barrel, \.origin]
        try level.server.place(player, at: origin + SIMD3(-30, 0, 24))
        return (level, barrel)
    }

    @Test("A player running into a barrel walks it along the push")
    func push() throws {
        var (level, barrel) = try Self.playerBesideBarrel()
        let start = level.server[barrel, \.origin]
        level.server[Self.player, \.velocity] = SIMD3(200, 0, 0)
        try level.server.impact(Self.player, barrel)
        let moved = level.server[barrel, \.origin] - start
        #expect(moved.x > 0)
        // SV_movestep (SV_MOVE.C) settles the stepped box on the floor's trace, 1/32 unit above it.
        #expect(moved.y == 0 && moved.z == 0.03125, "\(moved)")
    }

    @Test("A still player, or a barrel of mass 1000, does not move it")
    func noPush() throws {
        var (level, barrel) = try Self.playerBesideBarrel()
        let start = level.server[barrel, \.origin]
        level.server[Self.player, \.velocity] = .zero
        try level.server.impact(Self.player, barrel)
        #expect(level.server[barrel, \.origin] == start)

        let mass = try level.program.field("mass", as: Float.self)
        level.server.machine.entities[barrel, mass] = 1000
        level.server[Self.player, \.velocity] = SIMD3(200, 0, 0)
        try level.server.impact(Self.player, barrel)
        #expect(level.server[barrel, \.origin] == start)
    }
}
