// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import HexenTestSupport
import HexenVM
import Testing

@testable import HexenServer

/// T6.2: the world builtins monsters rely on, run on retail `demo1` with a player signed on.
/// An archer is moved into the open start area, 100 units ahead of the player.
@Suite(
    "World builtins", .tags(.retailData), .enabled(if: RetailData.isAvailable))
struct WorldBuiltinTests {
    static let player = EntityID(1)

    /// The level, the archer and the floor height it stands at in front of the player.
    static func archerAheadOfPlayer() throws -> (level: RetailServer, archer: EntityID, floor: Float) {
        var level = try RetailServer()
        try level.signOn()
        let archer = try #require(level.server.entities(ofClass: "monster_archer").first)
        let ahead = level.server[player, \.origin] + SIMD3(0, 100, 30)
        try level.server.place(archer, at: ahead)
        try level.server.call(.dropToFloor, self: archer)
        #expect(level.server.returned(as: Float.self) == 1)
        return (level, archer, level.server[archer, \.origin].z)
    }

    @Test("droptofloor lands on the floor below and fails in solid")
    func dropToFloor() throws {
        var (level, archer, floor) = try Self.archerAheadOfPlayer()
        #expect(floor < level.server[Self.player, \.origin].z + 30)
        #expect(level.server.flags(of: archer).contains(.onGround))
        #expect(level.server[archer, \.groundEntity] == .world)

        let buried = SIMD3<Float>(9000, 9000, 9000)
        try level.server.place(archer, at: buried)
        try level.server.call(.dropToFloor, self: archer)
        #expect(level.server.returned(as: Float.self) == 0)
        #expect(level.server[archer, \.origin] == buried)
    }

    @Test("walkmove steps a grounded monster and refuses one in the air")
    func walkMove() throws {
        var (level, archer, _) = try Self.archerAheadOfPlayer()
        let start = level.server[archer, \.origin]
        try level.server.call(.walkMove, self: archer) { globals in
            globals.setArgument(0, to: Float(270))  // Toward the player.
            globals.setArgument(1, to: Float(8))
        }
        #expect(level.server.returned(as: Float.self) == 1)
        let step = level.server[archer, \.origin] - start
        #expect(abs(step.y + 8) < 0.001 && abs(step.x) < 0.001)

        level.server.setFlags(level.server.flags(of: archer).subtracting(.onGround), of: archer)
        let lifted = level.server[archer, \.origin]
        try level.server.call(.walkMove, self: archer) { globals in
            globals.setArgument(0, to: Float(270))
            globals.setArgument(1, to: Float(8))
        }
        #expect(level.server.returned(as: Float.self) == 0)
        #expect(level.server[archer, \.origin] == lifted)
    }

    @Test("movetogoal closes on the goal at most the distance given")
    func moveToGoal() throws {
        var (level, archer, _) = try Self.archerAheadOfPlayer()
        level.server[archer, \.goalEntity] = Self.player
        level.server[archer, \.idealYaw] = 270
        let start = level.server[archer, \.origin]
        try level.server.call(.moveToGoal, self: archer) { $0.setArgument(0, to: Float(10)) }
        let step = level.server[archer, \.origin] - start
        let distance = (step.x * step.x + step.y * step.y).squareRoot()
        #expect(distance > 0 && distance <= 10.001)

        level.server.setFlags(level.server.flags(of: archer).subtracting(.onGround), of: archer)
        let stalled = level.server[archer, \.origin]
        try level.server.call(.moveToGoal, self: archer) { $0.setArgument(0, to: Float(10)) }
        #expect(level.server[archer, \.origin] == stalled)
    }

    @Test("checkclient finds a visible living player and ignores a dead one")
    func checkClient() throws {
        var (level, archer, _) = try Self.archerAheadOfPlayer()
        try level.server.call(.checkClient, self: archer)
        #expect(level.server.returned(as: EntityID.self) == Self.player)
        level.server[Self.player, \.health] = 0
        try level.server.call(.checkClient, self: archer)
        #expect(level.server.returned(as: EntityID.self) == .world)
    }

    @Test("aim bends toward the middle of a target near the line and keeps a clear miss")
    func aim() throws {
        var (level, archer, _) = try Self.archerAheadOfPlayer()
        let raised = level.server[archer, \.origin] + SIMD3(0, 0, 30)
        try level.server.place(archer, at: raised)
        let forward = SIMD3<Float>(0.2, 1, 0) / (Float(1.04)).squareRoot()
        let forwardGlobal = level.server.runtime.globals.forward
        let shotOrigin = level.server[Self.player, \.origin]
        try level.server.call(.aim, self: Self.player) { globals in
            globals[forwardGlobal] = forward
            globals.setArgument(0, to: Self.player)
            globals.setArgument(1, to: shotOrigin)
            globals.setArgument(2, to: Float(1000))
        }
        // HeXen II aims from the shot origin at half the target's height (PF_aim, PR_CMDS.C).
        let target = raised + SIMD3(0, 0, 0.5 * level.server[archer, \.maximum].z)
        let toward = target - shotOrigin
        var expected = forward * (toward.x * forward.x + toward.y * forward.y + toward.z * forward.z)
        expected.z = toward.z
        expected /= (expected * expected).sum().squareRoot()
        let aimed = level.server.returned(as: SIMD3<Float>.self)
        let error = aimed - expected
        #expect((error * error).max() < 1e-12)

        let down = SIMD3<Float>(0, 0, -1)
        try level.server.call(.aim, self: Self.player) { globals in
            globals[forwardGlobal] = down
            globals.setArgument(0, to: Self.player)
            globals.setArgument(1, to: shotOrigin)
            globals.setArgument(2, to: Float(1000))
        }
        #expect(level.server.returned(as: SIMD3<Float>.self) == down)
    }
}
