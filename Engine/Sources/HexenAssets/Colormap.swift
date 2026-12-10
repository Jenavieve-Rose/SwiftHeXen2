// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import HexenFoundation

/// The lighting table from `gfx/colormap.lmp`: 64 rows mapping a palette index to a darker or brighter one.
///
/// Row 0 is fully bright and row 63 is darkest. Rows beyond 64 in the file are ignored.
public struct Colormap: Sendable, Equatable {
    public static let lightLevelCount = 64
    public let table: [UInt8]

    public init(data: Data, file: String = "gfx/colormap.lmp") throws {
        let reader = BinaryReader(data, file: file, section: "colormap")
        let byteCount = Self.lightLevelCount * Palette.colorCount
        try reader.require(data.count >= byteCount, "expected 64 light levels")
        table = Array(data.prefix(byteCount))
    }

    /// The palette index a texel takes at a light level, or `nil` when the level is out of range.
    public func shade(_ texel: UInt8, lightLevel: Int) -> UInt8? {
        guard (0..<Self.lightLevelCount).contains(lightLevel) else { return nil }
        return table[lightLevel * Palette.colorCount + Int(texel)]
    }
}
