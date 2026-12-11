// SPDX-License-Identifier: GPL-2.0-or-later
// Messages 50 to 53 of Raven's PROTOCOL.H, which the mission pack's engine added, as Cl_parse.c
// (CL_ParseServerMessage) handles them. Design doc 10.3.
import Foundation
import HexenFoundation
import HexenTestSupport
import Testing

@testable import HexenClient

@Suite("Mission pack messages 50 to 53")
struct MissionPackMessageTests {
    static func client() throws -> GameClient {
        GameClient(assets: try ClientFixture().assets, source: .localServer)
    }

    @Test("The message numbers are PROTOCOL.H's")
    func numbers() {
        #expect(ServerCommand.setAngleInterpolate.rawValue == 50)
        #expect(ServerCommand.updateKingOfHill.rawValue == 51)
        #expect(ServerCommand.toggleStatusBar.rawValue == 52)
        #expect(ServerCommand.soundUpdatePosition.rawValue == 53)
    }

    /// The expected angles follow Cl_parse.c step by step: both angles folded by its normalisation (whose
    /// `<= 360` test adds turns to every angle below 360, so 350 comes back as 350), the delta folded into
    /// ±180, an eighth of it added, and the result folded again.
    @Test(
        "svc_setangle_interpolate turns the view an eighth of the way, folding angles as Cl_parse.c does",
        arguments: [
            (SIMD3<Float>(30, 350, 0), [UInt8(0xF6), 20, 100], SIMD3<Float>(24.4921875, 354.765625, 17.578125)),
            (SIMD3<Float>(0, 0, 0), [127, 0x80, 0], SIMD3<Float>(22.32421875, 22.5, 0)),
        ])
    func setAngleInterpolate(start: SIMD3<Float>, bytes: [UInt8], expected: SIMD3<Float>) throws {
        var client = try Self.client()
        client.viewAngles = start
        try client.receive([ServerCommand.setAngleInterpolate.rawValue] + bytes)
        #expect(client.viewAngles == expected)
    }

    @Test("svc_update_kingofhill stores the short less one, kept across levels")
    func kingOfHill() throws {
        var client = try Self.client()
        try client.receive([ServerCommand.updateKingOfHill.rawValue, 5, 0])
        #expect(client.kingOfHill == 4)
        try client.receive([ServerCommand.updateKingOfHill.rawValue, 0, 0])
        #expect(client.kingOfHill == -1)
    }

    @Test("svc_toggle_statbar reads nothing and changes nothing")
    func toggleStatusBar() throws {
        var client = try Self.client()
        let before = client.statusBar
        try client.receive([ServerCommand.toggleStatusBar.rawValue, ServerCommand.nop.rawValue])
        #expect(client.statusBar == before)
    }

    @Test("svc_sound_update_pos moves an entity's channel, and refuses an entity past MAX_EDICTS")
    func soundUpdatePosition() throws {
        var client = try Self.client()
        // Entity 600 (MAX_EDICTS, which the `>` test lets through), channel 3, to (8, -16, 0.5).
        let channel = Int16(600 << 3 | 3)
        var message = ByteBuilder()
        message.append(ServerCommand.soundUpdatePosition.rawValue)
        message.append(channel)
        for coordinate: Int16 in [64, -128, 4] { message.append(coordinate) }
        try client.receive(Array(message.data))
        #expect(client.state.sounds == [.move(entity: 600, channel: 3, origin: [8, -16, 0.5])])
        var refused = ByteBuilder()
        refused.append(ServerCommand.soundUpdatePosition.rawValue)
        refused.append(Int16(601 << 3))
        for coordinate: Int16 in [0, 0, 0] { refused.append(coordinate) }
        #expect(throws: GameClient.MessageFailure.self) { try client.receive(Array(refused.data)) }
    }
}
