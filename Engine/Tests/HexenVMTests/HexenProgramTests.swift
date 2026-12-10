// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import HexenAssets
import HexenFoundation
import HexenTestSupport
import HexenVM
import Testing

/// Expects decoding to fail naming the file, the section and, when given, the byte offset.
private func expectMalformed(
    _ data: Data, section: String, offset: Int? = nil, sourceLocation: SourceLocation = #_sourceLocation
) {
    let error = #expect(throws: MalformedDataError.self, sourceLocation: sourceLocation) {
        _ = try HexenProgram(data: data, file: "test.dat")
    }
    #expect(error?.file == "test.dat", sourceLocation: sourceLocation)
    #expect(error?.section == section, sourceLocation: sourceLocation)
    if let offset { #expect(error?.offset == offset, sourceLocation: sourceLocation) }
}

/// The byte offset of a section, read from the header.
private func sectionOffset(_ data: Data, index: Int) -> Int {
    Int(Int32(littleEndian: data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 8 + 8 * index, as: Int32.self) }))
}

extension Data {
    fileprivate func replacing<Value: FixedWidthInteger>(_ value: Value, at offset: Int) -> Data {
        var copy = self
        Swift.withUnsafeBytes(of: value.littleEndian) { copy.replaceSubrange(offset..<offset + $0.count, with: $0) }
        return copy
    }
}

@Suite("HexenC program loading")
struct HexenProgramTests {
    private static func sample() -> ProgramBuilder {
        var builder = ProgramBuilder()
        builder.field("health", .float)
        builder.global("self", .entity, isSaved: false)
        builder.global("total", .float, initial: [Float(3).bitPattern], isSaved: true)
        let reference = builder.reference(toFunction: builder.builtin("vlen", number: 12))
        builder.function("main", parameters: [3, 1], extraLocals: 2) { _ in
            [ProgramBuilder.call(0, reference), (.done, 0, 0, 0)]
        }
        return builder
    }

    @Test("A generated program decodes into typed records")
    func decodes() throws {
        let program = try Self.sample().program()
        #expect(program.layout == .originalGame)
        #expect(program.statements.first?.opcode == .done)
        #expect(program.wordsPerEntity == 2)
        let main = try #require(program.function(named: "main").flatMap(program.function))
        #expect(main.parameterWidths == [3, 1])
        #expect(main.locals.count == 6)
        #expect(main.body == .bytecode(firstStatement: 1))
        #expect(program.function(named: "vlen").flatMap(program.function)?.body == .builtin(number: 12))
        #expect(program.globalDefinition(named: "total")?.isSaved == true)
        #expect(program.fieldDefinition(named: "health")?.type == .float)
        #expect(try program.global("total", as: Float.self).offset == program.globalDefinition(named: "total")?.offset)
        #expect(throws: VirtualMachineError.Fault.wrongType(name: "self", found: .entity)) {
            try program.global("self", as: Float.self)
        }
        #expect(throws: VirtualMachineError.Fault.missingDefinition("armor")) {
            try program.field("armor", as: Float.self)
        }
    }

    @Test("Header faults name the header")
    func headerFaults() throws {
        let data = Self.sample().data
        expectMalformed(data.replacing(Int32(7), at: 0), section: "header", offset: 4)
        expectMalformed(data.replacing(Int32(1234), at: 4), section: "header", offset: 8)
        expectMalformed(data.prefix(30), section: "header")
        // The statement count claims more records than the file holds.
        expectMalformed(data.replacing(Int32(10_000), at: 12), section: "header")
    }

    @Test("Bad statements name the statements section and the record")
    func statementFaults() throws {
        let data = Self.sample().data
        let statements = sectionOffset(data, index: 0)
        // Statement 1 is `call0`; give it an unknown opcode, then a global past the end.
        expectMalformed(data.replacing(UInt16(105), at: statements + 8), section: "statements", offset: statements + 10)
        expectMalformed(data.replacing(UInt16(60_000), at: statements + 10), section: "statements")
        // A jump outside the program.
        var builder = ProgramBuilder()
        builder.function("leap") { _ in [(.jump, 500, 0, 0)] }
        expectMalformed(builder.data, section: "statements")
    }

    @Test("Bad definitions, functions and strings name their section")
    func otherFaults() throws {
        let data = Self.sample().data
        let globalDefinitions = sectionOffset(data, index: 1)
        let functions = sectionOffset(data, index: 3)
        let strings = sectionOffset(data, index: 4)
        expectMalformed(data.replacing(UInt16(9), at: globalDefinitions), section: "global definitions")
        expectMalformed(data.replacing(UInt16(60_000), at: globalDefinitions + 2), section: "global definitions")
        expectMalformed(data.replacing(Int32(99_999), at: globalDefinitions + 4), section: "global definitions")
        // Function 2 (main): start past the last statement, then nine parameters.
        expectMalformed(data.replacing(Int32(500), at: functions + 2 * 36), section: "functions")
        expectMalformed(data.replacing(Int32(9), at: functions + 2 * 36 + 24), section: "functions")
        expectMalformed(data.replacing(UInt8(65), at: strings), section: "strings")
    }

    /// T3.4: the retail programs' measured facts. `progs2.dat` runs the maps `maplist.txt` names.
    @Test(
        "Retail progs.dat facts", .tags(.retailData), .enabled(if: RetailData.isAvailable),
        arguments: [
            ("progs.dat", 61_718, 1_634, 49_080), ("progs2.dat", 58_202, 1_477, 47_069),
        ])
    func retailProgram(file: String, statements: Int, functions: Int, globals: Int) throws {
        let program = try RetailProgram.load(file)
        #expect(program.layout == .originalGame)
        #expect(program.statements.count == statements)
        #expect(program.functions.count == functions)
        #expect(program.initialGlobals.count == globals)
        #expect(program.wordsPerEntity == 392)
        for name in ["self", "other", "time", "mapname", "v_forward", "parm1", "cycle_wrapped", "randomclass"] {
            #expect(program.globalDefinition(named: name) != nil, "missing global \(name)")
        }
        for name in ["frame", "weaponframe", "playerclass", "drawflags", "abslight", "hull"] {
            #expect(program.fieldDefinition(named: name) != nil, "missing field \(name)")
        }
        #expect(program.function(named: "worldspawn") != nil)
        #expect(program.globalDefinition(named: "cl_playerclass") == nil)
    }

    @Test(
        "The mission pack's program has its own layout", .tags(.retailData, .missionPackData),
        .enabled(if: RetailData.hasMissionPack))
    func missionPackProgram() throws {
        let program = try RetailProgram.load("progs.dat", game: "portals")
        #expect(program.layout == .missionPack)
        #expect(program.wordsPerEntity == 392)
        #expect(program.globalDefinition(named: "cl_playerclass")?.type == .float)
    }
}

/// Loads the retail programs from the player's data.
enum RetailProgram {
    static func load(_ name: String, game: String? = nil) throws -> HexenProgram {
        let files = try GameFileSystem(directory: try #require(RetailData.directory), game: game)
        let file = try files.file(name)
        return try HexenProgram(data: file.contents, file: file.path)
    }

    static func loadBoth() throws -> [HexenProgram] {
        try ["progs.dat", "progs2.dat"].map { try load($0) }
    }
}
