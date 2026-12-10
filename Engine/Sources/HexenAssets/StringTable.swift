// SPDX-License-Identifier: GPL-2.0-or-later
// From Raven's HeXen II Pr_edict.c (PR_LoadStrings) and its users in SV_MAIN.C and Cl_parse.c.
import Foundation
import HexenFoundation

/// A 1-based line number in `strings.txt`, as the game logic stores it in `message` fields and plaques.
public struct StringTableIndex: RawRepresentable, Sendable, Hashable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
}

/// `strings.txt`: the game's messages, one per line, looked up by a 1-based index.
public struct StringTable: Sendable, Equatable {
    public static let path = "strings.txt"

    public let lines: [String]

    public init(data: Data, file: String = Self.path) throws {
        lines = try TextLines(data: data, file: file, section: "string table").lines
    }

    /// The line an index names, or `nil` outside `1...count`, where the C shows nothing.
    public subscript(index: StringTableIndex) -> String? {
        lines.indices.contains(index.rawValue - 1) ? lines[index.rawValue - 1] : nil
    }
}
