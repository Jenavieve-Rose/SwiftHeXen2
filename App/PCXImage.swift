// SPDX-License-Identifier: GPL-2.0-or-later
// Raven's HeXen II Screen.c (WritePCXfile): an 8-bit PCX of the screen with the palette at the end.
import Foundation

/// The screenshot file format: a 128-byte PCX header, the pixels with each byte that looks like a run count
/// escaped as a run of one, then `0x0C` and the 768-byte palette.
struct PCXImage {
    let width: Int
    let height: Int
    /// One palette index per pixel, row after row.
    let pixels: [UInt8]
    /// 256 RGB triples.
    let palette: [UInt8]

    var data: Data {
        var bytes = header
        bytes.reserveCapacity(128 + pixels.count * 2 + 769)
        // WritePCXfile writes every pixel alone: only bytes with both top bits set need the run prefix.
        for pixel in pixels.prefix(width * height) {
            if pixel & 0xC0 == 0xC0 { bytes.append(0xC1) }
            bytes.append(pixel)
        }
        bytes.append(0x0C)
        bytes += palette.prefix(768)
        bytes += [UInt8](repeating: 0, count: 768 - min(palette.count, 768))
        return Data(bytes)
    }

    private var header: [UInt8] {
        var header = [UInt8](repeating: 0, count: 128)
        header[0] = 0x0A  // manufacturer
        header[1] = 5  // version: 256 colours
        header[2] = 1  // encoding
        header[3] = 8  // bits per pixel
        Self.store(width - 1, at: 8, in: &header)  // xmax
        Self.store(height - 1, at: 10, in: &header)  // ymax
        Self.store(width, at: 12, in: &header)  // hres
        Self.store(height, at: 14, in: &header)  // vres
        header[65] = 1  // colour planes
        Self.store(width, at: 66, in: &header)  // bytes per line
        Self.store(2, at: 68, in: &header)  // palette type: colour
        return header
    }

    private static func store(_ value: Int, at offset: Int, in bytes: inout [UInt8]) {
        let short = UInt16(truncatingIfNeeded: value)
        bytes[offset] = UInt8(short & 0xFF)
        bytes[offset + 1] = UInt8(short >> 8)
    }
}
