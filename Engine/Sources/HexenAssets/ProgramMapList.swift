// SPDX-License-Identifier: GPL-2.0-or-later
// From the map-list reader in Raven's HeXen II Pr_edict.c (PR_LoadProgs), which v1.12 comments out.
import Foundation
import HexenFoundation

/// `maplist.txt`: the maps that run a program other than `progs.dat`. A count, then `map program` lines.
///
/// The original game needs it: ten of its maps run `progs2.dat`. The v1.12 engine no longer reads it, so the
/// port reads it as v1.11 did (design doc chunk 3.6).
public struct ProgramMapList: Sendable, Equatable {
    public static let path = "maplist.txt"
    public static let defaultProgram = "progs.dat"

    /// Map name to program file, in file order.
    public let entries: [(map: String, program: String)]

    public init(data: Data) {
        // `fgets` reads up to each line feed; the reader then cuts the line's last two bytes, its CR LF.
        let lines = data.prefix { $0 != 0 }
            .split(separator: TextLines.lineFeed, omittingEmptySubsequences: false)
            .map { TextLines.latin1($0.last == TextLines.carriageReturn ? $0.dropLast() : $0[...]) }
        let declared = lines.first.map { HexenNumber.leadingInteger(of: $0) } ?? 0
        entries = lines.dropFirst().prefix(max(declared, 0)).compactMap { line in
            guard let space = line.firstIndex(of: " ") else { return nil }
            return (String(line[..<space]), String(line[line.index(after: space)...]))
        }
    }

    /// The program a map runs: the first entry naming it, compared ignoring case, else `progs.dat`.
    public func program(forMap map: String) -> String {
        entries.first { $0.map.lowercased() == map.lowercased() }?.program ?? Self.defaultProgram
    }

    public static func == (lhs: ProgramMapList, rhs: ProgramMapList) -> Bool {
        lhs.entries.elementsEqual(rhs.entries) { $0 == $1 }
    }
}
