// SPDX-License-Identifier: GPL-2.0-or-later
// Layouts from Raven's HeXen II genmodel.h; checks follow MODEL.C (Mod_LoadAliasModel, Mod_LoadAliasModelNew).
import Foundation
import HexenFoundation

extension AliasModel {
    /// `mdl_t`, and for version 50 `newmdl_t`, which adds the texture-coordinate count.
    struct Header {
        let scale: SIMD3<Float>
        let origin: SIMD3<Float>
        let boundingRadius: Float
        let eyePosition: SIMD3<Float>
        let skinCount: Int
        let skinWidth: Int
        let skinHeight: Int
        let vertexCount: Int
        let triangleCount: Int
        let frameCount: Int
        let syncType: SyncType
        let flags: ModelFlags
        let averageTriangleSize: Float
        let textureCoordinateCount: Int

        init(format: Format, reader: inout BinaryReader) throws {
            scale = try reader.readVector3()
            origin = try reader.readVector3()
            boundingRadius = try reader.readFloat()
            eyePosition = try reader.readVector3()
            skinCount = try reader.readInt(as: Int32.self)
            skinWidth = try reader.readInt(as: Int32.self)
            skinHeight = try reader.readInt(as: Int32.self)
            vertexCount = try reader.readInt(as: Int32.self)
            triangleCount = try reader.readInt(as: Int32.self)
            frameCount = try reader.readInt(as: Int32.self)
            let syncCode = try reader.read(Int32.self)
            flags = ModelFlags(rawValue: try reader.read(Int32.self))
            averageTriangleSize = try reader.readFloat()
            textureCoordinateCount = format == .expanded ? try reader.readInt(as: Int32.self) : vertexCount

            guard let syncType = SyncType(rawValue: syncCode) else {
                throw reader.error("unknown sync type \(syncCode)")
            }
            self.syncType = syncType
            try reader.require(
                skinWidth.isMultiple(of: 4) && skinHeight <= AliasModel.maximumSkinHeight
                    && vertexCount > 0 && vertexCount <= AliasModel.maximumVertexCount && textureCoordinateCount > 0,
                "model exceeds HeXen II alias limits")
        }
    }

    static func readSkins(
        count: Int, width: Int, height: Int, from reader: inout BinaryReader
    ) throws -> [AnimationSequence<[UInt8]>] {
        let pixelCount = try reader.validatedPixelCount(width: width, height: height)
        return try (0..<reader.validatedCount(count, recordSize: pixelCount + 4, allowsZero: false)).map { _ in
            guard try reader.readIsGroup() else {
                return .single(try reader.readByteArray(pixelCount))
            }
            let intervals = try reader.readIntervals(count: reader.readInt(as: Int32.self))
            try reader.validatedCount(intervals.count, recordSize: pixelCount)
            return .sequence(
                try intervals.map { endTime in
                    .init(element: try reader.readByteArray(pixelCount), endTime: endTime)
                })
        }
    }

    static func readTextureCoordinates(count: Int, from reader: inout BinaryReader) throws -> [TextureCoordinate] {
        try (0..<reader.validatedCount(count, recordSize: 12, allowsZero: false)).map { _ in
            TextureCoordinate(
                isOnSeam: try reader.read(Int32.self) != 0,
                s: try reader.readInt(as: Int32.self),
                t: try reader.readInt(as: Int32.self))
        }
    }

    /// Version 6 stores three 32-bit vertex indices; version 50 stores three 16-bit vertex indices and three
    /// 16-bit texture-coordinate indices. Both records are 16 bytes.
    static func readTriangles(
        count: Int, format: Format, vertexCount: Int, textureCoordinateCount: Int, from reader: inout BinaryReader
    ) throws -> [Triangle] {
        func readIndices(as format: Format) throws -> SIMD3<Int> {
            switch format {
            case .original:
                SIMD3(
                    try reader.readInt(as: Int32.self), try reader.readInt(as: Int32.self),
                    try reader.readInt(as: Int32.self))
            case .expanded:
                SIMD3(
                    try reader.readInt(as: UInt16.self), try reader.readInt(as: UInt16.self),
                    try reader.readInt(as: UInt16.self))
            }
        }
        func isWithin(_ indices: SIMD3<Int>, _ count: Int) -> Bool {
            (0..<count).contains(indices.x) && (0..<count).contains(indices.y) && (0..<count).contains(indices.z)
        }
        return try (0..<reader.validatedCount(count, recordSize: 16, allowsZero: false)).map { _ in
            let facesFront = try reader.read(Int32.self) != 0
            let vertexIndices = try readIndices(as: format)
            let textureIndices = format == .expanded ? try readIndices(as: format) : vertexIndices
            try reader.require(isWithin(vertexIndices, vertexCount), "triangle vertex out of range")
            try reader.require(
                isWithin(textureIndices, textureCoordinateCount), "triangle texture coordinate out of range")
            return Triangle(
                facesFront: facesFront, vertexIndices: vertexIndices, textureCoordinateIndices: textureIndices)
        }
    }

    static func readFrames(count: Int, vertexCount: Int, from reader: inout BinaryReader) throws -> [Frame] {
        try (0..<reader.validatedCount(count, recordSize: 4, allowsZero: false)).map { _ in
            guard try reader.readIsGroup() else {
                let pose = try readPose(vertexCount: vertexCount, from: &reader)
                return Frame(boundsMinimum: pose.boundsMinimum, boundsMaximum: pose.boundsMaximum, poses: .single(pose))
            }
            let poseCount = try reader.readInt(as: Int32.self)
            let minimum = try reader.readPackedVertex()
            let maximum = try reader.readPackedVertex()
            let intervals = try reader.readIntervals(count: poseCount)
            try reader.validatedCount(poseCount, recordSize: 24 + vertexCount * 4)
            let poses = try intervals.map { endTime in
                AnimationSequence<Pose>.TimedElement(
                    element: try readPose(vertexCount: vertexCount, from: &reader), endTime: endTime)
            }
            return Frame(boundsMinimum: minimum, boundsMaximum: maximum, poses: .sequence(poses))
        }
    }

    private static func readPose(vertexCount: Int, from reader: inout BinaryReader) throws -> Pose {
        let minimum = try reader.readPackedVertex()
        let maximum = try reader.readPackedVertex()
        let name = try reader.readFixedLengthString(byteCount: 16)
        let vertices = try (0..<reader.validatedCount(vertexCount, recordSize: 4)).map { _ in
            let vertex = try reader.readPackedVertex()
            try reader.require(
                vertex.normalIndex < PackedVertex.normalCount, "invalid alias normal index \(vertex.normalIndex)")
            return vertex
        }
        return Pose(name: name, boundsMinimum: minimum, boundsMaximum: maximum, vertices: vertices)
    }
}
