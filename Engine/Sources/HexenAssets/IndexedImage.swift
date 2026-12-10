// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import HexenFoundation

/// A palette-indexed picture: an `.lmp` file or a picture lump inside a WAD.
public struct IndexedImage: Sendable, Equatable {
    public let width: Int
    public let height: Int
    /// Row-major palette indices. Index 255 is transparent in HUD pictures.
    public let pixels: [UInt8]

    public init(width: Int, height: Int, pixels: [UInt8]) {
        precondition(pixels.count == width * height, "pixel count must match the image size")
        self.width = width
        self.height = height
        self.pixels = pixels
    }

    /// Reads the `.lmp` layout: 32-bit width, 32-bit height, then the pixels.
    public init(data: Data, file: String) throws {
        var reader = BinaryReader(data, file: file, section: "picture")
        let width = try reader.readInt(as: Int32.self)
        let height = try reader.readInt(as: Int32.self)
        let pixelCount = try reader.validatedPixelCount(width: width, height: height)
        self.init(width: width, height: height, pixels: try reader.readByteArray(pixelCount))
    }

    public subscript(x: Int, y: Int) -> UInt8 { pixels[y * width + x] }
}
