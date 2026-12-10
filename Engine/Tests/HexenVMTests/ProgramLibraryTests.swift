// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import HexenAssets
import HexenVM
import Synchronization
import Testing

/// T3.6: each map runs the program `maplist.txt` names, and programs swap on a map change.
@Suite("Program per map")
struct ProgramLibraryTests {
    @Test("A library loads each program once and swaps between them")
    func libraryLoadsOnce() throws {
        let list = ProgramMapList(data: Data("1\r\nrider1a progs2.dat\r\n".utf8))
        let loaded = Mutex<[String]>([])
        var library = ProgramLibrary(mapList: list) { name in
            loaded.withLock { $0.append(name) }
            return try ProgramBuilder().program()
        }
        _ = try library.program(forMap: "demo1")
        _ = try library.program(forMap: "RIDER1A")
        _ = try library.program(forMap: "demo2")
        #expect(loaded.withLock { $0 } == ["progs.dat", "progs2.dat"])
    }
}
