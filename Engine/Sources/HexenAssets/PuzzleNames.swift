// SPDX-License-Identifier: GPL-2.0-or-later
// From Raven's HeXen II Sbar.c (FindName) and Cl_parse.c, which loads `puzzles.txt` for each map.
import Foundation
import HexenFoundation

/// `puzzles.txt`: the display names of puzzle pieces. A count, then lines of `name Display Name`.
public struct PuzzleNames: Sendable, Equatable {
    public static let path = "puzzles.txt"
    /// What the status bar shows for a piece the file does not name.
    public static let unknownName = "Unknown"

    private let text: [UInt8]

    public init(data: Data) {
        text = Array(data.prefix { $0 != 0 })
    }

    /// The number of entries the first line declares (`atol`).
    public var declaredCount: Int { HexenNumber.leadingInteger(of: TextLines.latin1(text.prefix(32))) }

    /// The display name of a piece, compared ignoring case, or `nil` where `FindName` gives "Unknown".
    ///
    /// Like the C, this walks at most `declaredCount` lines, each found by the carriage return that ends the
    /// one before, and takes the name up to the first space.
    public func displayName(of piece: String) -> String? {
        let carriageReturn = TextLines.carriageReturn
        func skipBreaks(from index: Int) -> Int {
            var index = index
            for _ in 0..<2
            where index < text.count && (text[index] == carriageReturn || text[index] == TextLines.lineFeed) {
                index += 1
            }
            return index
        }
        guard var position = text.firstIndex(of: carriageReturn).map(skipBreaks) else { return nil }
        for _ in 0..<max(declaredCount, 0) {
            guard let space = text[position...].firstIndex(of: UInt8(ascii: " ")) else { return nil }
            if TextLines.latin1(text[position..<space]).lowercased() == piece.lowercased() {
                guard let end = text[(space + 1)...].firstIndex(of: carriageReturn) else { return nil }
                return TextLines.latin1(text[(space + 1)..<end])
            }
            guard let end = text[position...].firstIndex(of: carriageReturn) else { return nil }
            position = skipBreaks(from: end)
        }
        return nil
    }
}
