// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import HexenAssets
import HexenFoundation
import HexenTestSupport
import Testing

/// T2.9: the four text tables, split as Pr_edict.c, Sbar.c and the v1.11 map-list reader split them.
@Suite("Text tables")
struct TextTableTests {
    @Test("The first break character ends lines; the other kind moves the start on; a last unended line is dropped")
    func lineSplitting() throws {
        let crlf = try StringTable(data: Data("one\r\ntwo\r\n\r\nfour\r\nunended".utf8))
        #expect(crlf.lines == ["one", "two", "", "four"])
        #expect(crlf[StringTableIndex(rawValue: 1)] == "one")
        #expect(crlf[StringTableIndex(rawValue: 4)] == "four")
        #expect(crlf[StringTableIndex(rawValue: 0)] == nil)
        #expect(crlf[StringTableIndex(rawValue: 5)] == nil)

        let unix = try StringTable(data: Data("a\nb\n".utf8))
        #expect(unix.lines == ["a", "b"])
        // A stray line feed in a carriage-return file shifts the line's start by one byte, as in C, and a file
        // whose first break is a line feed ends lines only at line feeds.
        #expect(try StringTable(data: Data("x\rab\ncd\r".utf8)).lines == ["x", "b"])
        #expect(try StringTable(data: Data("ab\ncd\r".utf8)).lines == ["ab"])
        #expect(try StringTable(data: Data("x\r\n\0hidden\r\n".utf8)).lines == ["x"], "The file ends at a zero byte")
        expectMalformed(file: StringTable.path, section: "string table") { try StringTable(data: Data("none".utf8)) }
        #expect(try ObjectiveList(data: Data("first\r\nsecond\r\n".utf8)).objective(1) == "second")
        #expect(try ObjectiveList(data: Data("first\r\n".utf8)).objective(1) == nil)
    }

    @Test("Puzzle names are found ignoring case, within the declared count, up to the first space")
    func puzzleNames() {
        let names = PuzzleNames(data: Data("2\r\nlens Lens of Seeing\r\nTAKEY Tailor's Key\r\nlate Too Late\r\n".utf8))
        #expect(names.declaredCount == 2)
        #expect(names.displayName(of: "LENS") == "Lens of Seeing")
        #expect(names.displayName(of: "takey") == "Tailor's Key")
        #expect(names.displayName(of: "late") == nil, "Beyond the declared count")
        #expect(names.displayName(of: "missing") == nil)
        #expect(PuzzleNames(data: Data("1\r\nlens Lens".utf8)).displayName(of: "lens") == nil, "No line end, no name")
        #expect(PuzzleNames(data: Data()).displayName(of: "lens") == nil)
    }

    @Test("The map list names a program per map and defaults to progs.dat")
    func programMapList() {
        let list = ProgramMapList(
            data: Data("2\r\nrider1a progs2.dat\r\nMeso9 progs2.dat\r\nextra progs3.dat\r\n".utf8))
        #expect(list.entries.map(\.map) == ["rider1a", "Meso9"])
        #expect(list.program(forMap: "meso9") == "progs2.dat")
        #expect(list.program(forMap: "extra") == "progs.dat", "Beyond the declared count")
        #expect(list.program(forMap: "demo1") == "progs.dat")
        #expect(ProgramMapList(data: Data()).entries.isEmpty)
    }

    @Test("Retail text tables", .tags(.retailData), .enabled(if: RetailData.isAvailable))
    func retailTables() throws {
        let assets = try GameAssets(directory: try #require(RetailData.directory))
        let maps = try assets.programMapList()
        #expect(maps.entries.count == 10)
        #expect(maps.entries.allSatisfy { $0.program == "progs2.dat" })
        #expect(maps.program(forMap: "rider1a") == "progs2.dat")
        #expect(maps.program(forMap: "demo1") == "progs.dat")

        let puzzles = try assets.puzzleNames()
        #expect(puzzles.declaredCount == 54)
        #expect(puzzles.displayName(of: "lens") == "Lens of Seeing")
        #expect(puzzles.displayName(of: "TAKEY") == "Tailor's Key")
        #expect(puzzles.displayName(of: "nothing") == nil)

        let strings = try assets.stringTable()
        #expect(strings.lines.count == 409)
        #expect(strings[StringTableIndex(rawValue: 1)] == "You need a bead of glass")
        #expect(strings[StringTableIndex(rawValue: 2)] == "You have made a Lens of Seeing!")
        #expect(strings[StringTableIndex(rawValue: 410)] == nil)
        #expect(try assets.files.file(StringTable.path).source.lowercased() == "data1", "The player's own copy")
    }

    @Test(
        "The mission pack's objectives and strings", .tags(.retailData, .missionPackData),
        .enabled(if: RetailData.hasMissionPack))
    func missionPackText() throws {
        let files = try GameFileSystem(directory: try #require(RetailData.directory), game: "portals")
        let objectives = try ObjectiveList(data: files.file(ObjectiveList.path).contents)
        // 65 lines, though the two 32-bit masks can show only the first 64.
        #expect(objectives.lines.count == 65)
        #expect(objectives.objective(0) == "Find the Hall of the Dead")
        #expect(try StringTable(data: files.file(StringTable.path).contents).lines.count == 562)
        #expect(PuzzleNames(data: try files.file(PuzzleNames.path).contents).declaredCount == 78)
    }
}
