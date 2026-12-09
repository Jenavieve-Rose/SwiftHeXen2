// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import HexenCommands
import HexenTestSupport
import Testing

/// The typed catalogues against what HeXen II's C engine registers, as `Reference/verify_host.py`
/// captured it after `Host_Init`.
@Suite("HeXen II catalogues")
struct CatalogueTests {
    private struct CapturedVariable: Equatable {
        let name: String
        let value: String
        let isArchived: Bool
        let announcesChanges: Bool
    }

    /// Values `Host_Init` sets after registering the variable, so the capture is not the default.
    private static let changedByHostInit: [String: String] = [
        "r_maxedges": "2400.000000",  // R_Init: NUMSTACKEDGES, as `%f` (R_MAIN.C).
        "r_maxsurfs": "800.000000",  // R_Init: NUMSTACKSURFACES (R_MAIN.C).
        "deathmatch": "0.000000",  // Host_InitLocal: Cvar_SetValue for a listen server (HOST.C).
        "cmdline": "hexen2-reference-v111 -simsound ",  // COM_InitArgv: the command line (COMMON.C).
        "registered": "1",  // COM_CheckRegistered finds the retail pop.lmp (COMMON.C).
    ]

    /// ZONE.C's memory commands, which the port leaves out (no hunk or cache), and the capture's own.
    private static let commandsNotPorted: Set<String> = ["flush", "sys_memory", "sys_cache", "sys_stats", "refmark"]

    private static func fixture(_ name: String) throws -> [Substring] {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures"))
        return try String(contentsOf: url, encoding: .utf8).split(separator: "\n", omittingEmptySubsequences: false)
            .dropLast()
    }

    private static func capturedVariables() throws -> [CapturedVariable] {
        try fixture("variables.tsv").dropFirst().map { line in
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            return CapturedVariable(
                name: fields[0], value: fields[1], isArchived: fields[2] == "1", announcesChanges: fields[3] == "1")
        }
    }

    @Test("A1.1: the variable catalogue is HeXen II's, in registration order, with C's defaults and flags")
    func variables() throws {
        let captured = try Self.capturedVariables()
        let catalogue = ConsoleVariable.hexenCatalogue.reversed().map { variable in
            CapturedVariable(
                name: variable.name, value: Self.changedByHostInit[variable.name] ?? variable.defaultValue,
                isArchived: variable.isArchived, announcesChanges: variable.announcesChanges)
        }
        #expect(catalogue == captured)
        #expect(Set(ConsoleVariable.hexenCatalogue.map(\.name)).count == captured.count)
        #expect(ConsoleVariable.deathmatch.defaultValue == "0" && ConsoleVariable.maximumEdges.defaultValue == "0")
    }

    @Test("The command catalogue lists in HeXen II's order, built-ins in their places")
    func commands() throws {
        let expected = try Self.fixture("command-list.txt").map(String.init).filter {
            !Self.commandsNotPorted.contains($0)
        }
        var interpreter = CommandInterpreter()
        interpreter.enqueue("list\n")
        #expect(interpreter.execute().split(separator: "\n").map(String.init) == expected)
    }

    @Test(
        "list prints names that start with the prefix, ignoring case, newest first",
        arguments: [
            ("list +m", ["+mlook", "+moveright", "+moveleft", "+movedown", "+moveup"]),
            ("list INV", ["invoff", "invuse", "invright", "invleft"]),
            ("list menu_q", ["menu_quit"]),
            ("list nosuch", []),
        ]
    )
    func listPrefix(line: String, names: [String]) {
        var interpreter = CommandInterpreter()
        interpreter.enqueue(line + "\n")
        #expect(interpreter.execute() == names.map { $0 + "\n" }.joined())
    }

    @Test("Catalogue commands cannot be registered twice, and a variable's name cannot become a command")
    func registration() {
        var interpreter = CommandInterpreter()
        let results = ["+crouch", "list", "sys_adaptive", "port_extension"].map { interpreter.registerCommand($0) }
        #expect(results == [false, false, false, true])
        interpreter.enqueue("list port\n")
        #expect(interpreter.execute() == "port_extension\nport\n")
    }
}
