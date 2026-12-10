// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import HexenAssets
import HexenTestSupport
import Testing

/// T2.4: both alias model formats and sprite groups.
@Suite("Alias and sprite models")
struct ModelTests {
    /// A version 50 (`RAPO`) model: three vertices, four texture coordinates, and a triangle whose
    /// texture-coordinate indices differ from its vertex indices.
    private static func expandedAliasModel(flags: ModelFlags) -> (data: Data, triangleOffset: Int) {
        var mdl = ByteBuilder()
        mdl.append(signature: "RAPO")
        mdl.append(Int32(50))
        for value: Float in [2, 2, 2, -10, 0, 5, 16, 0, 0, 8] { mdl.append(value) }
        for value: Int32 in [1, 4, 1, 3, 1, 1, 0, flags.rawValue] { mdl.append(value) }
        mdl.append(Float(1))
        mdl.append(Int32(4))
        mdl.append(Int32(0))
        mdl.append(bytes: [9, 8, 7, 6])
        for value: Int32 in [0, 0, 0, 1, 1, 0, 0, 2, 0, 1, 3, 0] { mdl.append(value) }
        let triangleOffset = mdl.count
        mdl.append(Int32(1))
        for index: UInt16 in [0, 1, 2, 3, 2, 1] { mdl.append(index) }
        mdl.append(Int32(0))
        mdl.append(bytes: repeatElement(0, count: 8))
        mdl.append("pose", paddedTo: 16)
        mdl.append(bytes: [0, 0, 0, 0, 1, 2, 3, 5, 5, 0, 1, 7])
        return (mdl.data, triangleOffset)
    }

    @Test("A version 50 model keeps separate texture coordinates and indices, and its bounds cover every pose")
    func expandedFormat() throws {
        let flags: ModelFlags = [.holey, .facesView, .scarabTrail]
        let (data, triangleOffset) = Self.expandedAliasModel(flags: flags)
        let model = try AliasModel(data: data, file: "new.mdl")
        #expect(model.format == .expanded)
        #expect(model.vertexCount == 3)
        #expect(model.textureCoordinates.count == 4)
        let seam = model.textureCoordinates[3]
        #expect(seam.isOnSeam && seam.s == 3 && seam.t == 0)
        #expect(model.triangles[0].vertexIndices == SIMD3(0, 1, 2))
        #expect(model.triangles[0].textureCoordinateIndices == SIMD3(3, 2, 1))
        #expect(model.triangles[0].facesFront)
        #expect(model.flags == flags)
        #expect(model.bounds == BSPBounds(minimum: SIMD3(-10, 0, 5), maximum: SIMD3(0, 4, 11)))

        var badTextureIndex = data
        badTextureIndex.overwrite(UInt16(4), at: triangleOffset + 10)
        expectMalformed(file: "new.mdl") { try AliasModel(data: badTextureIndex, file: "new.mdl") }
        var noCoordinates = data
        noCoordinates.overwrite(Int32(0), at: 84)
        expectMalformed(file: "new.mdl") { try AliasModel(data: noCoordinates, file: "new.mdl") }
        var wrongVersion = data
        wrongVersion.overwrite(Int32(6), at: 4)
        expectMalformed(file: "new.mdl") { try AliasModel(data: wrongVersion, file: "new.mdl") }
    }

