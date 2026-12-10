// SPDX-License-Identifier: GPL-2.0-or-later
// Use follows Raven's HeXen II R_PART.C (transTable), R_MAIN.C (mainTransTable) and D_SPRITE.C.
import Foundation
import HexenFoundation

/// A 256 × 256 translucency table: the palette index that results from drawing one colour over another.
///
/// `gfx/tinttab.lmp` blends particles and translucent models; `gfx/tinttab2.lmp` blends translucent world
/// surfaces, water and sprites. The row is the colour being drawn and the column the one already on screen,
/// as `mainTransTable[(source << 8) + destination]` in `D_SPRITE.C`.
public struct TintTable: Sendable, Equatable {
    public static let byteCount = Palette.colorCount * Palette.colorCount
    /// The particle and model table.
    public static let particlePath = "gfx/tinttab.lmp"
    /// The world, water and sprite table.
    public static let surfacePath = "gfx/tinttab2.lmp"

    /// Row-major: `source * 256 + destination`.
    public let entries: [UInt8]

    public init(data: Data, file: String) throws {
        let reader = BinaryReader(data, file: file, section: "tint table")
        try reader.require(data.count == Self.byteCount, "expected 65,536 bytes")
        entries = Array(data)
    }

    /// The colour shown when `source` is drawn translucently over `destination`.
    public func blend(_ source: UInt8, over destination: UInt8) -> UInt8 {
        entries[Int(source) &* Palette.colorCount &+ Int(destination)]
    }
}
