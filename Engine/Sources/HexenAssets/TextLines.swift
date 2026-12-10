// SPDX-License-Identifier: GPL-2.0-or-later
// Splitting follows Raven's HeXen II Pr_edict.c (PR_LoadStrings, PR_LoadInfoStrings).
import Foundation
import HexenFoundation

/// Lines of a text table split as HeXen II splits `strings.txt` and `infolist.txt`.
///
/// The first line-break character in the file, carriage return or line feed, is the one that ends lines;
/// each break of the other kind moves the start of the current line on by one byte. Every break becomes the
/// end of a string, text after the last ending break is not a line, and the file ends at its first zero byte.
struct TextLines: Sendable, Equatable {
    static let carriageReturn = UInt8(ascii: "\r")
    static let lineFeed = UInt8(ascii: "\n")

    let lines: [String]

    init(data: Data, file: String, section: String) throws {
        let text = Array(data.prefix { $0 != 0 })
        let isBreak = { (byte: UInt8) in byte == Self.carriageReturn || byte == Self.lineFeed }
        guard let lineEnd = text.first(where: isBreak) else {
            throw MalformedDataError(file: file, section: section, offset: 0, reason: "no string lines found")
        }
        var starts: [Int] = []
        var start = 0
        for (index, byte) in text.enumerated() where isBreak(byte) {
            if byte == lineEnd {
                starts.append(start)
                start = index + 1
            } else {
                start += 1
            }
        }
        lines = starts.map { start in
            Self.latin1(text[min(start, text.count)...].prefix { !isBreak($0) })
        }
    }

    /// HeXen II's text is single bytes; Latin-1 keeps every byte as one character.
    static func latin1(_ bytes: some Sequence<UInt8>) -> String {
        String(String.UnicodeScalarView(bytes.map { Unicode.Scalar($0) }))
    }
}
