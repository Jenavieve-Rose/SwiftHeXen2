// SPDX-License-Identifier: GPL-2.0-or-later
// The errors of Raven's Host_cmd.c (Host_Loadgame_f, LoadGamestate) when a save file does not read.
import HexenFoundation

/// Why a `.gip` or `info.dat` could not be read.
public enum SaveFileError: Error, Sendable, Equatable, CustomStringConvertible {
    /// "Savegame is version %i, not %i": the file is of another version, or has none.
    case wrongVersion(Int32?)
    /// The text breaks off or is not what the loader expects.
    case malformedText(MalformedDataError)

    static func malformed(_ file: String, _ offset: Int, _ reason: String) -> Self {
        .malformedText(MalformedDataError(file: file, section: "save", offset: offset, reason: reason))
    }

    public var description: String {
        switch self {
        case .wrongVersion(let version): "Savegame is version \(version ?? 0), not \(SavedLevel.version)"
        case .malformedText(let error): error.description
        }
    }

    /// `"%i\n"`: the version line every save file starts with.
    static func readVersion(from scanner: inout FormattedTextScanner) throws(SaveFileError) {
        let version = scanner.integerOfAnyBase()
        scanner.skipWhitespace()
        guard version == Int32(SavedLevel.version) else { throw .wrongVersion(version) }
    }
}
