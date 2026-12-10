// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import HexenFoundation

/// The 256-colour palette from `gfx/palette.lmp`. Every HeXen II image stores indices into it.
public struct Palette: Sendable, Equatable {
    public static let colorCount = 256
    public let colors: [256 of SIMD3<UInt8>]

    public init(data: Data, file: String = "gfx/palette.lmp") throws {
        var reader = BinaryReader(data, file: file, section: "RGB palette")
        try reader.require(data.count == Self.colorCount * 3, "expected 256 RGB triples")
        colors = try [256 of SIMD3<UInt8>] { _ in
            SIMD3(try reader.readByte(), try reader.readByte(), try reader.readByte())
        }
    }

    public subscript(index: UInt8) -> SIMD3<UInt8> { colors[Int(index)] }

    public func colors(for indices: some Sequence<UInt8>) -> [SIMD3<UInt8>] {
        indices.map { self[$0] }
    }

    public static func == (lhs: Palette, rhs: Palette) -> Bool { lhs.colors.elementsEqual(rhs.colors) }
}
