// SPDX-License-Identifier: GPL-2.0-or-later
// Follows Raven's Host_cmd.c (SaveGamestate(true), LoadGamestate(NULL, NULL, 1)).
import HexenFoundation

/// `clients.gip`: the players carried into the next level of a hub. The version line, then each
/// active player's edict, with no comment, time, light styles, effects or globals.
public struct SavedClients: Sendable, Equatable {
    /// The file's name in the temporary folder.
    public static let fileName = "clients.gip"

    public var blocks: [SavedBlock]

    public init(blocks: [SavedBlock]) {
        self.blocks = blocks
    }

    public var bytes: [UInt8] {
        blocks.reduce(Array("\(SavedLevel.version)\n".utf8)) { $0 + $1.fileText }
    }

    public init(bytes: [UInt8], file: String = Self.fileName) throws(SaveFileError) {
        var scanner = FormattedTextScanner(bytes)
        try SaveFileError.readVersion(from: &scanner)
        blocks = try SavedBlock.readAll(from: &scanner, file: file)
    }
}
