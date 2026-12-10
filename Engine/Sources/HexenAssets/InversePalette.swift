// SPDX-License-Identifier: GPL-2.0-or-later
// From Raven's HeXen II gl_vidnt.c (VID_CreateInversePalette, `inverse_pal`).
import Foundation
import HexenFoundation

/// `gfx/invpal.lmp`: the nearest palette index for every colour quantised to six bits a channel.
///
/// Only the GL renderer reads it. The port decodes it so that the retail scan accounts for every picture file.
public struct InversePalette: Sendable, Equatable {
    public static let path = "gfx/invpal.lmp"
    public static let levelsPerChannel = 64
    public static let byteCount = levelsPerChannel * levelsPerChannel * levelsPerChannel

    /// Indexed by `(red >> 2) << 12 | (green >> 2) << 6 | (blue >> 2)`.
    public let entries: [UInt8]

    public init(data: Data, file: String = Self.path) throws {
        let reader = BinaryReader(data, file: file, section: "inverse palette")
        try reader.require(data.count == Self.byteCount, "expected 262,144 bytes")
        entries = Array(data)
    }

    /// The palette index nearest to an 8-bit colour.
    public func nearestIndex(to color: SIMD3<UInt8>) -> UInt8 {
        let levels = SIMD3<Int>(truncatingIfNeeded: color &>> 2)
        return entries[levels.x << 12 | levels.y << 6 | levels.z]
    }
}
