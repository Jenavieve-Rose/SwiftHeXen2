// SPDX-License-Identifier: GPL-2.0-or-later
// The two layouts follow Raven's PROGDEFS.H: v1.11 (CRC 38488) and the mission pack's v1.12 (CRC 26905).
import Foundation
import HexenFoundation
import Testing

@testable import HexenVM

/// T3.5: system variables are found by name in either layout, and other programs are refused.
@Suite("System variable layouts")
struct SystemLayoutTests {
    /// A program declaring `time`, `self` and `frame`. The mission pack's layout declares
    /// `cl_playerclass` among the first globals, which moves everything after it.
    private static func program(_ layout: HexenProgram.SystemLayout) throws -> HexenProgram {
        var builder = ProgramBuilder()
        builder.crc = Int32(layout.rawValue)
        builder.global("self", .entity)
        if layout == .missionPack { builder.global("cl_playerclass", .float) }
        builder.global("time", .float)
        builder.global("cycle_wrapped", .float)
        builder.field("frame", .float)
        if layout == .missionPack { builder.field("padding", .vector) }
        builder.field("weaponframe", .float)
        return try builder.program()
    }

    @Test("Both layouts resolve each system variable at its own offset", arguments: HexenProgram.SystemLayout.allCases)
    func resolves(_ layout: HexenProgram.SystemLayout) throws {
        let program = try Self.program(layout)
        #expect(program.layout == layout)
        let globals = SystemGlobals(program)
        let fields = SystemFields(program)
        #expect(globals.time?.offset == program.globalDefinition(named: "time")?.offset)
        #expect(globals.cycleWrapped?.offset == program.globalDefinition(named: "cycle_wrapped")?.offset)
        #expect(fields.weaponFrame?.offset == program.fieldDefinition(named: "weaponframe")?.offset)
        // Only the mission pack's layout has the client's class; it is optional, not a fault.
        #expect((globals.playerClass != nil) == (layout == .missionPack))
    }

    @Test("A program with another CRC is refused", arguments: [Int32(5927), 0, 12_345])
    func unknownCRC(_ crc: Int32) {
        var builder = ProgramBuilder()
        builder.crc = crc
        let error = #expect(throws: MalformedDataError.self) { try builder.program() }
        #expect(error?.section == "header")
        #expect(error?.reason.contains("CRC 38488 or 26905") == true)
    }
}
