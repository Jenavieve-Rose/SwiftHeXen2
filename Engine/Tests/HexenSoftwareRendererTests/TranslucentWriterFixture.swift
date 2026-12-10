// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import HexenAssets
import HexenFoundation
import Testing

@testable import HexenSoftwareRenderer

/// `Fixtures/translucent-writers.bin`, written by the C reference (Reference/relatives/relatives_fixture.c,
/// pinned by `verify_translations.py --pin`): each translucent writer of Reference/translated/ drawn over a
/// known screen, with its inputs and every run of indices it changed. The screen, the alias colormap and the
/// two tint tables are formulas, repeated here.
struct TranslucentWriterFixture {
    static let path = "translucent-writers.bin"
    static let width = 320
    static let height = 200

    /// What drew a record (`fixture_kind_t`).
    enum Kind: Int32 {
        case textured = 1
        case turbulent
        case sprite
        case particles
        case aliasTranslucent
        case aliasSpecial
    }

    /// Indices a writer changed, from `start` on.
    struct Run {
        let start: Int
        let colors: [UInt8]
        let depths: [Int16]
    }

    struct Record {
        let kind: Kind
        /// The record's inputs, read in the order relatives_fixture.c wrote them.
        let input: BinaryReader
        let runs: [Run]
    }

    let records: [Record]

    init() throws {
        let url = RendererFixture.fixtures.appending(path: Self.path)
        var reader = BinaryReader(try Data(contentsOf: url), file: Self.path)
        try #require(try reader.readFixedLengthString(byteCount: 4) == "T52F")
        let count = try reader.readInt(as: Int32.self)
        records = try (0..<count).map { _ in try Self.record(from: &reader) }
    }

    private static func record(from reader: inout BinaryReader) throws -> Record {
        let kind = try #require(Kind(rawValue: try reader.read(Int32.self)))
        let inputSize = try reader.readInt(as: Int32.self)
        let input = try reader.subreader(at: reader.position, length: inputSize, section: "\(kind) inputs")
        try reader.seek(to: reader.position + inputSize)
        let runCount = try reader.readInt(as: Int32.self)
        let runs = try (0..<runCount).map { _ in
            let start = try reader.readInt(as: Int32.self)
            let length = try reader.readInt(as: Int32.self)
            let colors = try reader.readByteArray(length)
            let depths = try (0..<length).map { _ in try reader.read(Int16.self) }
            return Run(start: start, colors: colors, depths: depths)
        }
        return Record(kind: kind, input: input, runs: runs)
    }

    // MARK: The formulas (relatives_fixture.c, fixture_hash and fill_background)

    /// A multiplicative hash's top byte.
    static func hash(_ value: Int, _ key: UInt32) -> UInt8 {
        UInt8(truncatingIfNeeded: (UInt32(truncatingIfNeeded: value) &* key) >> 24)
    }

    /// The screen every record is drawn over: hashed colours; depth cleared on the left half and rising
    /// with each row on the right.
    static var background: IndexedFramebuffer {
        var screen = IndexedFramebuffer(width: width, height: height)
        screen.pixels = (0..<(width * height)).map { hash($0, 0x9E37_79B1) }
        screen.depth = (0..<(width * height)).map { index in
            let x = index % width
            let y = index / width
            return x < width / 2 ? 0 : Int16(3000 + y * 50 + (x * 7) % 300)
        }
        return screen
    }

    /// `mainTransTable` (gfx/tinttab2.lmp's place).
    static let surfaceTable = (0..<65536).map { hash($0 ^ 0x1234, 0x9E37_79B1) }
    /// `transTable` (gfx/tinttab.lmp's place).
    static let modelTable = (0..<65536).map { hash($0 ^ 0x9E37, 0x85EB_CA77) }
    /// The alias colormap, 64 light levels of 256.
    static let colormap = (0..<(64 * 256)).map { hash($0 ^ 0x5151, 0xC2B2_AE3D) }

    /// The background with the record's runs written over it: what the C drew.
    static func expected(_ record: Record) -> IndexedFramebuffer {
        var screen = background
        for run in record.runs {
            screen.pixels.replaceSubrange(run.start..<(run.start + run.colors.count), with: run.colors)
            screen.depth.replaceSubrange(run.start..<(run.start + run.depths.count), with: run.depths)
        }
        return screen
    }
}

extension BinaryReader {
    /// A texture, its gradients and its extents, as relatives_fixture.c's put_surface wrote them.
    mutating func readSurface() throws -> (texture: IndexedImage, gradients: SpanGradients) {
        let width = try readInt(as: Int32.self)
        let height = try readInt(as: Int32.self)
        let texture = IndexedImage(width: width, height: height, pixels: try readByteArray(width * height))
        var gradients = SpanGradients()
        gradients.sOverZStepU = try readFloat()
        gradients.tOverZStepU = try readFloat()
        gradients.sOverZStepV = try readFloat()
        gradients.tOverZStepV = try readFloat()
        gradients.sOverZOrigin = try readFloat()
        gradients.tOverZOrigin = try readFloat()
        gradients.inverseDepthStepU = try readFloat()
        gradients.inverseDepthStepV = try readFloat()
        gradients.inverseDepthOrigin = try readFloat()
        gradients.sAdjust = try read(Int32.self)
        gradients.tAdjust = try read(Int32.self)
        gradients.sExtent = try read(Int32.self)
        gradients.tExtent = try read(Int32.self)
        return (texture, gradients)
    }

    /// A count, then that many spans of three int32: u, v, count.
    mutating func readSpanTriples() throws -> [SIMD3<Int32>] {
        try (0..<readInt(as: Int32.self)).map { _ in
            SIMD3(try read(Int32.self), try read(Int32.self), try read(Int32.self))
        }
    }

    /// One alias corner (`finalvert_t`): u, v, s, t, light, 1/z, flags.
    mutating func readFinalVertex() throws -> FinalVertex {
        FinalVertex(
            x: try read(Int32.self), y: try read(Int32.self), s: try read(Int32.self), t: try read(Int32.self),
            light: try read(Int32.self), depth: try read(Int32.self),
            flags: AliasClipFlags(rawValue: try read(UInt32.self)))
    }
}
