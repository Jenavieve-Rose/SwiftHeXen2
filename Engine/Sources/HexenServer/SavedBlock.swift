// SPDX-License-Identifier: GPL-2.0-or-later
// Follows Raven's Host_cmd.c (SaveGamestate's edict loop and the one of LoadGamestate) and
// pr_edict.c (ED_Write, ED_WriteGlobals).
import HexenFoundation

/// One numbered `{ … }` block of a `.gip`: the globals (numbered `-1` in the file) or an edict.
public enum SavedBlock: Sendable, Equatable {
    case globals(text: [UInt8])
    case entity(number: Int, text: [UInt8])

    /// The block's `{ … }` text, as ED_Write or ED_WriteGlobals gave it.
    public var text: [UInt8] {
        switch self {
        case .globals(let text), .entity(_, let text): text
        }
    }

    /// `"%i\n"` and the block.
    var fileText: [UInt8] {
        switch self {
        case .globals(let text): Array("-1\n".utf8) + text
        case .entity(let number, let text): Array("\(number)\n".utf8) + text
        }
    }

    /// `sizeof (str) - 1` in LoadGamestate.
    private static let bufferLimit = 32_767

    /// LoadGamestate's loop: until `feof`, a number read with `"%i\n"` (a failed read keeps the last
    /// one), then the bytes up to and including the first `}`, stopping early at a zero byte or the
    /// end. A block with no token ends the file; one that does not start with `{` is an error.
    static func readAll(from scanner: inout FormattedTextScanner, file: String) throws(SaveFileError) -> [SavedBlock] {
        var blocks: [SavedBlock] = []
        var number: Int32?
        while !scanner.isAtEnd {
            if let read = scanner.integerOfAnyBase() {
                number = read
                scanner.skipWhitespace()
            }
            var text: [UInt8] = []
            while text.count < bufferLimit, let byte = scanner.nextByte(), byte != 0 {
                text.append(byte)
                if byte == UInt8(ascii: "}") { break }
            }
            guard text.count < bufferLimit else { throw .malformed(file, scanner.position, "Loadgame buffer overflow") }
            guard let first = text.first(where: { $0 > UInt8(ascii: " ") }) else { break }
            guard first == UInt8(ascii: "{"), let number else {
                throw .malformed(file, scanner.position, "First token isn't a brace")
            }
            blocks.append(number == -1 ? .globals(text: text) : .entity(number: Int(number), text: text))
        }
        return blocks
    }
}
