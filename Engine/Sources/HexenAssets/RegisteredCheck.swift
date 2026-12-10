// SPDX-License-Identifier: GPL-2.0-or-later
// From Raven's HeXen II COMMON.C (the `pop` table and COM_CheckRegistered).
import Foundation
import HexenFoundation

/// The registered-version check: `gfx/pop.lmp` must hold a small picture, 128 big-endian words that match
/// a table compiled into the engine. HeXen II keeps WinQuake's table unchanged.
public enum RegisteredCheck {
    public static let path = "gfx/pop.lmp"
    public static let wordCount = 128

    /// The words `COM_CheckRegistered` expects, in order.
    public static let expectedWords: [UInt16] = [
        0x0000, 0x0000, 0x0000, 0x0000, 0x0000, 0x0000, 0x0000, 0x0000,
        0x0000, 0x0000, 0x6600, 0x0000, 0x0000, 0x0000, 0x6600, 0x0000,
        0x0000, 0x0066, 0x0000, 0x0000, 0x0000, 0x0000, 0x0067, 0x0000,
        0x0000, 0x6665, 0x0000, 0x0000, 0x0000, 0x0000, 0x0065, 0x6600,
        0x0063, 0x6561, 0x0000, 0x0000, 0x0000, 0x0000, 0x0061, 0x6563,
        0x0064, 0x6561, 0x0000, 0x0000, 0x0000, 0x0000, 0x0061, 0x6564,
        0x0064, 0x6564, 0x0000, 0x6469, 0x6969, 0x6400, 0x0064, 0x6564,
        0x0063, 0x6568, 0x6200, 0x0064, 0x6864, 0x0000, 0x6268, 0x6563,
        0x0000, 0x6567, 0x6963, 0x0064, 0x6764, 0x0063, 0x6967, 0x6500,
        0x0000, 0x6266, 0x6769, 0x6a68, 0x6768, 0x6a69, 0x6766, 0x6200,
        0x0000, 0x0062, 0x6566, 0x6666, 0x6666, 0x6666, 0x6562, 0x0000,
        0x0000, 0x0000, 0x0062, 0x6364, 0x6664, 0x6362, 0x0000, 0x0000,
        0x0000, 0x0000, 0x0000, 0x0062, 0x6662, 0x0000, 0x0000, 0x0000,
        0x0000, 0x0000, 0x0000, 0x0061, 0x6661, 0x0000, 0x0000, 0x0000,
        0x0000, 0x0000, 0x0000, 0x0000, 0x6500, 0x0000, 0x0000, 0x0000,
        0x0000, 0x0000, 0x0000, 0x0000, 0x6400, 0x0000, 0x0000, 0x0000,
    ]

    /// The bytes a genuine `gfx/pop.lmp` holds: `expectedWords` in big-endian order.
    public static var genuineFileContents: Data {
        Data(expectedWords.flatMap { [UInt8($0 >> 8), UInt8($0 & 0xFF)] })
    }

    /// Whether the game is registered: `false` without the file (the demo), `true` when it matches.
    ///
    /// - Throws: `MalformedDataError` for a file that is present but short or different, where the C engine
    ///   stops with "Corrupted data file."
    public static func isRegistered(popData: Data?) throws -> Bool {
        guard let popData else { return false }
        var reader = BinaryReader(popData, file: path, section: "registered check")
        for expected in expectedWords {
            let wordStart = reader
            let word = try reader.read(UInt16.self).byteSwapped
            guard word == expected else { throw wordStart.error("corrupted data file") }
        }
        return true
    }
}