    @Test("Model flags name MODEL.H's 25 bits, from EF_ROCKET to EF_MIP_MAP_FAR")
    func modelFlags() {
        let named: [ModelFlags] = [
            .rocketTrail, .grenadeTrail, .bloodTrail, .rotates, .greenSplitTrail, .smallBloodTrail, .orangeSplitTrail,
            .purpleTrail, .fireballTrail, .iceTrail, .hasFarMipMap, .spitTrail, .transparent, .spellSpray, .holey,
            .specialTranslucent, .facesView, .vorpalMissileTrail, .setStaffTrail, .magicMissileTrail, .boneShardTrail,
            .scarabTrail, .acidBallTrail, .bloodShotTrail, .usesFarMipMap,
        ]
        #expect(named.count == 25)
        #expect(named.enumerated().allSatisfy { $0.element.rawValue == 1 << $0.offset })
        #expect(ModelFlags(named) == .all)
        #expect(ModelFlags.holey.rawValue == 16384 && ModelFlags.usesFarMipMap.rawValue == 0x100_0000)
    }
    /// A one-skin, three-vertex model with a two-image skin group and a two-pose frame group.
    private static func groupedAliasModel() -> (data: Data, triangleOffset: Int) {
        var mdl = ByteBuilder()
        mdl.append(signature: "IDPO")
        mdl.append(Int32(6))
        for value: Float in [1, 1, 1, 0, 0, 0, 16, 0, 0, 8] { mdl.append(value) }
        for value: Int32 in [1, 4, 1, 3, 1, 1, 0, 8] { mdl.append(value) }
        mdl.append(Float(1))
        // Skin group: two 4 × 1 images ending at 0.1 s and 0.3 s.
        mdl.append(Int32(1))
        mdl.append(Int32(2))
        mdl.append(Float(0.1))
        mdl.append(Float(0.3))
        mdl.append(bytes: 0..<8)
        // Texture coordinates; the first vertex is on the seam.
        for value: Int32 in [32, 0, 0, 0, 1, 0, 0, 2, 0] { mdl.append(value) }
        let triangleOffset = mdl.count
        for value: Int32 in [0, 0, 1, 2] { mdl.append(value) }
        // Frame group with two poses.
        mdl.append(Int32(1))
        mdl.append(Int32(2))
        mdl.append(bytes: repeatElement(0, count: 8))
        mdl.append(Float(0.1))
        mdl.append(Float(0.4))
        for name in ["first", "second"] {
            mdl.append(bytes: repeatElement(0, count: 8))
            mdl.append(name, paddedTo: 16)
            mdl.append(bytes: [0, 0, 0, 0, 1, 0, 0, 4, 0, 1, 0, 161])
        }
        return (mdl.data, triangleOffset)
    }

    @Test("Alias models decode skin groups, seams and pose groups")
    func aliasGroups() throws {
        let (data, triangleOffset) = Self.groupedAliasModel()
        let model = try AliasModel(data: data, file: "group.mdl")
        #expect(model.textureCoordinates[0].isOnSeam)
        #expect(!model.triangles[0].facesFront)
        #expect(model.skins[0].elements[1] == [4, 5, 6, 7])
        #expect(model.skins[0].element(at: 0.2) == [4, 5, 6, 7])
        #expect(model.skins[0].element(at: 0.35) == [0, 1, 2, 3], "Groups loop over their total length")
        guard case .sequence(let poses) = model.frames[0].poses else {
            Issue.record("Expected a pose group")
            return
        }
        #expect(poses.map(\.endTime) == [0.1, 0.4])
        #expect(poses.map(\.element.name) == ["first", "second"])
        #expect(poses[1].element.vertices[2] == PackedVertex(position: [0, 1, 0], normalIndex: 161))
        #expect(model.format == .original)
        #expect(model.triangles[0].textureCoordinateIndices == model.triangles[0].vertexIndices)
        #expect(model.bounds == BSPBounds(minimum: SIMD3(0, 0, 0), maximum: SIMD3(1, 1, 0)))

        expectMalformed(file: "group.mdl") { try AliasModel(data: data.dropLast(), file: "group.mdl") }
        var outOfRange = data
        outOfRange.overwrite(Int32(3), at: triangleOffset + 4)
        expectMalformed(file: "group.mdl") { try AliasModel(data: outOfRange, file: "group.mdl") }
    }

    @Test("Sprites decode frame groups")
    func spriteGroups() throws {
        var spr = ByteBuilder()
        spr.append(signature: "IDSP")
        spr.append(Int32(1))
        spr.append(Int32(4))
        spr.append(Float(1))
        for value: Int32 in [2, 1, 1] { spr.append(value) }
        spr.append(Float(0))
        spr.append(Int32(1))
        spr.append(Int32(1))
        spr.append(Int32(2))
        spr.append(Float(0.25))
        spr.append(Float(0.5))
        for firstPixel: UInt8 in [4, 7] {
            for value: Int32 in [-1, 1, 2, 1] { spr.append(value) }
            spr.append(bytes: [firstPixel, 255])
        }
        let sprite = try SpriteModel(data: spr.data, file: "group.spr")
        #expect(sprite.orientation == .viewParallelOriented)
        #expect(sprite.frames[0].elements[0].origin == SIMD2(-1, 1))
        #expect(sprite.frames[0].elements[1].image.pixels == [7, 255])
        #expect(sprite.flags.isEmpty)
        #expect(sprite.blend(isEntityTranslucent: true) == .translucent)
        #expect(sprite.blend(isEntityTranslucent: false) == .opaque, "A sprite never carries EF_TRANSPARENT")
        expectMalformed(file: "group.spr") { try SpriteModel(data: spr.data.dropLast(), file: "group.spr") }
    }
}
