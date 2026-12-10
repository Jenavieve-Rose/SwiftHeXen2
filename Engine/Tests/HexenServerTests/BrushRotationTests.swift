// SPDX-License-Identifier: GPL-2.0-or-later
import HexenTestSupport
import HexenVM
import Testing

@testable import HexenServer

/// `sys_quake2` (WORLD.C, SV_ClipMoveToEntity): while it is on, as by default, a brush model turned more
/// than a degree is traced in its own frame; set to 0, its angles are ignored.
@Suite("Turned brush models", .tags(.retailData), .enabled(if: RetailData.isAvailable))
struct BrushRotationTests {
    /// A point trace across a Blackmarsh rotating door's box, along x through its middle, with the door
    /// turned `yaw` degrees.
    static func trace(yaw: Float, quake2Features: String) throws -> TraceResult {
        var level = try RetailServer()
        level.server.updateConsoleVariables(["sys_quake2": quake2Features])
        let door = try #require(level.server.entities(ofClass: "door_rotating").first)
        level.server[door, \.angles] = SIMD3(0, yaw, 0)
        let middle = (level.server[door, \.absoluteMinimum] + level.server[door, \.absoluteMaximum]) / 2
        let reach = level.server[door, \.size].x + 64
        let mover = try level.server.machine.spawnEntity()
        return try level.server.runtime.world.clipMove(
            to: door, from: middle - SIMD3(reach, 0, 0), minimum: .zero, maximum: .zero,
            to: middle + SIMD3(reach, 0, 0), kind: .noMonsters, moving: mover, in: level.server.machine.entities)
    }

    @Test("A turned door is traced turned while sys_quake2 is on, and unturned when it is 0")
    func quake2FeaturesSwitchesRotation() throws {
        let unturned = try Self.trace(yaw: 0, quake2Features: "1")
        #expect(unturned.fraction < 1)
        let turned = try Self.trace(yaw: 90, quake2Features: "1")
        #expect(turned.fraction != unturned.fraction || turned.planeNormal != unturned.planeNormal)
        let ignored = try Self.trace(yaw: 90, quake2Features: "0")
        #expect(ignored == unturned)
    }
}
