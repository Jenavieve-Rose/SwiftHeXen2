// SPDX-License-Identifier: GPL-2.0-or-later
// Follows Raven's PR_EDICT.C (PR_LoadProgs): the v1.11 engine read maplist.txt to pick each map's
// program. The mission pack's engine commented the loop out; SwiftHeXen2 keeps it so the original
// game's maps that need progs2.dat get it (design doc D-17).
import Foundation
import HexenAssets

/// The programs a server has loaded, by file, chosen per map by `maplist.txt`. Changing to a map
/// that runs another program swaps programs without reading a file twice.
public struct ProgramLibrary: Sendable {
    public let mapList: ProgramMapList
    private let load: @Sendable (String) throws -> HexenProgram
    private var loaded: [String: HexenProgram] = [:]

    /// `load` reads and decodes one program file by name.
    public init(mapList: ProgramMapList, load: @escaping @Sendable (String) throws -> HexenProgram) {
        self.mapList = mapList
        self.load = load
    }

    /// Reads programs from the game's files, choosing them with the game's `maplist.txt`; every
    /// map runs `progs.dat` when there is none, as in the mission pack.
    public init(files: GameFileSystem) {
        let mapList = (try? files.file(ProgramMapList.path)).map { ProgramMapList(data: $0.contents) }
        self.init(mapList: mapList ?? ProgramMapList(data: .init())) { name in
            let file = try files.file(name)
            return try HexenProgram(data: file.contents, file: file.path)
        }
    }

    /// The program a map runs, loading it the first time it is needed.
    public mutating func program(forMap name: String) throws -> HexenProgram {
        try program(named: mapList.program(forMap: name))
    }

    /// A program by file name, loading it the first time it is needed.
    public mutating func program(named file: String) throws -> HexenProgram {
        if let program = loaded[file] { return program }
        let program = try load(file)
        loaded[file] = program
        return program
    }
}
