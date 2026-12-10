// SPDX-License-Identifier: GPL-2.0-or-later
// Layouts from Raven's HeXen II genmodel.h (mdl_t, newmdl_t, stvert_t, dtriangle_t, dnewtriangle_t, trivertx_t);
// loading follows MODEL.C (Mod_LoadAliasModel, Mod_LoadAliasModelNew).
import Foundation
import HexenFoundation

/// An animated `.mdl` model: monsters, weapons and items.
///
/// Two formats exist. Version 6 (`IDPO`) is WinQuake's, with one texture coordinate per vertex. Version 50
/// (`RAPO`), which the mission pack introduced, counts texture coordinates separately and gives each triangle
/// its own texture-coordinate indices, so a vertex on a seam need not be duplicated.
public struct AliasModel: Sendable {
    /// The two versions and their signatures.
    public enum Format: Int32, Sendable {
        /// `IDPO`, `ALIAS_VERSION`.
        case original = 6
        /// `RAPO`, `ALIAS_NEWVERSION`.
        case expanded = 50

        var signature: String { self == .original ? "IDPO" : "RAPO" }
    }

    /// Limits from HeXen II's `D_IFACE.H` (`MAX_SKIN_HEIGHT`) and `R_LOCAL.H` (`MAXALIASVERTS`).
    public static let maximumSkinHeight = 480
    public static let maximumVertexCount = 2000

    public enum SyncType: Int32, Sendable {
        case synchronized = 0
        case random = 1
    }

    /// A skin texture coordinate. Seam vertices shift by half the skin width on back-facing triangles.
    public struct TextureCoordinate: Sendable, Equatable {
        public let isOnSeam: Bool
        public let s: Int
        public let t: Int
    }

    public struct Triangle: Sendable, Equatable {
        public let facesFront: Bool
        public let vertexIndices: SIMD3<Int>
        /// Indices into `textureCoordinates`. Version 6 models copy `vertexIndices` (`stindex` in `MODEL.C`).
        public let textureCoordinateIndices: SIMD3<Int>
    }

    /// One posed set of vertices. Positions are bytes scaled by `scale` and offset by `origin`.
    public struct Pose: Sendable {
        public let name: String
        public let boundsMinimum: PackedVertex
        public let boundsMaximum: PackedVertex
        public let vertices: [PackedVertex]
    }

    public struct Frame: Sendable {
        public let boundsMinimum: PackedVertex
        public let boundsMaximum: PackedVertex
        public let poses: AnimationSequence<Pose>
    }

    public let format: Format
    public let scale: SIMD3<Float>
    public let origin: SIMD3<Float>
    public let eyePosition: SIMD3<Float>
    public let boundingRadius: Float
    /// The value stored on disk. The software renderer uses `averageTriangleSize / 11`.
    public let averageTriangleSize: Float
    public let skinWidth: Int
    public let skinHeight: Int
    public let vertexCount: Int
    public let syncType: SyncType
    public let flags: ModelFlags
    /// Palette-indexed skins, `skinWidth × skinHeight` bytes each.
    public let skins: [AnimationSequence<[UInt8]>]
    public let textureCoordinates: [TextureCoordinate]
    public let triangles: [Triangle]
    public let frames: [Frame]
    /// The box around every pose of every frame in model space. HeXen II computes it at load
    /// (`R_AliasTransformVector2` in `MODEL.C`) where WinQuake used a fixed ±16.
    public let bounds: BSPBounds

    public init(data: Data, file: String) throws {
        var reader = BinaryReader(data, file: file, section: "alias model")
        let format = try Self.readFormat(from: &reader)
        let header = try Header(format: format, reader: &reader)
        self.format = format
        scale = header.scale
        origin = header.origin
        boundingRadius = header.boundingRadius
        eyePosition = header.eyePosition
        skinWidth = header.skinWidth
        skinHeight = header.skinHeight
        vertexCount = header.vertexCount
        syncType = header.syncType
        flags = header.flags
        averageTriangleSize = header.averageTriangleSize

        skins = try Self.readSkins(count: header.skinCount, width: skinWidth, height: skinHeight, from: &reader)
        textureCoordinates = try Self.readTextureCoordinates(count: header.textureCoordinateCount, from: &reader)
        triangles = try Self.readTriangles(
            count: header.triangleCount, format: format, vertexCount: vertexCount,
            textureCoordinateCount: header.textureCoordinateCount, from: &reader)
        frames = try Self.readFrames(count: header.frameCount, vertexCount: vertexCount, from: &reader)
        bounds = Self.bounds(of: frames, scale: scale, origin: origin)
    }

    private static func readFormat(from reader: inout BinaryReader) throws -> Format {
        let signatureReader = reader
        let signature = String(decoding: try reader.readBytes(4), as: UTF8.self)
        guard let format = [Format.original, .expanded].first(where: { $0.signature == signature }) else {
            throw signatureReader.error("expected IDPO or RAPO")
        }
        try reader.require(
            try reader.read(Int32.self) == format.rawValue, "expected MDL version \(format.rawValue) for \(signature)")
        return format
    }

    /// The model-space box around every vertex: `scale × position + origin` per axis.
    private static func bounds(of frames: [Frame], scale: SIMD3<Float>, origin: SIMD3<Float>) -> BSPBounds {
        var minimum = SIMD3<Float>(repeating: 32768)
        var maximum = SIMD3<Float>(repeating: -32768)
        for frame in frames {
            for pose in frame.poses.elements {
                for vertex in pose.vertices {
                    let point = SIMD3<Float>(vertex.position) * scale + origin
                    minimum = pointwiseMin(minimum, point)
                    maximum = pointwiseMax(maximum, point)
                }
            }
        }
        return BSPBounds(minimum: minimum, maximum: maximum)
    }
}
